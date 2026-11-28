#!/usr/bin/env bash
# Prueba de extremo a extremo: login -> crear pedido (API Gateway -> nginx -> ms-pedidos -> SQS)
# -> Lambda consume la cola -> actualiza el estado via API Gateway -> verificamos el nuevo estado.
# Uso: API_URL=... ADMIN_PASSWORD=... ./e2e-test.sh
set -euo pipefail
API_URL="${API_URL:?Falta API_URL}"
json() { python3 -c "import sys,json; print(json.load(sys.stdin)$1)"; }

echo "1) Login en ms-auth"
TOKEN=$(curl -fsS -X POST "$API_URL/api/auth/login" -H 'Content-Type: application/json' \
  -d "{\"username\":\"admin\",\"password\":\"${ADMIN_PASSWORD:?Falta ADMIN_PASSWORD}\"}" | json "['access_token']")
AUTH=(-H "Authorization: Bearer $TOKEN" -H 'Content-Type: application/json')

echo "2) Sin token el API responde 401:"
curl -s -o /dev/null -w "   HTTP %{http_code}\n" "$API_URL/api/pedidos"

echo "3) Crear cliente y pedido"
CLIENTE=$(curl -fsS "${AUTH[@]}" -X POST "$API_URL/api/clientes" -d '{"nombre":"Prueba E2E","correo":"e2e@checkpoint.cl","telefono":"900000000"}' | json "['id']")
PEDIDO=$(curl -fsS "${AUTH[@]}" -X POST "$API_URL/api/pedidos" -d "{\"clienteId\":$CLIENTE,\"producto\":\"Cafe latte\",\"cantidad\":2}")
ID=$(echo "$PEDIDO" | json "['id']")
echo "   Pedido $ID creado con estado $(echo "$PEDIDO" | json "['estado']")"

echo "4) Esperando que la Lambda procese el mensaje de SQS..."
for i in $(seq 1 20); do
  ESTADO=$(curl -fsS "${AUTH[@]}" "$API_URL/api/pedidos/$ID" | json "['estado']")
  echo "   intento $i: $ESTADO"
  [ "$ESTADO" = "EN_PREPARACION" ] && { echo "OK: flujo completo verificado"; exit 0; }
  sleep 3
done
echo "El pedido no cambio de estado: revisar logs de la Lambda (CloudWatch) y la DLQ" >&2; exit 1
