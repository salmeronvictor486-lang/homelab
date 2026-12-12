#!/bin/bash
# Fase 10 · IDS de red con Suricata
#
# Añade detección por firmas (Suricata + reglas ET Open) al SOC de la fase 8:
# Suricata vigila el tráfico que llega a la Raspberry, sus alertas van a Loki
# por Alloy y se ven en un dashboard propio de Grafana, junto a CrowdSec.
#
# Uso (en la Raspberry, desde la carpeta del repositorio):
#   sudo ./scripts/instalar-fase10.sh
#
# Requisito: la fase 8 ya instalada (Loki, Alloy y Grafana en marcha).
# Se puede volver a ejecutar sin romper nada.
set -euo pipefail

REPO="$(cd "$(dirname "$0")/.." && pwd)"
LOG="/var/log/homelab-fase10.log"

paso() { echo -e "\n\033[1;36m==> $*\033[0m"; }
ok()   { echo -e "   \033[32m✔\033[0m $*"; }
fallo(){ echo -e "   \033[31m✘ $*\033[0m"; exit 1; }

exec > >(tee -a "$LOG") 2>&1
echo "---- $(date) ----"

# ---------------------------------------------------------------- 0. Comprobaciones
paso "0/6 Comprobaciones previas"
[[ $EUID -eq 0 ]] || fallo "Ejecuta con sudo."
systemctl is-active --quiet loki        || fallo "Loki no está activo (haz antes la fase 8)."
systemctl is-active --quiet alloy       || fallo "Alloy no está activo (haz antes la fase 8)."
systemctl is-active --quiet grafana-server || fallo "Grafana no está activo (haz antes la fase 8)."

IFACE="$(ip -o route show default | awk '{print $5; exit}')"
[[ -n "$IFACE" ]] || fallo "No encuentro la interfaz de red por defecto."
CIDR="$(ip -o -4 addr show "$IFACE" | awk '{print $4; exit}')"
NET="$(python3 -c "import ipaddress,sys; print(ipaddress.ip_network(sys.argv[1], strict=False))" "$CIDR")"
ok "Interfaz: $IFACE   Red local (HOME_NET): $NET"

# ---------------------------------------------------------------- 1. Instalar Suricata
paso "1/6 Instalar Suricata"
apt-get update -qq
apt-get install -y -qq suricata jq >/dev/null
ok "Suricata $(suricata -V 2>/dev/null | grep -o '[0-9.]*' | head -1) instalado"

# ---------------------------------------------------------------- 2. Configurar
paso "2/6 Configurar interfaz, HOME_NET y salida eve.json"
# Interfaz y modo de captura (forma Debian: /etc/default/suricata)
if [[ -f /etc/default/suricata ]]; then
  grep -q '^IFACE='      /etc/default/suricata && sed -i "s/^IFACE=.*/IFACE=${IFACE}/"            /etc/default/suricata || echo "IFACE=${IFACE}"          >> /etc/default/suricata
  grep -q '^LISTENMODE=' /etc/default/suricata && sed -i "s/^LISTENMODE=.*/LISTENMODE=af-packet/" /etc/default/suricata || echo "LISTENMODE=af-packet" >> /etc/default/suricata
fi
# HOME_NET = tu red local, y community-id para correlacionar con otros registros
cp /etc/suricata/suricata.yaml /etc/suricata/suricata.yaml.bak-fase10 2>/dev/null || true
sed -i -E "s#^(\\s*HOME_NET:).*#\\1 \"[${NET}]\"#" /etc/suricata/suricata.yaml
sed -i -E "s#^(\\s*community-id:)\\s*false#\\1 true#" /etc/suricata/suricata.yaml
ok "Interfaz $IFACE y HOME_NET $NET aplicados"

# ---------------------------------------------------------------- 3. Reglas ET Open
paso "3/6 Descargar reglas ET Open (suricata-update)"
suricata-update --no-test >/dev/null 2>&1 || suricata-update >/dev/null
REGLAS=$(wc -l < /var/lib/suricata/rules/suricata.rules 2>/dev/null || echo 0)
[[ "$REGLAS" -gt 1000 ]] && ok "Reglas cargadas: $REGLAS" || fallo "No se descargaron las reglas (¿internet?)"

paso "Validando configuración (suricata -T)"
suricata -T -c /etc/suricata/suricata.yaml >/dev/null 2>&1 && ok "Configuración válida" || fallo "suricata -T falló (revisa /etc/suricata/suricata.yaml)"

systemctl enable --now suricata >/dev/null 2>&1 || true
systemctl restart suricata
sleep 5
systemctl is-active --quiet suricata && ok "Suricata en marcha sobre $IFACE" || fallo "Suricata no arranca (journalctl -u suricata)"

# ---------------------------------------------------------------- 4. Alloy → Loki
paso "4/6 Enviar las alertas de Suricata a Loki (Alloy)"
ALLOY=/etc/alloy/config.alloy
if ! grep -q 'job = "suricata"' "$ALLOY" 2>/dev/null; then
  cat "$REPO/config/alloy/suricata-snippet.alloy" >> "$ALLOY"
  ok "Bloque de Suricata añadido a Alloy"
else
  ok "Alloy ya tenía el bloque de Suricata"
fi
# Alloy debe poder leer el eve.json
usermod -aG adm alloy 2>/dev/null || true
chmod 644 /var/log/suricata/eve.json 2>/dev/null || true
alloy fmt "$ALLOY" >/dev/null || fallo "config.alloy no válido tras añadir Suricata"
systemctl restart alloy
sleep 3
systemctl is-active --quiet alloy && ok "Alloy reiniciado" || fallo "Alloy no arranca (journalctl -u alloy)"

# ---------------------------------------------------------------- 5. Dashboard de Grafana
paso "5/6 Dashboard de Grafana para el IDS"
install -m 644 -o grafana -g grafana "$REPO/config/grafana/dashboards/ids-suricata.json" /var/lib/grafana/dashboards/
systemctl restart grafana-server
for _ in $(seq 1 30); do curl -fs http://127.0.0.1:3000/api/health >/dev/null && break; sleep 2; done
ok "Dashboard 'IDS · Suricata' instalado"

# ---------------------------------------------------------------- 6. Resumen
paso "6/6 Resumen"
for s in suricata alloy loki grafana-server; do printf "   %-16s %s\n" "$s" "$(systemctl is-active $s)"; done
echo
echo "   Prueba rápida (en la PROPIA Raspberry):"
echo "     curl -s http://testmynids.org/uid/index.html >/dev/null"
echo "   y mira la alerta 'GPL ATTACK_RESPONSE id check returned root':"
echo "     sudo tail -n50 /var/log/suricata/eve.json | jq 'select(.event_type==\"alert\").alert.signature'"
echo
echo "   Grafana: http://192.168.1.121:3000  → dashboard 'IDS · Suricata · picloud'"
echo "   Registro completo: $LOG"
