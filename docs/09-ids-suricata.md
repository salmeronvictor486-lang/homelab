# 9 · IDS de red con Suricata

**Objetivo:** añadir **detección por firmas** al SOC. CrowdSec detecta por comportamiento (muchos intentos, un toque al honeypot); Suricata mira el **contenido del tráfico** y lo compara con miles de firmas de ataques conocidos (reglas ET Open). Dos enfoques distintos sobre el mismo panel.

## Cómo encaja

```mermaid
flowchart LR
    atacante[kali-atacante<br/>192.168.1.192] -->|nmap, Shellshock, Nikto| pi
    subgraph pi[Raspberry Pi 5 · picloud]
        suri[Suricata<br/>reglas ET Open] --> eve[(eve.json)]
        eve --> alloy[Alloy]
        alloy --> loki[(Loki)] --> graf[Grafana · IDS]
    end
```

Suricata ve el tráfico que **llega a la Raspberry**, así que el atacante apunta a servicios reales de la Pi (22/53/80/443), no a los señuelos, para que aquí el protagonista sea el IDS.

## Requisitos

- La **fase 8** instalada (Loki, Alloy y Grafana en marcha).
- Las VMs de la fase 8: **kali-admin** (administración) y **kali-atacante**.

## Instalación

En la Raspberry, desde el repositorio:

```bash
git pull
sudo ./scripts/instalar-fase10.sh
```

El script detecta tu interfaz y tu red, instala Suricata, descarga las reglas ET Open, valida la config (`suricata -T`), conecta el `eve.json` a Loki por Alloy e instala el dashboard **IDS · Suricata**. Es repetible y guarda todo en `/var/log/homelab-fase10.log`.

## Comprobación (en la Raspberry)

```bash
systemctl status suricata --no-pager | head -5
sudo tail -n5 /var/log/suricata/eve.json | jq '.event_type' | sort | uniq -c
```

Prueba de humo estándar de Suricata (se lanza **desde la propia Pi** para que el IDS vea la respuesta):

```bash
curl -s http://testmynids.org/uid/index.html >/dev/null
sudo tail -n50 /var/log/suricata/eve.json | jq -r 'select(.event_type=="alert").alert.signature'
```

Debe aparecer **`GPL ATTACK_RESPONSE id check returned root`**: confirma que Suricata inspecciona el tráfico y que las reglas funcionan.

## Prueba con ataques reales (desde kali-atacante)

Con [`scripts/ataque-ids.sh`](../scripts/ataque-ids.sh), teniendo Grafana abierto en kali-admin:

```bash
./ataque-ids.sh 192.168.1.121
```

Lanza un escaneo con detección de versiones (`nmap -sV`), un intento de **Shellshock** en la cabecera `User-Agent`, un `User-Agent` de herramienta ofensiva y un escaneo con **Nikto**. En el dashboard **IDS · Suricata** verás subir las alertas, el top de firmas ET y las categorías.

| Ataque | Lo que detecta Suricata (ejemplos ET Open) |
|---|---|
| `nmap -sV` | sondas de descubrimiento y de versiones |
| Shellshock en `User-Agent` | `ET WEB_SERVER ... Shellshock` |
| Nikto | decenas de reglas `ET WEB_SERVER` / `POLICY` |

## Capturas para el README y LinkedIn

- [ ] `capturas/ids-grafana.png`: el dashboard IDS tras los ataques (top firmas + línea temporal).
- [ ] `capturas/ids-eve.png`: la salida de `eve.json` con la firma `id check returned root`.
- [ ] `capturas/ids-nikto.png`: la terminal de kali-atacante con el escaneo Nikto.

## Decisiones

**Suricata solo ve lo que le llega.** En una red doméstica con switch, la Pi no ve el tráfico ajeno; por eso los ataques se dirigen a la propia Pi (IDS "basado en host" sobre su interfaz). Para vigilar toda la red haría falta un puerto espejo en el router o poner la Pi como gateway.

**Solo alertas a Loki.** El `eve.json` registra también flujos, DNS y HTTP; se descartan en Alloy y solo se guardan las alertas, para no desgastar la microSD.

**Detección en capas.** El mismo ataque puede disparar Suricata (firma) y CrowdSec (comportamiento). Tener los dos es defensa en profundidad: una firma nueva cae con CrowdSec aunque no haya regla, y un ataque de una sola petición cae con Suricata aunque no supere ningún umbral.

## Deshacer

```bash
sudo systemctl disable --now suricata
sudo sed -i '/Suricata (fase 10)/,/^}/d' /etc/alloy/config.alloy   # revisa el archivo después
sudo rm -f /var/lib/grafana/dashboards/ids-suricata.json
sudo systemctl restart alloy grafana-server
```
