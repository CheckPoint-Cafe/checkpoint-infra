# Checkpoint Café: infraestructura y despliegue (EP3)

Sistema de microservicios Java 17 / Spring Boot 3.3 desplegado en **AWS (Learner Lab)** sobre un clúster **Docker Swarm**, protegido con **JWT**, expuesto mediante **API Gateway** y con procesamiento asíncrono **SQS → Lambda**.

| Repositorio | Contenido |
| --- | --- |
| `checkpoint-infra` (este) | CloudFormation, stack de Swarm, scripts del clúster, pipeline de infraestructura, Postman |
| `ms-auth` | Login/registro, emite JWT (HS256) |
| `ms-clientes`, `ms-reservas`, `ms-biblioteca` | CRUD protegidos con JWT |
| `ms-pedidos` | CRUD + **productor SQS** (evento `PEDIDO_CREADO`) |
| `fn-pedidos` | **Función Lambda** (Java 17), consumidor de la cola |

Todos los repositorios deben clonarse en la misma carpeta (`checkpoint-cafe/`), porque `compose.yaml` usa rutas relativas `../ms-*`.

---

## 1. Arquitectura

```
Cliente / Postman
      │  HTTPS
      ▼
API Gateway (HTTP API, throttling 25 req/s, logs)      ← único punto de entrada público
      │  ANY /api/{proxy+}
      ▼
EC2 manager (IP elástica) :80 ── routing mesh de Swarm
      ▼
gateway (nginx, 2 réplicas) ── red overlay "backend" ──────────────────────────┐
   ├─ /api/auth/*      → ms-auth       (2 réplicas)                              │
   ├─ /api/clientes    → ms-clientes   (2 réplicas)                              │
   ├─ /api/reservas    → ms-reservas   (2 réplicas)        mysql (1 réplica,     │
   ├─ /api/materiales  → ms-biblioteca (2 réplicas)        fijado al manager,    │
   └─ /api/pedidos     → ms-pedidos    (2 réplicas) ─┐     una BD por servicio)  │
                                                     │ SendMessage               │
                                                     ▼                           │
                                       SQS checkpoint-pedidos (+ DLQ tras 3 fallos)
                                                     │ Event Source Mapping
                                                     ▼
                                Lambda checkpoint-procesar-pedido (Java 17)
                                   valida el pedido y hace PATCH /api/pedidos/{id}/estado
                                   con un JWT de rol SERVICE, vía API Gateway ───────┘
```

**Flujo del pedido:** `POST /api/pedidos` → queda `EN_COLA` y se publica en SQS → la Lambda lo valida (producto informado y cantidad de 1 a 20) → `EN_PREPARACION` o `RECHAZADO`.

### Seguridad
- **JWT:** `ms-auth` firma tokens HS256 (`iss=checkpoint-auth`, claim `roles`). Cada microservicio los valida con Spring Security (OAuth2 Resource Server). Sin token: **401**.
- **Roles:** `USER` (registro), `ADMIN` (usuario inicial; único que puede hacer `DELETE`), `SERVICE` (Lambda; único junto a ADMIN que puede cambiar el estado de un pedido).
- **Secretos:** `jwt_secret`, `db_password` y `admin_password` son **Docker secrets** (`/run/secrets`, que Spring lee con `configtree`). En GitHub se guardan como *Secrets* y nunca en el código.
- **Superficie expuesta:** solo el puerto 80 (gateway) y el 22. Actuator, MySQL y los puertos de los servicios no se publican. Los puertos de Swarm (2377, 7946, 4789) solo se abren entre nodos del mismo security group.
- **Imágenes:** usuario no-root, JRE Alpine, `HEALTHCHECK`, escaneo en ECR (*scan on push*) y Trivy en el pipeline.

---

## 2. Ejecución local (Docker Compose)

```bash
cd checkpoint-infra
docker compose up --build -d
docker compose ps
```

| Servicio | URL local |
| --- | --- |
| Gateway (todas las rutas) | http://localhost:8080/api/... |
| Auth | http://localhost:8085/api/auth/login |
| Clientes / Reservas / Biblioteca / Pedidos | 8081 / 8082 / 8083 / 8084 |

1. Importar `Checkpoint.postman_collection.json`.
2. Ejecutar **MS Auth → Login admin** (`admin` / `admin123` en local). El token queda en la variable `{{token}}` y la colección lo envía como `Bearer` automáticamente.
3. Ejecutar el resto de carpetas igual que en la EP2.

