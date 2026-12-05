#!/usr/bin/env bash
# Prueba de carga simple contra el API Gateway (para demostrar escalado y respuesta).
# Mide codigos HTTP, peticiones por segundo y latencia (promedio, p50, p95, max).
#
# Uso:  API_URL=https://xxx.execute-api.us-east-1.amazonaws.com ADMIN_PASSWORD=... \
#         ./load-test.sh [peticiones] [concurrencia] [ruta]
# Ej.:  ./load-test.sh 300 30 /api/pedidos
#
# Escenarios sugeridos (ver README, seccion "Escalado bajo carga"):
#   carga baja:  ./load-test.sh 100 5     con 2 replicas
#   carga alta:  ./load-test.sh 600 50    con 2 replicas  -> luego scale a 4 y repetir
# Nota: el API Gateway limita a 25 rps / rafaga 50; sobre eso responde 429 (proteccion del backend).
set -euo pipefail
API_URL="${API_URL:?Falta API_URL}"; N="${1:-200}"; C="${2:-20}"; RUTA="${3:-/api/pedidos}"
TOKEN=$(curl -fsS -X POST "$API_URL/api/auth/login" -H 'Content-Type: application/json' \
  -d "{\"username\":\"admin\",\"password\":\"${ADMIN_PASSWORD:?Falta ADMIN_PASSWORD}\"}" | sed -E 's/.*"access_token":"([^"]+)".*/\1/')

RES=$(mktemp); trap 'rm -f "$RES"' EXIT
echo "Enviando $N peticiones GET $RUTA con concurrencia $C ..."
start=$(date +%s.%N)
seq "$N" | xargs -P "$C" -I{} curl -s -o /dev/null -w "%{http_code} %{time_total}\n" \
  -H "Authorization: Bearer $TOKEN" "$API_URL$RUTA" > "$RES"
end=$(date +%s.%N)

echo "Codigos HTTP:"; awk '{print $1}' "$RES" | sort | uniq -c | sed 's/^/  /'
awk -v ini="$start" -v fin="$end" '
  { t[NR] = $2; s += $2 }
  END {
    n = asort(t); dur = fin - ini
    printf "Duracion: %.1f s | Throughput: %.1f req/s\n", dur, n / dur
    printf "Latencia (ms): promedio %.0f | p50 %.0f | p95 %.0f | max %.0f\n",
           1000 * s / n, 1000 * t[int(n * 0.50) + 1], 1000 * t[int(n * 0.95)], 1000 * t[n]
  }' "$RES"
