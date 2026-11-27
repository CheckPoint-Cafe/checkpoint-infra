#!/usr/bin/env bash
# Crea los Docker secrets del stack si no existen. Los valores vienen de variables de entorno
# (en el pipeline: GitHub Secrets). Nunca se guardan en el repositorio.
# Uso: JWT_SECRET=... DB_PASSWORD=... ADMIN_PASSWORD=... ./create-secrets.sh [MANAGER_IP]
source "$(dirname "$0")/_common.sh"
MANAGER="${1:-$(stack_output ManagerPublicIp)}"
: "${JWT_SECRET:?Falta JWT_SECRET (min. 32 caracteres)}" "${DB_PASSWORD:?Falta DB_PASSWORD}" "${ADMIN_PASSWORD:?Falta ADMIN_PASSWORD}"
[ ${#JWT_SECRET} -ge 32 ] || { echo "JWT_SECRET debe tener al menos 32 caracteres" >&2; exit 1; }

crear() {
  if remote "$MANAGER" "docker secret inspect $1 >/dev/null 2>&1"; then
    log "Secret $1 ya existe (los secrets son inmutables; para rotarlo: docker secret rm y volver a desplegar)"
  else
    printf '%s' "$2" | remote "$MANAGER" "docker secret create $1 -" >/dev/null
    log "Secret $1 creado"
  fi
}
crear jwt_secret "$JWT_SECRET"
crear db_password "$DB_PASSWORD"
crear admin_password "$ADMIN_PASSWORD"
