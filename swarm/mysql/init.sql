-- Se ejecuta solo la primera vez que arranca MySQL (volumen vacio).
-- Una base por microservicio (database-per-service) en un mismo servidor.
CREATE DATABASE IF NOT EXISTS auth_db;
CREATE DATABASE IF NOT EXISTS clientes_db;
CREATE DATABASE IF NOT EXISTS reservas_db;
CREATE DATABASE IF NOT EXISTS biblioteca_db;
CREATE DATABASE IF NOT EXISTS pedidos_db;
GRANT ALL PRIVILEGES ON auth_db.*       TO 'checkpoint'@'%';
GRANT ALL PRIVILEGES ON clientes_db.*   TO 'checkpoint'@'%';
GRANT ALL PRIVILEGES ON reservas_db.*   TO 'checkpoint'@'%';
GRANT ALL PRIVILEGES ON biblioteca_db.* TO 'checkpoint'@'%';
GRANT ALL PRIVILEGES ON pedidos_db.*    TO 'checkpoint'@'%';
FLUSH PRIVILEGES;
