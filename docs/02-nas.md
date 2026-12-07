# 2 · NAS con Samba

**Objetivo:** una carpeta compartida en la red, con usuario y contraseña.

```bash
sudo apt install -y samba
sudo mkdir -p /srv/nas
sudo chown pi:pi /srv/nas
```

Al final de `/etc/samba/smb.conf`:

```ini
[nas]
   path = /srv/nas
   valid users = pi
   read only = no
   guest ok = no
```

```bash
sudo smbpasswd -a pi
sudo systemctl restart smbd
testparm -s
```

## Comprobación

- Windows: `\\192.168.1.121\nas` en el Explorador.
- macOS: Finder → Ir → Conectarse al servidor → `smb://192.168.1.121/nas`.

Se pueden crear y borrar archivos, y sin usuario no se entra (`guest ok = no`).
