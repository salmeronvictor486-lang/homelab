#!/bin/bash
# Fase 8 · Honeypot + detecciones propias + SOC con Grafana
#
# Uso (en la Raspberry, desde la carpeta del repositorio):
#   sudo ADMIN_IP=192.168.1.XX ./scripts/instalar-fase8.sh
#
# ADMIN_IP = IP del equipo desde el que administras (nunca se bloquea).
# Requisitos: fases 3 (UFW), 5 (CrowdSec) y 6 (telegram.env) ya hechas.
# Se puede volver a ejecutar sin romper nada.
set -euo pipefail

REPO="$(cd "$(dirname "$0")/.." && pwd)"
TELEGRAM_ENV="/home/pi/red/telegram.env"
LAN="192.168.1.0/24"
OPENCANARY_VERSION="0.9.10"
LOG="/var/log/homelab-fase8.log"

paso() { echo -e "\n\033[1;36m==> $*\033[0m"; }
ok()   { echo -e "   \033[32m✔\033[0m $*"; }
fallo(){ echo -e "   \033[31m✘ $*\033[0m"; exit 1; }

exec > >(tee -a "$LOG") 2>&1
echo "---- $(date) ----"

# ---------------------------------------------------------------- 0. Comprobaciones
paso "0/8 Comprobaciones previas"
[[ $EUID -eq 0 ]] || fallo "Ejecuta con sudo."
[[ "$(uname -m)" == "aarch64" ]] || fallo "Pensado para Raspberry Pi OS de 64 bits."
[[ "${ADMIN_IP:-}" =~ ^192\.168\.1\.[0-9]{1,3}$ ]] || fallo "Falta ADMIN_IP (ej.: sudo ADMIN_IP=192.168.1.50 $0)"
[[ -f "$TELEGRAM_ENV" ]] || fallo "No existe $TELEGRAM_ENV (fase 6)."
command -v cscli >/dev/null || fallo "CrowdSec no está instalado (fase 5)."
ufw status | grep -q "Status: active" || fallo "UFW no está activo (fase 3)."
# shellcheck source=/dev/null
source "$TELEGRAM_ENV"
[[ -n "${TOKEN:-}" && -n "${CHAT_ID:-}" ]] || fallo "telegram.env debe tener TOKEN y CHAT_ID."
ok "Todo listo. Equipo de administración: $ADMIN_IP"

# ---------------------------------------------------------------- 1. Paquetes
paso "1/8 Paquetes base"
apt-get update -qq
apt-get install -y -qq jq curl gpg python3-venv python3-dev build-essential libssl-dev libffi-dev >/dev/null
ok "jq, python3-venv y compiladores instalados"

# ---------------------------------------------------------------- 2. Honeypot
paso "2/8 OpenCanary (honeypot) sin privilegios"
id opencanary &>/dev/null || useradd --system --no-create-home --home-dir /nonexistent --shell /usr/sbin/nologin opencanary
[[ -x /opt/opencanary/bin/twistd ]] || python3 -m venv /opt/opencanary
/opt/opencanary/bin/pip install -q --upgrade pip
/opt/opencanary/bin/pip install -q "opencanary==${OPENCANARY_VERSION}"

install -d -m 750 -o root -g opencanary /etc/opencanaryd
install -m 640 -o root -g opencanary "$REPO/config/opencanary/opencanary.conf" /etc/opencanaryd/opencanary.conf
install -d -m 2750 -o opencanary -g adm /var/log/opencanary
touch /var/log/opencanary/opencanary.log
chown opencanary:adm /var/log/opencanary/opencanary.log && chmod 640 /var/log/opencanary/opencanary.log
install -m 644 "$REPO/config/opencanary/logrotate" /etc/logrotate.d/opencanary
# Permitir que el honeypot (sin privilegios) abra los puertos 21 y 23
echo "net.ipv4.ip_unprivileged_port_start=21" > /etc/sysctl.d/99-opencanary-ports.conf
sysctl --system >/dev/null
install -m 644 "$REPO/config/systemd/opencanary.service" /etc/systemd/system/opencanary.service
systemctl daemon-reload
systemctl enable --now opencanary
systemctl restart opencanary
sleep 8
for p in 21 23 2222 3306 3389 8088; do
  ss -ltn "sport = :$p" | grep -q LISTEN && ok "Señuelo escuchando en $p" || fallo "El puerto $p no escucha (journalctl -u opencanary)"
done

# ---------------------------------------------------------------- 3. Avisos Telegram del honeypot
paso "3/8 Avisos de Telegram del honeypot"
install -m 755 "$REPO/scripts/canary-telegram.sh" /usr/local/bin/canary-telegram.sh
install -m 644 "$REPO/config/systemd/canary-telegram.service" /etc/systemd/system/canary-telegram.service
install -m 755 -o pi -g pi "$REPO/scripts/vigila.sh" /home/pi/red/vigila.sh   # ahora también escribe en journald
systemctl daemon-reload
systemctl enable --now canary-telegram
systemctl restart canary-telegram
ok "canary-telegram activo"

