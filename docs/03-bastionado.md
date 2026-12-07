# 3 · Bastionado: SSH, UFW, sysctl y Lynis

**Objetivo:** reducir lo que se puede atacar y medirlo con Lynis antes y después.

## 1. Auditoría inicial

```bash
sudo apt install -y lynis
sudo lynis audit system        # Hardening index inicial: 59
```

## 2. SSH solo con clave y sin root

`/etc/ssh/sshd_config.d/10-bastionado.conf`:

```
PasswordAuthentication no
PermitRootLogin no
MaxAuthTries 3
X11Forwarding no
```

```bash
sudo sshd -t && sudo systemctl restart ssh   # sin cerrar la sesión abierta
```

## 3. Cortafuegos UFW

Todo cerrado por defecto y 5 puertos abiertos, solo para la red local:

```bash
sudo apt install -y ufw
sudo ufw default deny incoming
sudo ufw default allow outgoing
sudo ufw allow from 192.168.1.0/24 to any port 22 proto tcp comment 'SSH LAN'
sudo ufw allow from 192.168.1.0/24 to any port 53 comment 'DNS Pi-hole'
sudo ufw allow from 192.168.1.0/24 to any port 80 proto tcp comment 'Panel Pi-hole'
sudo ufw allow from 192.168.1.0/24 to any port 443 proto tcp comment 'Panel Pi-hole'
sudo ufw allow from 192.168.1.0/24 to any port 445 proto tcp comment 'Samba'
sudo ufw enable
sudo ufw status verbose
```

![UFW](../capturas/ufw.png)

## 4. Ajustes del kernel (sysctl)

Ajustes de red en un archivo de `/etc/sysctl.d/`, por ejemplo: ignorar redirecciones ICMP, activar protección contra SYN flood y registrar paquetes con direcciones imposibles.

```bash
sudo sysctl --system
```

## 5. Actualizaciones automáticas

```bash
sudo apt install -y unattended-upgrades
sudo dpkg-reconfigure -plow unattended-upgrades
```

## 6. Auditoría final

```bash
sudo lynis audit system --quick
```

**Resultado: de 59 a 72.**

![Lynis](../capturas/lynis.png)

## Comprobación

Desde el portátil, entrar con contraseña debe fallar:

```bash
ssh -o PubkeyAuthentication=no pi@192.168.1.121   # Permission denied (publickey)
```
