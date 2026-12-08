#!/bin/bash
# Avisa por Telegram cuando aparece un dispositivo nuevo en la red.
# Se ejecuta como root cada 15 minutos desde cron:
#   */15 * * * * /home/pi/red/vigila.sh
# El token y el chat_id están en telegram.env (chmod 600), fuera del repositorio:
#   TOKEN=...
#   CHAT_ID=...

RED="192.168.1.0/24"
DIR="/home/pi/red"
source "$DIR/telegram.env"

nmap -sn "$RED" | awk '/MAC Address/ {print $3, $4, $5, $6}' | while read -r mac resto; do
  if ! grep -qi "$mac" "$DIR/conocidos.txt"; then
    curl -s "https://api.telegram.org/bot${TOKEN}/sendMessage" \
      --data-urlencode "chat_id=${CHAT_ID}" \
      --data-urlencode "text=🚨 Dispositivo nuevo en la red: $mac $resto" > /dev/null
    logger -t vigila "Dispositivo nuevo en la red: $mac $resto"   # para Grafana
    echo "$mac $resto" >> "$DIR/conocidos.txt"
  fi
done
