# 7 · Copias cifradas con restic

**Objetivo:** copias cifradas automáticas y, sobre todo, comprobar que se pueden restaurar.

```bash
sudo apt install -y restic
sudo sh -c 'echo "una-contraseña-larga" > /root/.restic-pass'   # la real no está aquí
sudo chmod 600 /root/.restic-pass

sudo restic -r /var/backups/restic --password-file /root/.restic-pass init
sudo restic -r /var/backups/restic --password-file /root/.restic-pass backup /srv/nas
sudo restic -r /var/backups/restic --password-file /root/.restic-pass snapshots
```

## Prueba de restauración

```bash
sudo restic -r /var/backups/restic --password-file /root/.restic-pass restore latest --target /tmp/prueba
sudo diff -r /srv/nas /tmp/prueba/srv/nas && echo "Restauración correcta"
```

## Automático

Copia diaria a las 3:00 y limpieza semanal (7 diarias, 4 semanales, 6 mensuales), en el `crontab` de root:

```
0 3 * * * restic -r /var/backups/restic --password-file /root/.restic-pass backup /srv/nas --quiet
30 3 * * 0 restic -r /var/backups/restic --password-file /root/.restic-pass forget --keep-daily 7 --keep-weekly 4 --keep-monthly 6 --prune --quiet
```

## Pendiente: regla 3-2-1

Ahora las copias están en la misma microSD que el sistema, así que no protegen si falla la tarjeta. El siguiente paso es llevarlas a un **disco USB** aparte y tener otra copia **fuera de casa**.
