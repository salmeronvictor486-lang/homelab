# 5 · CrowdSec

**Objetivo:** detectar intentos de ataque en los registros y bloquear esas IP en el cortafuegos.

```bash
curl -s https://install.crowdsec.net | sudo sh
sudo apt install -y crowdsec
sudo apt install -y crowdsec-firewall-bouncer-iptables
sudo cscli collections install crowdsecurity/linux crowdsecurity/sshd
sudo systemctl reload crowdsec
```

```bash
sudo cscli metrics            # qué registros lee
sudo cscli scenarios list     # qué ataques vigila
```

## Prueba controlada

Bloqueo manual de una IP de documentación (203.0.113.0/24, reservada para ejemplos) durante 10 minutos:

```bash
sudo cscli decisions add --ip 203.0.113.66 --duration 10m --reason "prueba homelab"
sudo cscli decisions list
```

![CrowdSec](../capturas/crowdsec.png)

Para quitar un bloqueo:

```bash
sudo cscli decisions delete --ip 203.0.113.66
```
