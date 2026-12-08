#!/bin/bash
# Avisa por Telegram de cada interacción con el honeypot (OpenCanary).
# Lee el registro JSON en tiempo real y envía: IP atacante, servicio señuelo
# y credenciales que ha probado. Máximo 1 aviso por IP y puerto cada 5 minutos.
# Lo lanza systemd (canary-telegram.service) como usuario sin privilegios.
set -u

LOG="${CANARY_LOG:-/var/log/opencanary/opencanary.log}"
ENV_FILE="${TELEGRAM_ENV:-/home/pi/red/telegram.env}"
API="${TELEGRAM_API:-https://api.telegram.org}"
ESPERA=300

# shellcheck source=/dev/null
source "$ENV_FILE"   # TOKEN=... y CHAT_ID=...

servicio() {
  case "$1" in
    21) echo "FTP" ;;   23) echo "Telnet" ;; 2222) echo "SSH" ;;
    3306) echo "MySQL" ;; 3389) echo "RDP" ;; 8088) echo "Web (login NAS)" ;;
    *) echo "puerto $1" ;;
  esac
}

declare -A ultimo

tail -n0 -F "$LOG" 2>/dev/null | while IFS= read -r linea; do
  IFS=$'\t' read -r tipo ip puerto usuario clave < <(
    jq -r '[.logtype, .src_host, .dst_port,
            (.logdata.USERNAME // "-"), (.logdata.PASSWORD // "-")] | @tsv' \
      <<<"$linea" 2>/dev/null
  ) || continue

  # Los logtype 1xxx son mensajes internos (arranque, etc.): no son ataques
  [[ "$tipo" =~ ^[0-9]+$ ]] || continue
  (( tipo >= 1000 && tipo < 2000 )) && continue

  clave_aviso="$ip:$puerto"
  ahora=$(date +%s)
  (( ahora - ${ultimo[$clave_aviso]:-0} < ESPERA )) && continue
  ultimo[$clave_aviso]=$ahora

  texto="🍯 HONEYPOT TOCADO
IP: $ip
Servicio señuelo: $(servicio "$puerto")
Usuario probado: $usuario
Contraseña probada: $clave
Hora: $(date '+%d/%m/%Y %H:%M:%S')
CrowdSec ya ha bloqueado esta IP."

  curl -s --max-time 10 "${API}/bot${TOKEN}/sendMessage" \
    --data-urlencode "chat_id=${CHAT_ID}" \
    --data-urlencode "text=${texto}" > /dev/null
done
