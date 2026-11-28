#!/usr/bin/env bash
# Crea los Docker secrets del stack si no existen. Los valores vienen de variables de entorno
# (en el pipeline: GitHub Secrets). Nunca se guardan en el repositorio.
# Uso: JWT_SECRET=... DB_PASSWORD=... ADMIN_PASSWORD=... ./create-secrets.sh [MANAGER_IP]
# Rotar la clave del admin (secret en uso por ms-auth): ROTAR_ADMIN_PASSWORD=1 ... ./create-secrets.sh
source "$(dirname "$0")/_common.sh"
MANAGER="${1:-$(stack_output ManagerPublicIp)}"
: "${JWT_SECRET:?Falta JWT_SECRET (min. 32 caracteres)}" "${DB_PASSWORD:?Falta DB_PASSWORD}" "${ADMIN_PASSWORD:?Falta ADMIN_PASSWORD}"
[ ${#JWT_SECRET} -ge 32 ] || { echo "JWT_SECRET debe tener al menos 32 caracteres" >&2; exit 1; }
# El login valida @Size(min = 6): con una clave mas corta el admin nunca podria iniciar sesion (HTTP 400)
[ ${#ADMIN_PASSWORD} -ge 6 ] || { echo "ADMIN_PASSWORD debe tener al menos 6 caracteres" >&2; exit 1; }

AUTH_SERVICE=checkpoint_ms-auth
ADMIN_TARGET=auth.admin.password   # nombre del archivo en /run/secrets (ver swarm/docker-stack.yml)

crear() {
  if remote "$MANAGER" "docker secret inspect $1 >/dev/null 2>&1"; then
    log "Secret $1 ya existe (los secrets son inmutables; para rotar admin_password usa ROTAR_ADMIN_PASSWORD=1)"
  else
    # El valor viaja por stdin: no queda en la linea de comandos ni en el historial del manager
    printf '%s' "$2" | remote "$MANAGER" "docker secret create $1 -" >/dev/null
    log "Secret $1 creado"
  fi
}

# Un secret en uso no se puede borrar: se pasa ms-auth a un secret temporal, se recrea
# admin_password con el valor nuevo y se vuelve a asignar. ms-auth se reinicia (rolling, start-first)
# y AdminInitializer alinea la clave del usuario admin con el secret.
rotar_admin_password() {
  local tmp=admin_password_rotacion
  remote "$MANAGER" "docker secret rm $tmp >/dev/null 2>&1 || true"
  printf '%s' "$ADMIN_PASSWORD" | remote "$MANAGER" "docker secret create $tmp -" >/dev/null
  if remote "$MANAGER" "docker service inspect $AUTH_SERVICE >/dev/null 2>&1"; then
    remote "$MANAGER" "docker service update --quiet --detach=false --secret-rm admin_password \
      --secret-add source=$tmp,target=$ADMIN_TARGET $AUTH_SERVICE"
  fi
  remote "$MANAGER" "docker secret rm admin_password >/dev/null 2>&1 || true"
  printf '%s' "$ADMIN_PASSWORD" | remote "$MANAGER" "docker secret create admin_password -" >/dev/null
  if remote "$MANAGER" "docker service inspect $AUTH_SERVICE >/dev/null 2>&1"; then
    remote "$MANAGER" "docker service update --quiet --detach=false --secret-rm $tmp \
      --secret-add source=admin_password,target=$ADMIN_TARGET $AUTH_SERVICE"
  fi
  remote "$MANAGER" "docker secret rm $tmp >/dev/null"
  log "Secret admin_password rotado"
}

crear jwt_secret "$JWT_SECRET"
crear db_password "$DB_PASSWORD"
if [ "${ROTAR_ADMIN_PASSWORD:-0}" = 1 ]; then
  rotar_admin_password
else
  crear admin_password "$ADMIN_PASSWORD"
fi
