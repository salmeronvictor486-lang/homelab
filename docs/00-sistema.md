# 0 · Sistema y primer arranque

**Objetivo:** una Raspberry Pi 5 sin escritorio, accesible por SSH solo con clave y con IP fija.

## Instalación

- Sistema: **Raspberry Pi OS Lite 64 bits** (Debian 13), grabado con Raspberry Pi Imager.
- En la personalización de Imager: nombre `picloud`, usuario `pi`, zona horaria Europe/Madrid y SSH **solo con clave pública**.
- Conectada al router por cable.

```bash
# En el portátil: clave SSH
ssh-keygen -t ed25519
ssh pi@picloud.local

# En la Raspberry: sistema al día
sudo apt update && sudo apt full-upgrade -y
sudo reboot
```

## IP fija

Reserva DHCP en el router para la MAC de `eth0` → **192.168.1.121**.

```bash
hostname -I
cat /etc/os-release
free -h
df -h
```

## Comprobación

`ssh pi@192.168.1.121` entra sin pedir contraseña y `hostname -I` muestra la IP reservada.
