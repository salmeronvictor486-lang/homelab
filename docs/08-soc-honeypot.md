# 8 · Honeypot, detecciones propias y SOC con Grafana

**Objetivo:** dejar de solo *proteger* la Raspberry y pasar a *detectar y responder*: servicios señuelo que delatan a quien los toca, reglas de detección escritas por mí, bloqueo automático, avisos al móvil y un panel tipo SOC con todo lo que pasa. Y comprobarlo atacándome a mí mismo.

## Cómo funciona

```mermaid
flowchart LR
    atacante[Equipo atacante<br/>de la red local] -->|escaneo| ufw[UFW<br/>registra SYN a puertos cerrados]
    atacante -->|login| canary[OpenCanary<br/>FTP, Telnet, SSH, MySQL, RDP, web]
    atacante -->|fuerza bruta| ssh[SSH real]
    ufw --> journald
    ssh --> journald
    canary --> logcanary[(opencanary.log)]
    journald --> cs[CrowdSec<br/>escenarios oficiales + uno propio]
    logcanary --> cs
    cs -->|bloqueo| bouncer[Bouncer iptables]
    cs -->|aviso| tg[Telegram]
    logcanary --> canarytg[canary-telegram.sh] --> tg
    journald --> alloy[Alloy]
    logcanary --> alloy
    alloy --> loki[(Loki · 7 días)] --> grafana[Grafana · dashboard SOC]
```

| Pieza | Qué hace |
|---|---|
| **OpenCanary** | Honeypot de Thinkst. Abre 6 servicios falsos (FTP 21, Telnet 23, SSH 2222, MySQL 3306, RDP 3389, login de NAS en 8080) y registra cada intento con IP, usuario y contraseña. |
| **Parser + escenario propios de CrowdSec** | `homelab/opencanary-logs` lee los eventos del honeypot y `homelab/honeypot-touch` bloquea la IP **al primer contacto**: nadie legítimo tiene motivo para tocar un señuelo. |
| **Regla `[UFW SCAN]`** | Registra los SYN a puertos cerrados para que CrowdSec detecte escaneos (`crowdsecurity/iptables-scan-multi_ports`). |
| **Lista blanca propia** | Sustituye a la de CrowdSec, que ignora todas las IP privadas. |
| **canary-telegram.sh** | Aviso al móvil con lo que ha probado el atacante (máx. 1 por IP y puerto cada 5 min). |
| **Alloy → Loki → Grafana** | Recogen los registros de todo y los muestran en un dashboard. |

## Requisitos

- Fases 3 (UFW), 5 (CrowdSec) y 6 (bot de Telegram en `~/red/telegram.env`) hechas.
- **Equipo de administración: el portátil con Windows.** Necesita una **reserva DHCP** en el router; su IP es `ADMIN_IP` y nunca se bloquea. Antes, desactiva en Windows las direcciones MAC aleatorias para la wifi de casa (Configuración → Red e Internet → Wi-Fi → *Direcciones de hardware aleatorias*: desactivado). Si no, la MAC cambia y la reserva deja de servir. La IP se ve con `ipconfig`.
- **Equipo atacante: una máquina virtual Kali Linux** dentro del mismo Windows (ver abajo).

### Máquina virtual atacante

