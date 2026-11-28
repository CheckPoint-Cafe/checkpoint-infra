#!/usr/bin/env bash
# Prueba de carga simple contra el API Gateway (para demostrar escalado y respuesta).
# Uso: API_URL=https://xxx.execute-api.us-east-1.amazonaws.com ADMIN_PASSWORD=... ./load-test.sh [peticiones] [concurrencia]
set -euo pipefail
API_URL="${API_URL:?Falta API_URL}"; N="${1:-200}"; C="${2:-20}"
TOKEN=$(curl -fsS -X POST "$API_URL/api/auth/login" -H 'Content-Type: application/json' \
  -d "{\"username\":\"admin\",\"password\":\"${ADMIN_PASSWORD:?Falta ADMIN_PASSWORD}\"}" | sed -E 's/.*"access_token":"([^"]+)".*/\1/')
echo "Enviando $N peticiones con concurrencia $C a /api/pedidos ..."
start=$(date +%s)
seq "$N" | xargs -P "$C" -I{} curl -s -o /dev/null -w "%{http_code}\n" \
  -H "Authorization: Bearer $TOKEN" "$API_URL/api/pedidos" | sort | uniq -c
echo "Tiempo total: $(( $(date +%s) - start )) s"
