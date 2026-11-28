#!/usr/bin/env bash
# Escala un servicio del stack y muestra en que nodos quedaron las replicas.
# Uso: ./scale.sh ms-pedidos 4 [MANAGER_IP]
source "$(dirname "$0")/_common.sh"
SERVICE="${1:?Uso: scale.sh <servicio> <replicas>}"
REPLICAS="${2:?Uso: scale.sh <servicio> <replicas>}"
MANAGER="${3:-$(stack_output ManagerPublicIp)}"
log "Escalando checkpoint_$SERVICE a $REPLICAS replicas"
remote "$MANAGER" "docker service scale checkpoint_$SERVICE=$REPLICAS && docker service ps checkpoint_$SERVICE --filter desired-state=running --format 'table {{.Name}}\t{{.Node}}\t{{.CurrentState}}'"