> **Si vienen de la EP2:** los volúmenes `checkpoint-infra_*_data` creados entonces tienen archivos de `root`, y las imágenes de la EP3 corren como el usuario no-root `spring` (uid 100). Los GET funcionan, pero los POST/PUT/DELETE fallan con *"The database is read only"* (500). Se corrige sin perder datos:
> ```bash
> for v in clientes reservas biblioteca pedidos; do docker run --rm -v checkpoint-infra_${v}_data:/d alpine:3.20 chown -R 100:101 /d; done
> docker compose restart
> ```

En local los pedidos quedan `RECIBIDO`, porque no hay cola configurada. Para probar SQS desde local: `SQS_QUEUE_URL=<url> docker compose up -d ms-pedidos` (requiere credenciales AWS en el contenedor).

---

## 3. Despliegue en AWS Academy Learner Lab

### 3.1 Preparar GitHub (una vez)
En **la organización CheckPoint-Cafe → Settings → Secrets and variables → Actions**, crear secrets a nivel de organización (así sirven para todos los repos):

| Secret | Valor | ¿Cambia? |
| --- | --- | --- |
| `AWS_ACCESS_KEY_ID` | Learner Lab → *AWS Details* → *AWS CLI* | **Cada sesión del lab** |
| `AWS_SECRET_ACCESS_KEY` | ídem | **Cada sesión** |
| `AWS_SESSION_TOKEN` | ídem | **Cada sesión** |
| `EC2_SSH_KEY` | contenido de `labsuser.pem` (*AWS Details → Download PEM*) | No |
| `JWT_SECRET` | texto aleatorio de 32 caracteres o más (`openssl rand -base64 48`) | No |
| `DB_PASSWORD` | contraseña de MySQL | No |
| `ADMIN_PASSWORD` | contraseña del usuario `admin` | No |

> Las credenciales del Learner Lab duran unas 4 horas. Al iniciar cada sesión hay que actualizar los 3 secrets `AWS_*` antes de ejecutar los pipelines.

### 3.2 Orden del primer despliegue
1. **checkpoint-infra → Actions → "Infraestructura AWS + Docker Swarm" → Run workflow.** Crea el stack `checkpoint-base` (≈5 min), inicializa el Swarm y crea los secrets. Como aún no hay imágenes, se salta el despliegue y muestra una advertencia.
2. Hacer push a `main` (o *Run workflow*) en **ms-auth, ms-clientes, ms-reservas, ms-biblioteca y ms-pedidos**. Cada uno sube su imagen a ECR.
3. Volver a ejecutar el pipeline de **checkpoint-infra**: ahora ejecuta `docker stack deploy` y la prueba de humo.
4. Ejecutar el pipeline de **fn-pedidos**. Crea la Lambda y la conecta a la cola.
5. Copiar la URL del API (salida `ApiUrl` del stack) en la variable `apiUrl` de Postman y ejecutar la carpeta **AWS - API Gateway**.

Desde ese momento, cada push a `main` de un microservicio hace **build → test → imagen → rolling update** sin intervención manual.

**Al retomar el lab en otra sesión (*Start Lab*):**
1. Actualizar los 3 secrets `AWS_*` con las credenciales nuevas.
2. Esperar 3–5 min. Las instancias se encienden y el Swarm vuelve a levantar los servicios sin intervención (la IP elástica, el volumen de MySQL y los secrets se conservan).
3. Ejecutar el pipeline de **fn-pedidos** (*Run workflow*). Al cerrar la sesión, el Learner Lab **deshabilita el disparador SQS → Lambda** (estado `Disabled`, `USER_INITIATED`). En ese caso los pedidos quedan en `EN_COLA` y los mensajes se acumulan en la cola. El paso *Reactivar el disparador SQS* del pipeline lo vuelve a habilitar.

### 3.3 Qué hace cada pipeline

| Pipeline | Etapas |
| --- | --- |
| `checkpoint-infra/.github/workflows/infra.yml` | validar plantillas y scripts → **provisionar con CloudFormation** (EC2 ×3, IP elástica, ECR ×5, SQS + DLQ, API Gateway, S3, logs) → encender instancias detenidas → **iniciar Swarm** → crear secrets → `docker stack deploy` → prueba de humo |
| `ms-*/.github/workflows/ci-cd.yml` | `mvn verify` (pruebas JWT 401/403/200) → build multi-stage y push a ECR (tags `sha` + `latest`) → Trivy → `docker service update` (rolling, *start-first*, rollback automático) → prueba de humo con login + GET |
| `fn-pedidos/.github/workflows/ci-cd.yml` | `mvn verify` → `cloudformation package` (jar a S3) → `cloudformation deploy` (Lambda + Event Source Mapping) → invocación de prueba |

