#!/usr/bin/env bash
# Simulacro de ataque (purple team) contra MI PROPIA Raspberry.
# Se ejecuta desde la VM atacante (Kali Linux en VirtualBox, red en MODO PUENTE),
# nunca desde el equipo de administración (ADMIN_IP), porque ese no se bloquea.
#
#   ./simulacro.sh 192.168.1.121 1   -> reconocimiento (escaneo de puertos)
#   ./simulacro.sh 192.168.1.121 2   -> login en un servicio señuelo
#   ./simulacro.sh 192.168.1.121 3   -> fuerza bruta contra el SSH real
#
# Cada fase acaba con la IP bloqueada. Para seguir con la siguiente, desbloquéala
# desde el equipo de administración:  ssh pi@192.168.1.121 sudo cscli decisions delete --all
#
# Solo contra equipos propios: atacar sistemas ajenos es delito (art. 197 bis CP).
set -u

T="${1:?Uso: $0 <IP de la Raspberry> <fase 1|2|3>}"
FASE="${2:?Indica la fase: 1, 2 o 3}"
ESPERA=20   # CrowdSec lee el registro y el bouncer aplica el bloqueo en unos segundos

for c in nc ssh curl; do command -v "$c" >/dev/null || { echo "Falta $c"; exit 1; }; done

titulo() { printf '\n\033[1;35m[%s] %s\033[0m\n' "$(date +%T)" "$*"; }

comprobar_bloqueo() {
  titulo "Esperando ${ESPERA}s a que la defensa reaccione..."
  sleep "$ESPERA"
  if nc -z -w 3 "$T" 22 2>/dev/null; then
    echo "❌ Sigo llegando a la Raspberry: la detección no ha saltado. Revisa 'sudo cscli alerts list'."
  else
    echo "✅ BLOQUEADO: la Raspberry ya no responde a esta IP. Mira Telegram y Grafana."
  fi
}

nc -z -w 3 "$T" 22 2>/dev/null || { echo "No llego a $T:22. ¿Ya estás bloqueado? Desbloquea antes de empezar."; exit 1; }

case "$FASE" in
  1)
    command -v nmap >/dev/null || { echo "Falta nmap"; exit 1; }
    titulo "Fase 1 · Reconocimiento (MITRE T1046): escaneo de los 1000 puertos más comunes"
    nmap -Pn -T4 --top-ports 1000 "$T" -oN "recon-$(date +%H%M%S).txt"
    comprobar_bloqueo
    ;;
  2)
    titulo "Fase 2 · Acceso con credenciales (MITRE T1110): login en el FTP de la Raspberry"
    echo "El atacante no sabe que es un señuelo. Prueba admin / Admin2024!"
    curl -s --max-time 8 -u 'admin:Admin2024!' "ftp://$T/" ; echo "(respuesta del FTP: código $?)"
    comprobar_bloqueo
    ;;
  3)
    titulo "Fase 3 · Fuerza bruta SSH (MITRE T1110.001): 8 usuarios inventados contra el SSH real"
    for i in $(seq 1 8); do
      ssh -o BatchMode=yes -o ConnectTimeout=4 -o StrictHostKeyChecking=no \
          -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR "admin$i@$T" true 2>&1 | head -1
    done
    comprobar_bloqueo
    ;;
  *) echo "Fase no válida: usa 1, 2 o 3"; exit 1 ;;
esac
