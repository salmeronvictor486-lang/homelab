# 4 · VPN con Tailscale

**Objetivo:** entrar a la red de casa desde fuera sin abrir puertos en el router.

## Por qué Tailscale y no WireGuard con reenvío de puertos

Tailscale usa WireGuard por debajo, pero cada dispositivo se conecta hacia fuera, así que no hace falta abrir nada en el router. Resultado: **0 puertos abiertos** a internet. Además funciona aunque el operador use CG-NAT.

```bash
curl -fsSL https://tailscale.com/install.sh | sh
sudo tailscale up
tailscale status
```

En el móvil: app de Tailscale con la misma cuenta.

## Comprobación

Con datos móviles (sin wifi) y Tailscale activo, el móvil llega a la Raspberry por su IP de Tailscale y abre el panel de Pi-hole.

> La IP de Tailscale (100.x.x.x) y la cuenta no aparecen en este repositorio.