Los pull requests a `main` ejecutan solo build y test.

---

## 4. Docker Swarm

### 4.1 Archivos
- `swarm/docker-stack.yml`: definición del stack (servicios, réplicas, políticas de actualización y rollback, healthchecks, límites de recursos, red overlay, secrets y configs).
- `swarm/gateway/nginx.conf`: reverse proxy interno.
- `swarm/mysql/init.sql`: crea una base por microservicio.
- `scripts/swarm-init.sh`: inicializa el manager y une los workers. Es idempotente.
- `scripts/create-secrets.sh`, `scripts/deploy-stack.sh`, `scripts/scale.sh`, `scripts/e2e-test.sh`, `scripts/load-test.sh`.

### 4.2 Inicializar el clúster manualmente (sin pipeline)
Requiere AWS CLI configurado con las credenciales del lab y `labsuser.pem` en `~/.ssh/`.

```bash
chmod 400 ~/.ssh/labsuser.pem
./scripts/swarm-init.sh                    # obtiene las IPs desde AWS
JWT_SECRET=... DB_PASSWORD=... ADMIN_PASSWORD=... ./scripts/create-secrets.sh
./scripts/deploy-stack.sh
```

Equivalente con comandos de Docker:
```bash
# En el manager
docker swarm init --advertise-addr <IP_PRIVADA_MANAGER>
docker node update --label-add db=true <ID_MANAGER>       # MySQL queda fijado aquí
```

### 4.3 Añadir nodos
**Worker:**
```bash
# 1) En el manager: obtener el comando de unión
docker swarm join-token worker
# 2) En el nuevo nodo (mismo security group "checkpoint-swarm", Docker instalado)
docker swarm join --token <TOKEN_WORKER> <IP_PRIVADA_MANAGER>:2377
```

**Manager adicional** (para tolerar la caída de un manager se necesitan 3, porque Raft requiere mayoría):
```bash
docker swarm join-token manager                       # en el manager actual
docker swarm join --token <TOKEN_MANAGER> <IP_PRIVADA_MANAGER>:2377   # en el nuevo nodo
# o promover un worker existente:
docker node promote <NODO>
```

**Verificar y administrar:**
```bash
docker node ls                                  # estado y rol de cada nodo
docker node update --availability drain <NODO>  # vaciar un nodo para mantenimiento
docker node update --availability active <NODO>
docker node rm <NODO>                           # quitar un nodo caído
```

Para crear un worker nuevo en AWS basta con lanzar una instancia desde el *launch template* del stack (ya trae Docker, el security group y el rol), etiquetarla con `checkpoint-role=worker` y ejecutar `./scripts/swarm-init.sh`, que la detecta y la une al clúster.

### 4.4 Operación del stack
```bash
docker stack services checkpoint                     # réplicas por servicio
docker service ps checkpoint_ms-pedidos              # en qué nodo corre cada réplica
docker service logs -f checkpoint_ms-pedidos

# Escalado (o ./scripts/scale.sh ms-pedidos 4)
docker service scale checkpoint_ms-pedidos=4
docker service scale checkpoint_ms-pedidos=2

# Rollback manual a la versión anterior
docker service rollback checkpoint_ms-clientes
```

