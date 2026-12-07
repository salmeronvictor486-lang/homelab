# 6 · Alertas de red con Nmap y Telegram

**Objetivo:** recibir un aviso en el móvil cuando se conecta a la red un aparato que no conozco.

## Cómo funciona

1. Cada 15 minutos, `cron` (de root) lanza el script.
2. Nmap hace un escaneo de descubrimiento (`-sn`) de `192.168.1.0/24`.
3. Cada MAC se compara con la lista de aparatos conocidos.
4. Si una no está, un bot de Telegram me envía un aviso y la MAC pasa a la lista.

## Bot de Telegram

- `@BotFather` → `/newbot` → token.
- `chat_id` desde `https://api.telegram.org/bot<TOKEN>/getUpdates`.
- Ambos se guardan en la Raspberry en `~/red/telegram.env` con `chmod 600`. **No están en este repositorio.**

## Script

Está en [`scripts/vigila.sh`](../scripts/vigila.sh). En la Raspberry se copia a `~/red/vigila.sh`.

```bash
#!/bin/bash
# Avisa por Telegram cuando aparece un dispositivo nuevo en la red
RED="192.168.1.0/24"
DIR="/home/pi/red"
source "$DIR/telegram.env"

nmap -sn "$RED" | awk '/MAC Address/ {print $3, $4, $5, $6}' | while read -r mac resto; do
  if ! grep -qi "$mac" "$DIR/conocidos.txt"; then
    curl -s "https://api.telegram.org/bot${TOKEN}/sendMessage" \
      --data-urlencode "chat_id=${CHAT_ID}" \
      --data-urlencode "text=🚨 Dispositivo nuevo en la red: $mac $resto" > /dev/null
    echo "$mac $resto" >> "$DIR/conocidos.txt"
  fi
done
```

```bash
sudo nmap -sn 192.168.1.0/24 | awk '/MAC Address/ {print $3, $4, $5, $6}' > ~/red/conocidos.txt
chmod +x ~/red/vigila.sh
(sudo crontab -l 2>/dev/null; echo "*/15 * * * * /home/pi/red/vigila.sh") | sudo crontab -
```

## Resultado

![Aviso de Telegram](../capturas/alerta-telegram.png)

> Los móviles con MAC aleatoria por red pueden aparecer como nuevos: se añaden a `conocidos.txt`.
