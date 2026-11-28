#!/usr/bin/env bash
# Inicializa (o repara) el cluster Docker Swarm: 1 manager + N workers. Es idempotente.
# Uso: ./swarm-init.sh [MANAGER_IP] [WORKER_IP ...]   (sin argumentos obtiene las IPs desde AWS)
source "$(dirname "$0")/_common.sh"

MANAGER="${1:-$(stack_output ManagerPublicIp)}"
shift || true
WORKERS=("$@")
if [ ${#WORKERS[@]} -eq 0 ]; then read -r -a WORKERS <<< "$(node_ips worker)"; fi

wait_docker() {
  for _ in $(seq 1 30); do
    remote "$1" "docker info >/dev/null 2>&1" && return 0
    echo "   esperando Docker en $1..."; sleep 10
  done
  echo "Docker no responde en $1" >&2; return 1
}

log "Manager: $MANAGER | Workers: ${WORKERS[*]}"
wait_docker "$MANAGER"

if [ "$(remote "$MANAGER" "docker info --format '{{.Swarm.LocalNodeState}}'")" != "active" ]; then
  log "Inicializando swarm en el manager"
  remote "$MANAGER" 'docker swarm init --advertise-addr $(hostname -I | awk "{print \$1}")'
else
  log "El manager ya pertenece a un swarm"
fi

MANAGER_PRIV=$(remote "$MANAGER" "docker info --format '{{.Swarm.NodeAddr}}'")
TOKEN=$(remote "$MANAGER" "docker swarm join-token -q worker")

for w in "${WORKERS[@]}"; do
  wait_docker "$w"
  state=$(remote "$w" "docker info --format '{{.Swarm.LocalNodeState}}'")
  if [ "$state" != "active" ]; then
    log "Uniendo worker $w"
    remote "$w" "docker swarm join --token $TOKEN $MANAGER_PRIV:2377"
  else
    log "Worker $w ya esta unido"
  fi
done

# Limpia nodos caidos que quedaron de ejecuciones anteriores y etiqueta el manager para MySQL
remote "$MANAGER" 'for n in $(docker node ls --filter role=worker --format "{{.ID}} {{.Status}}" | awk "\$2==\"Down\"{print \$1}"); do docker node rm "$n" || true; done'
remote "$MANAGER" 'docker node update --label-add db=true $(docker info --format "{{.Swarm.NodeID}}") >/dev/null'

log "Nodos del cluster:"
remote "$MANAGER" "docker node ls"
