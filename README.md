# Homelab de ciberseguridad · Raspberry Pi 5

Mi propio servidor en casa, montado y asegurado por mí: una Raspberry Pi 5 de 4 GB que bloquea la publicidad de toda la red, guarda archivos, frena ataques, me avisa al móvil si se conecta un aparato desconocido y hace copias cifradas cada noche.

Además tiene un **honeypot** con 6 servicios señuelo, **reglas de detección escritas por mí** para CrowdSec y un **panel tipo SOC** en Grafana. Lo comprobé con un **simulacro de ataque** desde otro equipo: escaneo, login en un señuelo y fuerza bruta SSH, todo mapeado a MITRE ATT&CK y bloqueado automáticamente.

Lo hice para practicar con algo real lo que estudio en ASIR: administración de Linux, redes, bastionado y copias de seguridad.

<p align="center">
  <img src="fotos/raspberry-pi-5.jpg" alt="Raspberry Pi 5 con refrigeración activa" width="45%">
  <img src="fotos/placa-en-caja.jpg" alt="Raspberry Pi 5 en su caja oficial" width="45%">
</p>

## Resultados

| | |
|---|---|
| **59 → 72** | puntuación de seguridad en Lynis, antes y después del bastionado |
| **80.609** | dominios de anuncios y rastreo en las listas de bloqueo de Pi-hole |
| **0** | puertos abiertos en el router (VPN con Tailscale) |
| **5** | puertos en el cortafuegos, todos solo para la red local |
| **15 min** | cada cuánto se escanea la red en busca de aparatos nuevos |
| **1 noche** | frecuencia de las copias cifradas, con la restauración comprobada |
| **6** | servicios señuelo en el honeypot (FTP, Telnet, SSH, MySQL, RDP, web) |
| **1 intento** | basta para bloquear a quien toca un señuelo (escenario propio de CrowdSec) |
| **3/3** | técnicas del simulacro detectadas y bloqueadas (T1046, T1110, T1110.001) |

## Esquema de la red

```mermaid
flowchart LR
    internet((Internet)) --- router[Router<br/>sin puertos abiertos]
    movil[Móvil fuera de casa] -. Tailscale .-> pi
    router --- equipos[Equipos de casa]
    router --- pi
    subgraph pi[Raspberry Pi 5 · picloud]
        direction TB
        pihole[Pi-hole · DNS]
        nas[NAS · Samba]
        fw[UFW + SSH con clave]
        cs[CrowdSec]
        scan[Nmap + Telegram]
        backup[restic]
        canary[OpenCanary · señuelos]
        soc[Alloy + Loki + Grafana]
    end
    pi -. avisos .-> tg[Telegram]
```

## Servicios

| Servicio | Para qué | Puerto | Abierto a |
|---|---|---|---|
| SSH | Administración, solo con clave y sin root | 22/tcp | Red local |
| Pi-hole | DNS con bloqueo de anuncios y rastreadores (subida: Quad9) | 53 | Red local |
| Panel de Pi-hole | Estadísticas y configuración | 80/tcp, 443/tcp | Red local |
| Samba | NAS con carpeta compartida en `/srv/nas` | 445/tcp | Red local |
| Tailscale | VPN para entrar desde fuera | — (sin puertos abiertos) | Mis dispositivos |
| CrowdSec | Detecta ataques en los registros y bloquea esas IP con iptables | — | — |
| Nmap + Telegram | Escaneo de red cada 15 minutos con aviso al móvil | — | — |
| restic | Copias cifradas diarias a las 3:00 | — | — |
| OpenCanary | Honeypot: FTP, Telnet, SSH, MySQL, RDP y login de NAS falsos | 21, 23, 2222, 3306, 3389, 8088/tcp | Red local |
| Grafana | Dashboard SOC con los registros de todo (Loki + Alloy) | 3000/tcp | Red local |

**Sistema:** Raspberry Pi OS Lite 64 bits (Debian 13), sin escritorio. Se administra por SSH.

## Fases

1. [Sistema y primer arranque](docs/00-sistema.md)
2. [Pi-hole](docs/01-pihole.md)
3. [NAS con Samba](docs/02-nas.md)
4. [Bastionado: SSH, UFW, sysctl y Lynis](docs/03-bastionado.md)
5. [VPN con Tailscale](docs/04-vpn-tailscale.md)
6. [CrowdSec](docs/05-crowdsec.md)
7. [Alertas de red con Nmap y Telegram](docs/06-alertas-nmap.md)
8. [Copias cifradas con restic](docs/07-copias-restic.md)
9. [Honeypot, detecciones propias y SOC con Grafana](docs/08-soc-honeypot.md)

## Capturas

**Panel de Pi-hole: 80.609 dominios en las listas de bloqueo**

![Panel de Pi-hole](capturas/pihole.png)

**Lynis después del bastionado**

![Lynis: Hardening index 72 con 250 pruebas](capturas/lynis.png)

**Cortafuegos UFW: 5 puertos, solo para la red local**

![sudo ufw status verbose](capturas/ufw.png)

**CrowdSec bloqueando una IP de prueba**

![sudo cscli decisions list](capturas/crowdsec.png)

**Aviso en el móvil al conectarse un aparato nuevo** (MAC difuminada)

![Aviso de Telegram](capturas/alerta-telegram.png)

## Simulacro de ataque

