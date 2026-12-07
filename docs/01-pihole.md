# 1 · Pi-hole

**Objetivo:** un DNS para la red que bloquea anuncios y rastreadores sin instalar nada en los dispositivos.

```bash
curl -sSL https://install.pi-hole.net | bash   # interfaz eth0, DNS de subida Quad9
sudo pihole setpassword                         # contraseña del panel
```

Panel: `http://192.168.1.121/admin`

## Comprobación

```bash
pihole status
dig +short doubleclick.net @127.0.0.1   # debe responder 0.0.0.0
```

Desde otro equipo:

```bash
nslookup doubleclick.net 192.168.1.121
```

## Resultado

- **80.609** dominios en las listas de bloqueo.
- DNS de subida: Quad9.

![Panel de Pi-hole](../capturas/pihole.png)

## Pendiente

Para que **todos** los equipos lo usen, hay que poner `192.168.1.121` como DNS en el DHCP del router (sin un DNS secundario externo). Ahora mismo mi Mac usa el DNS del router y sus consultas no pasan por Pi-hole.