# ---------------------------------------------------------------- 4. Cortafuegos
paso "4/8 UFW: señuelos, Grafana y registro de escaneos"
for p in 21 23 2222 3306 3389 8088; do
  ufw allow from "$LAN" to any port "$p" proto tcp comment "Honeypot" >/dev/null
done
ufw allow from "$LAN" to any port 3000 proto tcp comment "Grafana LAN" >/dev/null
ufw logging low >/dev/null
# UFW limita su registro a 3 líneas/min: no basta para ver un escaneo.
# Esta regla registra los SYN a puertos cerrados (con un límite alto) para CrowdSec.
if ! grep -q 'UFW SCAN' /etc/ufw/after.rules; then
  cp /etc/ufw/after.rules /etc/ufw/after.rules.bak-fase8
  sed -i '0,/^COMMIT/s//# homelab: registra los SYN a puertos cerrados (detección de escaneos con CrowdSec)\n-A ufw-after-input -p tcp --syn -m limit --limit 100\/second --limit-burst 200 -j LOG --log-prefix "[UFW SCAN] "\n\nCOMMIT/' /etc/ufw/after.rules
fi
ufw reload >/dev/null
ok "Reglas añadidas (sudo ufw status numbered)"

# ---------------------------------------------------------------- 5. CrowdSec
paso "5/8 CrowdSec: detecciones propias y avisos"
cscli hub update >/dev/null
cscli collections install crowdsecurity/iptables >/dev/null 2>&1 || true

# Lista blanca propia en vez de la que ignora todas las IP privadas
cscli parsers remove crowdsecurity/whitelists --force >/dev/null 2>&1 || true
install -d /etc/crowdsec/parsers/s01-parse /etc/crowdsec/parsers/s02-enrich /etc/crowdsec/scenarios /etc/crowdsec/acquis.d
sed "s/__ADMIN_IP__/${ADMIN_IP}/" "$REPO/config/crowdsec/parsers/s02-enrich/homelab-whitelist.yaml.plantilla" \
  > /etc/crowdsec/parsers/s02-enrich/homelab-whitelist.yaml
install -m 644 "$REPO/config/crowdsec/parsers/s01-parse/homelab-opencanary.yaml" /etc/crowdsec/parsers/s01-parse/
install -m 644 "$REPO/config/crowdsec/scenarios/homelab-honeypot.yaml" /etc/crowdsec/scenarios/

# Fuentes: solo añade SSH/kernel por journald si no se leen ya de /var/log
install -m 644 "$REPO/config/crowdsec/acquis.d/homelab-opencanary.yaml" /etc/crowdsec/acquis.d/
grep -rqs 'auth.log' /etc/crowdsec/acquis.yaml /etc/crowdsec/acquis.d/ \
  || install -m 644 "$REPO/config/crowdsec/acquis.d/homelab-ssh.yaml" /etc/crowdsec/acquis.d/
grep -rqs 'kern.log\|_TRANSPORT=kernel' /etc/crowdsec/acquis.yaml /etc/crowdsec/acquis.d/ \
  || install -m 644 "$REPO/config/crowdsec/acquis.d/homelab-kernel.yaml" /etc/crowdsec/acquis.d/

# Perfiles (bloqueo 1 h + Telegram) y notificación con el token real (600, fuera del repo)
[[ -f /etc/crowdsec/profiles.yaml.bak-fase8 ]] || cp /etc/crowdsec/profiles.yaml /etc/crowdsec/profiles.yaml.bak-fase8
install -m 644 "$REPO/config/crowdsec/profiles.yaml" /etc/crowdsec/profiles.yaml
sed -e "s/__TOKEN__/${TOKEN}/" -e "s/__CHAT_ID__/${CHAT_ID}/" \
  "$REPO/config/crowdsec/notifications/telegram.yaml.plantilla" > /etc/crowdsec/notifications/telegram.yaml
chmod 600 /etc/crowdsec/notifications/telegram.yaml
install -m 644 "$REPO/config/crowdsec/config.yaml.local" /etc/crowdsec/config.yaml.local

# El plugin de notificaciones corre como root (evita el fallo de socket en el /tmp privado de root)
sed -i -E 's/(user:[[:space:]]*)nobody/\1root/; s/(group:[[:space:]]*)nogroup/\1root/' /etc/crowdsec/config.yaml

crowdsec -c /etc/crowdsec/config.yaml -t || fallo "La configuración de CrowdSec no es válida"
systemctl restart crowdsec
sleep 5
systemctl is-active --quiet crowdsec && ok "CrowdSec reiniciado" || fallo "CrowdSec no arranca (journalctl -u crowdsec)"
cscli scenarios list -o raw | grep -q 'homelab/honeypot-touch' && ok "Escenario propio cargado: homelab/honeypot-touch"

