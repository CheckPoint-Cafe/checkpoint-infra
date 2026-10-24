# Checkpoint Café — Evaluación Parcial 2

Cuatro aplicaciones independientes Java 17 / Spring Boot 3.3.13 / Maven / H2 (relacional) / Spring Data JPA.

## Requisitos
- JDK 17 o superior
- Maven 3.9+
- Postman

## Ejecución local
Abrir cuatro terminales, una en cada carpeta `ms-clientes`, `ms-reservas`, `ms-biblioteca` y `ms-pedidos`, y ejecutar en cada una:

```powershell
mvn clean install
mvn spring-boot:run
```

Puertos: Clientes 8081, Reservas 8082, Biblioteca 8083, Pedidos 8084.

## Base de datos
Cada servicio crea su propia base H2 en `./data/` dentro de su carpeta. Las tablas se generan automáticamente con JPA. Consola H2: `http://localhost:8081/h2-console` (cambiar puerto por servicio). JDBC URL `jdbc:h2:file:./data/clientes;DB_CLOSE_ON_EXIT=FALSE` (cambiar nombre por servicio); usuario `sa`, contraseña vacía. La consola es solo para desarrollo local.

## Pruebas Postman
Importar `Checkpoint.postman_collection.json`. En cada grupo, ejecutar **Crear** antes de las pruebas que usan `{{clientesId}}`, `{{reservasId}}`, `{{bibliotecaId}}` o `{{pedidosId}}`. La creación guarda automáticamente el ID en variables de colección. En Reservas, ejecutar **Conflicto de reserva** antes de **Cancelar**. En Biblioteca, ejecutar **Prestar**, luego **Préstamo duplicado**, luego **Devolver**. Ejecutar **Eliminar** al final.

## Compilar JAR
```powershell
mvn clean package
java -jar target/ms-clientes-1.0.0.jar
```
Cambiar el nombre del JAR según el servicio.

## Notas y límites
- Implementación académica mínima, sin autenticación ni HTTPS; **no publicar directamente en Internet**.
- Reservas valida duplicados por espacio/fecha/hora, pero la comprobación en memoria no es atómica ante solicitudes simultáneas.
- Biblioteca representa el estado de disponibilidad de un material; no guarda un historial separado de préstamos ni identifica al prestatario.
- Pedidos usa un producto por registro, sin carta independiente.
- No hay validación remota de `clienteId` entre microservicios.
- Para una entrega de mayor cobertura: agregar entidades relacionales (Pedido/Detalle, Préstamo/Material), restricciones de concurrencia, validaciones de entrada y pruebas de integración.
- Git: crear ramas `main`, `develop` y `feature/...`, y realizar commits descriptivos al subir cada repositorio.

## Ejecutar los cuatro microservicios con Docker (recomendado)
Instalar Docker Desktop y dejar activo el motor de Docker. Desde la carpeta raiz `checkpoint-cafe` (donde esta `compose.yaml`):

```powershell
docker compose up --build -d
docker compose ps
docker compose logs -f ms-clientes
```

Cada microservicio tiene su **propio Dockerfile** y se construye como imagen Java 17 independiente mediante Maven en una etapa de compilacion. Docker Compose arranca los cuatro simultaneamente.

| Servicio | Puerto en tu computador | Ejemplo de endpoint |
| --- | --- | --- |
| Clientes | 8081 | http://localhost:8081/api/clientes |
| Reservas | 8082 | http://localhost:8082/api/reservas |
| Biblioteca | 8083 | http://localhost:8083/api/materiales |
| Pedidos | 8084 | http://localhost:8084/api/pedidos |

**Postman:** Importar `Checkpoint.postman_collection.json` y ejecutar las peticiones exactamente igual que en modo local. Los puertos del host solo escuchan en `127.0.0.1` (desarrollo local).

**Persistencia:** Cada servicio tiene un volumen Docker independiente (`clientes_data`, `reservas_data`, `biblioteca_data`, `pedidos_data`) para conservar los archivos de H2 al recrear contenedores. No es necesario instalar H2 ni Maven localmente para arrancarlos con Compose. JPA genera las tablas automaticamente.

**Comandos utiles:**
```powershell
# Reconstruir solo uno, sin reiniciar los demas
docker compose up -d --build ms-reservas
# Ver errores de los cuatro
docker compose logs --tail=100
# Detener y quitar contenedores (conserva los datos)
docker compose down
# Volver a iniciarlos
docker compose up -d
# IMPORTANTE: borrar TODOS los datos y contenedores (destructivo)
docker compose down -v
```

**Base H2 dentro de contenedores:** La ruta JDBC es `jdbc:h2:file:/app/data/<nombre>;DB_CLOSE_ON_EXIT=FALSE`. Si accedes a `/h2-console`, la URL que aparece en el README para el modo local ya no sirve: utiliza `/app/data/<nombre>` como ruta dentro del contenedor. Por seguridad, la consola se deja accesible solo desde el propio computador.

**Alcance:** Dockeriza la version academica de la API, no agrega seguridad ni corrige las limitaciones funcionales documentadas arriba. Para desplegar en AWS se debe configurar HTTPS, autenticacion, gestion de secretos y persistencia apropiada; los puertos locales vinculados a 127.0.0.1 no exponen las API a Internet.