### 4.5 Decisiones técnicas
| Decisión | Motivo |
| --- | --- |
| 1 manager + 2 workers en EC2 t3.medium | Distribuye las réplicas en 3 máquinas dentro del límite del Learner Lab. Para tolerar la caída del manager se agregarían 2 managers más (sección 4.3). |
| 2 réplicas por microservicio, `spread: node.id` | Si cae un nodo, el servicio sigue respondiendo desde otro. |
| `update_config: order start-first, parallelism 1, failure_action rollback` | Despliegues sin downtime y vuelta atrás automática si la nueva versión no arranca. |
| Healthcheck `readiness` de Actuator | Swarm solo envía tráfico a réplicas listas y reemplaza las que fallan. |
| Routing mesh + nginx con DNS de Docker | Cualquier nodo recibe tráfico y nginx balancea entre réplicas, así que al escalar no se toca nada más. |
| MySQL con 1 réplica fijada al manager (`node.labels.db==true`) | Es un servicio con estado: un volumen local no puede compartirse entre réplicas. Los microservicios son *stateless* y escalan libremente. |
| Pool Hikari de 5 conexiones, MySQL con `max_connections=300` y `wait_timeout=600` | Todos los servicios comparten un MySQL. Con el pool por defecto (10) y el `wait_timeout` de 8 h, las conexiones de las réplicas reemplazadas en cada rolling update agotaban las 151 conexiones y las réplicas nuevas no arrancaban (*Too many connections*). Ahora 5 servicios × 4 réplicas × 5 = 100, con margen para escalar. |
| Docker secrets + configs versionados por hash | Credenciales cifradas en el Raft de Swarm. Los cambios en nginx o en el init generan un config nuevo sin borrar el anterior a mano. |
| Límites de CPU y memoria por servicio | Evitan que un servicio deje sin recursos al nodo. `MaxRAMPercentage` ajusta la JVM al límite. |
| IP elástica para el manager | El Learner Lab apaga las instancias. La IP del destino del API Gateway no cambia; los workers se buscan por etiqueta en cada ejecución. |

---

## 5. Cola SQS y función serverless
- **Cola** `checkpoint-pedidos`: visibility timeout de 180 s, long polling y DLQ `checkpoint-pedidos-dlq` después de 3 intentos fallidos.
- **Productor:** `ms-pedidos` (`PedidoEventPublisher`) con AWS SDK v2. Las credenciales salen del rol de la instancia (IMDSv2, hop limit 2).
- **Consumidor:** Lambda `checkpoint-procesar-pedido` (repo `fn-pedidos`). Procesa lotes de 5 mensajes, reporta fallos parciales (`ReportBatchItemFailures`) y tiene concurrencia máxima de 5.

Ver en consola: *SQS → checkpoint-pedidos → Send and receive messages* y *CloudWatch → Log groups → /aws/lambda/checkpoint-procesar-pedido*.

Prueba de extremo a extremo:
```bash
API_URL=$(aws cloudformation describe-stacks --stack-name checkpoint-base --query "Stacks[0].Outputs[?OutputKey=='ApiUrl'].OutputValue" --output text)
API_URL=$API_URL ADMIN_PASSWORD=... ./scripts/e2e-test.sh
API_URL=$API_URL ADMIN_PASSWORD=... ./scripts/load-test.sh 300 30   # mientras se escala en otra consola
```

---

## 6. Guion sugerido para el video (3–8 min)
| # | IE | Qué mostrar |
| --- | --- | --- |
| 1 | IE2 | `docker compose up --build -d`, `docker compose ps`; en Postman: login, 401 sin token y 200 con token en los 5 servicios |
| 2 | IE3 | Recorrer `swarm/docker-stack.yml` (servicios, réplicas, `deploy`, red overlay, secrets); `docker stack services checkpoint` |
| 3 | IE6 | Commit + push en un microservicio → pipeline en Actions (build, test, ECR, deploy) → endpoint respondiendo por el API Gateway |
| 4 | IE8 | `docker service scale checkpoint_ms-pedidos=4`, `docker service ps`, y bajar a 2 mientras `load-test.sh` sigue con 200 |
| 5 | IE9 | Tabla 4.5: escalabilidad, disponibilidad y mantenibilidad con ejemplos |
| 6 | IE11 | Consola SQS: cola, DLQ, redrive y por qué el pedido es asíncrono |
| 7 | IE12 | API Gateway: ruta `/api/{proxy+}`, throttling, logs; `/actuator` no expuesto; 401 sin JWT |
| 8 | IE13 | Lambda: código, disparador SQS, variables de entorno y logs en CloudWatch |
| 9 | IE14 | Crear pedido (`EN_COLA`), mensaje en la cola, log de la Lambda y pedido `EN_PREPARACION` |
| 10 | IE15 | `e2e-test.sh` + `load-test.sh` con réplicas escaladas |

---

## 7. Limpieza
```bash
aws cloudformation delete-stack --stack-name checkpoint-fn-pedidos
aws s3 rm s3://<ArtifactsBucket> --recursive
aws cloudformation delete-stack --stack-name checkpoint-base
```