Desde una máquina virtual Kali Linux conectada a la red en modo puente, con [`scripts/simulacro.sh`](scripts/simulacro.sh), ataqué mi propia Raspberry en tres fases. Cada una se detectó y bloqueó sola, con aviso al móvil.

| Fase | Técnica | MITRE ATT&CK | Detección | Respuesta |
|---|---|---|---|---|
| 1 | Escaneo de puertos | T1046 | Regla `[UFW SCAN]` + CrowdSec | Bloqueo + Telegram |
| 2 | Login en servicio señuelo | T1110 / T1021 | OpenCanary + escenario propio | Bloqueo al 1.er intento + Telegram |
| 3 | Fuerza bruta SSH | T1110.001 | CrowdSec `ssh-bf` | Bloqueo + Telegram |

### Capturas del simulacro

**Dashboard SOC en Grafana tras las tres fases** — contadores, actividad del ataque, credenciales que probó el atacante y cobertura MITRE.

![Dashboard SOC en Grafana](capturas/grafana-soc.png)

**Las tres técnicas detectadas y bloqueadas** (`sudo cscli alerts list`) sobre la IP de la VM atacante.

![cscli alerts list con las tres técnicas](capturas/cscli-alerts.png)

**Mi parser y mi escenario propios funcionando** (`sudo cscli explain`): el evento del FTP señuelo pasa por `homelab/opencanary-logs` y dispara `homelab/honeypot-touch`.

![cscli explain con el parser propio](capturas/cscli-explain.png)

**Avisos en el móvil** (Telegram): el escaneo y la fuerza bruta SSH, bloqueados en segundos.

<p align="center">
  <img src="capturas/telegram-escaneo.png" alt="Aviso de Telegram: escaneo bloqueado" width="32%">
  <img src="capturas/telegram-ssh.png" alt="Aviso de Telegram: fuerza bruta SSH bloqueada" width="32%">
</p>

**El ataque desde la VM Kali** (fuerza bruta SSH): 12 intentos rechazados y la IP acto seguido bloqueada.

![Fuerza bruta SSH desde Kali](capturas/simulacro-kali.png)

Detalles, decisiones y cómo repetirlo: [fase 8](docs/08-soc-honeypot.md).

## Cómo reproducirlo

Cada fase está explicada paso a paso, con sus comandos, en [`docs/`](docs/). El script de alertas está en [`scripts/vigila.sh`](scripts/vigila.sh) y la fase 8 se instala entera con [`scripts/instalar-fase8.sh`](scripts/instalar-fase8.sh); su configuración está en [`config/`](config/).

La instalación la lanzo desde mi portátil por SSH, con un script que ejecuta todas las fases y guarda los registros. Así puedo reinstalar la Raspberry desde cero en un solo paso.

Los secretos (token del bot de Telegram, contraseña de restic, claves) no están en el repositorio: se guardan solo en la Raspberry, con permisos `600`.

## Problemas que me encontré

**La microSD era falsa.** El sistema empezó a dar errores EXT4. Al revisar la tarjeta, el fabricante era desconocido (`0x000005`) y el nombre, «asdfg»: no tenía la capacidad que anunciaba y fallaba al escribir al final. Toca cambiarla por una original y reinstalar, cosa que los scripts hacen fácil.

**Mi Mac no pasa por Pi-hole.** Usa el DNS que le da el router, así que sus consultas no se filtran. La solución es poner la IP de la Raspberry como DNS en el DHCP del router, o configurarla a mano en cada equipo.

**UFW casi no registraba los escaneos.** Limita su registro a 3 líneas por minuto, y CrowdSec necesita ver 15 puertos en 5 segundos. Añadí una regla propia que registra los SYN a puertos cerrados con un límite alto.

**CrowdSec ignoraba mi red local.** Su lista blanca incluye todas las IP privadas. En casa, sin puertos abiertos, el riesgo real es un aparato de dentro comprometido, así que la cambié por una que solo excluye la infraestructura.

**No quería abrir puertos.** En vez de WireGuard con reenvío de puertos, elegí Tailscale: la VPN funciona sin exponer nada a internet y el router queda con 0 puertos abiertos.

## Lo que aprendí

- Medir antes de cambiar: Lynis me dio un número de partida y otro final para comprobar que el bastionado sirve.
- Abrir solo lo necesario y solo a quien lo necesita: cada regla del cortafuegos tiene un motivo.
- Una copia no vale hasta que se restaura: probé a recuperar los archivos y compararlos con los originales.
- Diagnosticar el hardware también es sistemas: los errores de disco venían de una tarjeta falsa, no del software.
- Automatizar la instalación: con los scripts, reinstalar es un comando y no una tarde.
- Una defensa no está probada hasta que la atacas: el simulacro me enseñó que UFW casi no registraba los escaneos.
- Escribir detecciones propias: un parser y un escenario de CrowdSec para un honeypot, con cero falsos positivos.
- Defensa en profundidad también para el honeypot: corre sin root y aislado con systemd.

## Próximos pasos

- [ ] Cambiar la microSD falsa por una original y reinstalar con los scripts.
- [ ] Llevar las copias a un disco USB aparte y tener otra copia fuera de casa (regla 3-2-1).
- [ ] Poner Pi-hole como DNS de toda la red desde el router.
- [ ] Canarytokens (archivos trampa) en la carpeta del NAS.
- [ ] Alertas de Grafana para resumir la actividad semanal.

---

**Víctor Salmerón Gavilán** · Técnico IT · estudiante de DAM y ASIR · [victorsalmeron.dev](https://victorsalmeron.dev/)
