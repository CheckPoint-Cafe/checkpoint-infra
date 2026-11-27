#!/usr/bin/env bash
# Copia la definicion del stack al manager y ejecuta docker stack deploy.
# Uso: ./deploy-stack.sh [MANAGER_IP]   Variables opcionales: TAG (latest por defecto)
source "$(dirname "$0")/_common.sh"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
MANAGER="${1:-$(stack_output ManagerPublicIp)}"
REGISTRY="${REGISTRY:-$(stack_output RegistryUri)}"
SQS_QUEUE_URL="${SQS_QUEUE_URL:-$(stack_output QueueUrl)}"
TAG="${TAG:-latest}"
# Version de los configs = hash de su contenido (los Docker configs son inmutables)
CONF_VERSION=$(cat "$ROOT/swarm/gateway/nginx.conf" "$ROOT/swarm/mysql/init.sql" | sha1sum | cut -c1-8)

log "Copiando stack a $MANAGER"
remote "$MANAGER" "mkdir -p ~/checkpoint"
scp "${SSH_OPTS[@]}" -r "$ROOT/swarm/." "$SSH_USER@$MANAGER:~/checkpoint/"

log "Desplegando stack 'checkpoint' (TAG=$TAG)"
remote "$MANAGER" "set -e; cd ~/checkpoint
  aws ecr get-login-password --region $AWS_REGION | docker login --username AWS --password-stdin $REGISTRY
  REGISTRY=$REGISTRY TAG=$TAG SQS_QUEUE_URL=$SQS_QUEUE_URL AWS_REGION=$AWS_REGION CONF_VERSION=$CONF_VERSION \
    docker stack deploy -c docker-stack.yml --with-registry-auth --prune checkpoint
  docker stack services checkpoint"