# ---------------------------------------------------------------- 6. Repositorio de Grafana
paso "6/8 Grafana, Loki y Alloy (paquetes oficiales)"
install -d -m 755 /etc/apt/keyrings
[[ -f /etc/apt/keyrings/grafana.gpg ]] || curl -fsSL https://apt.grafana.com/gpg.key | gpg --dearmor -o /etc/apt/keyrings/grafana.gpg
echo "deb [signed-by=/etc/apt/keyrings/grafana.gpg] https://apt.grafana.com stable main" > /etc/apt/sources.list.d/grafana.list
apt-get update -qq
apt-get install -y -qq grafana loki alloy >/dev/null
ok "Paquetes instalados"

# ---------------------------------------------------------------- 7. Loki y Alloy
paso "7/8 Loki (almacén de registros) y Alloy (recolector)"
getent group loki >/dev/null || groupadd --system loki
id loki &>/dev/null || useradd --system -g loki --no-create-home --shell /usr/sbin/nologin loki
install -d -m 750 -o loki -g loki /var/lib/loki
install -m 644 "$REPO/config/loki/config.yml" /etc/loki/config.yml
loki -config.file=/etc/loki/config.yml -verify-config >/dev/null || fallo "config.yml de Loki no válido"
systemctl enable --now loki && systemctl restart loki

install -m 644 "$REPO/config/alloy/config.alloy" /etc/alloy/config.alloy
alloy fmt /etc/alloy/config.alloy >/dev/null || fallo "config.alloy no válido"
usermod -aG adm,systemd-journal alloy
getent group pihole >/dev/null && usermod -aG pihole alloy
systemctl enable --now alloy && systemctl restart alloy

for _ in $(seq 1 30); do curl -fs http://127.0.0.1:3100/ready >/dev/null && break; sleep 2; done
curl -fs http://127.0.0.1:3100/ready >/dev/null && ok "Loki listo" || fallo "Loki no responde (journalctl -u loki)"
systemctl is-active --quiet alloy && ok "Alloy enviando registros" || fallo "Alloy no arranca (journalctl -u alloy)"

# ---------------------------------------------------------------- 8. Grafana
paso "8/8 Grafana con el dashboard SOC"
PASS_FILE=/root/grafana-admin.txt
[[ -f $PASS_FILE ]] || (umask 077; openssl rand -base64 18 > $PASS_FILE)
GF_PASS="$(cat $PASS_FILE)"
(umask 027; printf 'GF_SECURITY_ADMIN_PASSWORD=%s\n' "$GF_PASS" > /etc/grafana/homelab.env)
chgrp grafana /etc/grafana/homelab.env
install -d /etc/systemd/system/grafana-server.service.d
install -m 644 "$REPO/config/grafana/grafana-homelab.conf" /etc/systemd/system/grafana-server.service.d/homelab.conf
install -m 644 "$REPO/config/grafana/provisioning/datasources/loki.yaml" /etc/grafana/provisioning/datasources/loki.yaml
install -m 644 "$REPO/config/grafana/provisioning/dashboards/homelab.yaml" /etc/grafana/provisioning/dashboards/homelab.yaml
install -d -o grafana -g grafana /var/lib/grafana/dashboards
install -m 644 -o grafana -g grafana "$REPO/config/grafana/dashboards/homelab-soc.json" /var/lib/grafana/dashboards/
systemctl daemon-reload
systemctl enable --now grafana-server && systemctl restart grafana-server
for _ in $(seq 1 45); do curl -fs http://127.0.0.1:3000/api/health >/dev/null && break; sleep 2; done
# Por si Grafana ya existía: fija la contraseña igualmente
grafana cli --homepath /usr/share/grafana --config /etc/grafana/grafana.ini admin reset-admin-password "$GF_PASS" >/dev/null 2>&1 \
  || grafana-cli --homepath /usr/share/grafana admin reset-admin-password "$GF_PASS" >/dev/null 2>&1 || true
chown -R grafana:grafana /var/lib/grafana
curl -fs http://127.0.0.1:3000/api/health >/dev/null && ok "Grafana listo" || fallo "Grafana no responde (journalctl -u grafana-server)"

# ---------------------------------------------------------------- Resumen
paso "Resumen"
for s in opencanary canary-telegram crowdsec crowdsec-firewall-bouncer loki alloy grafana-server; do
  printf "   %-28s %s\n" "$s" "$(systemctl is-active $s)"
done
free -h | awk '/Mem:/ {print "   RAM usada: "$3" de "$2}'
echo
echo "   Grafana:   http://192.168.1.121:3000   (usuario admin, contraseña en $PASS_FILE)"
echo "   Prueba de aviso:  sudo cscli notifications test telegram_homelab"
echo "   Registro completo: $LOG"