1. Instala [VirtualBox](https://www.virtualbox.org/) y descarga la imagen **Kali Linux para VirtualBox** de [kali.org/get-kali](https://www.kali.org/get-kali/#kali-virtual-machines) (ya trae `nmap`, `nc`, `ssh` y `curl`). Ábrela con *Máquina → Añadir*. Usuario y contraseña: `kali` / `kali`.
2. **Red en modo puente** (lo importante): *Configuración → Red → Adaptador 1 → Conectado a: Adaptador puente* y elige la wifi o el cable que uses. Así la VM tiene su propia IP de la red (192.168.1.x), como un aparato más. En **NAT**, sus ataques saldrían con la IP del Windows, que está en la lista blanca, y no se bloquearía nada.
3. Dentro de Kali, comprueba que la IP es distinta de la del Windows:
   ```bash
   ip -4 addr show eth0      # debe ser 192.168.1.x y no la ADMIN_IP
   ping -c 2 192.168.1.121
   ```
4. Copia el script del simulacro:
   ```bash
   git clone https://github.com/salmeronvictor486-lang/homelab.git && cd homelab/scripts
   ```

Con 2 GB de RAM y 2 núcleos para la VM va sobrada. Al encenderla por primera vez, `vigila.sh` te avisará por Telegram de un **aparato nuevo en la red**: es la primera detección del simulacro (T1200).

## Instalación

```bash
# En la Raspberry
git clone https://github.com/salmeronvictor486-lang/homelab.git
cd homelab
sudo ADMIN_IP=192.168.1.XX ./scripts/instalar-fase8.sh
```

El script se puede repetir sin romper nada y guarda todo en `/var/log/homelab-fase8.log`. Al acabar muestra el estado de cada servicio, la RAM usada y dónde está la contraseña de Grafana (`/root/grafana-admin.txt`).

Panel: `http://192.168.1.121:3000` → usuario `admin`.

## Comprobación

```bash
# Servicios
systemctl status opencanary canary-telegram crowdsec loki alloy grafana-server

# Señuelos abiertos
sudo ss -ltnp | grep -E ':(21|23|2222|3306|3389|8080)\s'

# Detecciones cargadas
sudo cscli parsers list | grep homelab
sudo cscli scenarios list | grep -E 'homelab|ssh-bf|iptables-scan'

# El parser propio entiende un evento real del honeypot
echo '{"dst_host": "192.168.1.121", "dst_port": 21, "logdata": {"PASSWORD": "1234", "USERNAME": "admin"}, "logtype": 2000, "node_id": "picloud-honeypot", "src_host": "192.168.1.66", "src_port": 50000}' > /tmp/evento.json
sudo cscli explain --file /tmp/evento.json --type opencanary

# Aviso de prueba a Telegram
sudo cscli notifications test telegram_homelab
```

`cscli explain` debe terminar con `homelab/opencanary-logs` en verde y `homelab/honeypot-touch` en la lista de escenarios.

## Simulacro de ataque (purple team)

Desde la **VM Kali**, con [`scripts/simulacro.sh`](../scripts/simulacro.sh). Ten abierto Grafana en el navegador de Windows (`http://192.168.1.121:3000`) y Telegram en el móvil mientras tanto. Ver la VM atacando a un lado y el dashboard reaccionando al otro es la mejor captura para LinkedIn.

```bash
./simulacro.sh 192.168.1.121 1   # escaneo de puertos
./simulacro.sh 192.168.1.121 2   # login en el FTP señuelo
./simulacro.sh 192.168.1.121 3   # fuerza bruta contra el SSH real
```

Cada fase termina con la VM bloqueada. Entre fase y fase, desde PowerShell en Windows:

```bash
ssh pi@192.168.1.121 sudo cscli decisions delete --all
```

| Fase | Técnica | MITRE ATT&CK | Qué la detecta | Respuesta |
|---|---|---|---|---|
| 1 | Escaneo de puertos | T1046 | Regla `[UFW SCAN]` + `crowdsecurity/iptables-scan-multi_ports` | Bloqueo 1 h + Telegram |
| 2 | Login en servicio señuelo | T1110 / T1021 | OpenCanary + `homelab/honeypot-touch` | Bloqueo al 1.er intento + Telegram con las credenciales |
| 3 | Fuerza bruta SSH | T1110.001 | `crowdsecurity/ssh-bf` | Bloqueo 1 h + Telegram |
| — | Aparato nuevo en la red | T1200 | `vigila.sh` (fase 6) | Telegram |

Para medir el tiempo de respuesta:

```bash
sudo cscli alerts list          # hora de la alerta
sudo cscli alerts inspect <ID>  # eventos que la dispararon
```

## Capturas para el README y LinkedIn

- [ ] `capturas/grafana-soc.png`: el dashboard después del simulacro, con las tres fases en la gráfica.
- [ ] `capturas/telegram-honeypot.png`: el aviso con IP, servicio y contraseña probada.
- [ ] `capturas/simulacro.png`: la terminal del atacante con el ✅ BLOQUEADO.
- [ ] `capturas/cscli-alerts.png`: `sudo cscli alerts list` con los tres escenarios.
- [ ] `capturas/cscli-explain.png`: el parser propio funcionando.

Difumina la MAC, la IP pública (si saliera) y el token o `chat_id` de Telegram.

## Decisiones y problemas

**UFW casi no registra los escaneos.** Su registro está limitado a 3 líneas por minuto, así que un escaneo de 1000 puertos deja unas 10 líneas y CrowdSec no ve nada (necesita 15 puertos distintos en 5 s). Solución: una regla propia en `/etc/ufw/after.rules` que registra los SYN a puertos cerrados con un límite de 100/s, con su propio prefijo `[UFW SCAN]` para no mezclarlo con el resto.

**CrowdSec ignora la red local por defecto.** Su lista blanca incluye todas las IP privadas, pensando en servidores expuestos a internet. En casa, con 0 puertos abiertos, la amenaza realista es un aparato de dentro comprometido (una cámara, un portátil infectado), así que la sustituí por una lista que solo excluye la Raspberry, el router, Tailscale y el equipo de administración.

**El honeypot no corre como root.** Usa un usuario propio con una sola capacidad (`CAP_NET_BIND_SERVICE`, para los puertos 21 y 23) y el servicio de systemd está aislado (`ProtectSystem=strict`, `NoNewPrivileges`, sin acceso a `/home`…). Si alguien encontrara un fallo en el honeypot, no tendría a dónde ir. Se puede comprobar con `systemd-analyze security opencanary`.

**Sin Docker.** Grafana, Loki y Alloy van con los paquetes oficiales y systemd. Ahorra RAM en una Pi de 4 GB y evita un problema conocido: Docker publica puertos saltándose las reglas de UFW.

**Cuidar la microSD.** Loki guarda solo 7 días y de Pi-hole solo se guardan las consultas bloqueadas.

**Un señuelo, cero falsos positivos.** Los escenarios por umbral (5 intentos SSH, 15 puertos…) pueden fallar en los dos sentidos. Tocar un servicio que no usa nadie es una señal limpia: por eso el escenario propio salta al primer evento.

## Recursos

Con todo funcionando, la Raspberry (4 GB) usa en torno a 1–1,5 GB de RAM. Comprobar con `free -h` y `systemd-cgtop`.

## Deshacer

```bash
sudo systemctl disable --now opencanary canary-telegram grafana-server loki alloy
sudo cp /etc/crowdsec/profiles.yaml.bak-fase8 /etc/crowdsec/profiles.yaml
sudo cp /etc/ufw/after.rules.bak-fase8 /etc/ufw/after.rules && sudo ufw reload
sudo cscli parsers install crowdsecurity/whitelists
sudo rm /etc/crowdsec/parsers/s02-enrich/homelab-whitelist.yaml /etc/crowdsec/config.yaml.local \
        /etc/crowdsec/parsers/s01-parse/homelab-opencanary.yaml /etc/crowdsec/scenarios/homelab-honeypot.yaml \
        /etc/crowdsec/acquis.d/homelab-*.yaml /etc/crowdsec/notifications/telegram.yaml
sudo systemctl restart crowdsec
```
