# Runbook de operación

Procedimientos para desplegar, revertir, respaldar, restaurar y atender incidentes.
Los tiempos marcados como **medido** se obtuvieron en el stack local (ver `docs/EVIDENCIA.md`).

---

## 1. Despliegue

### Local / servidor con Docker Compose

```bash
# Imagen publicada por el pipeline (etiqueta inmutable del commit)
REGISTRY=ghcr.io/<owner>/ IMAGE_TAG=sha-<commit> docker compose up -d --no-build --wait
./scripts/smoke-test.sh
```

`--wait` no termina hasta que los healthchecks pasan; si un contenedor no queda sano,
el comando falla.

### AWS (ECS Fargate, ver `infra/`)

1. El pipeline publica la imagen y su **digest**.
2. Se actualiza la variable `backend_image` / `frontend_image` con el digest y se aplica Terraform
   (o se registra una nueva *task definition*).
3. ECS hace *rolling update*: arranca tareas nuevas, espera que el ALB las vea sanas y
   luego retira las viejas.
4. El *deployment circuit breaker* revierte solo si las tareas nuevas no quedan sanas.

**Criterio de éxito:** smoke test correcto y, durante 15 min, sin alertas de
`ErroresAPI5xx`, `LatenciaP95Alta` ni `PoolConexiones*`.

---

## 2. Rollback

### Aplicación

| Entorno | Acción | Tiempo |
| --- | --- | --- |
| Compose | `IMAGE_TAG=sha-<anterior> docker compose up -d --no-build --wait` | **11 s (medido)** |
| ECS | `aws ecs update-service --cluster <c> --service <s> --task-definition <familia>:<revisión-anterior>` | 3–5 min (drenado del ALB) |

La etiqueta `sha-<commit>` es inmutable: siempre apunta a la misma imagen.

**Cuándo hacer rollback sin esperar diagnóstico:** el problema empezó justo después de un
despliegue y el error ratio supera el SLO. Primero se contiene; después se investiga.

### Configuración

- Variables y recursos: viven en git (Compose, Terraform). Rollback = `git revert` + aplicar.
- Secretos (AWS Secrets Manager): volver a la versión anterior y forzar un nuevo despliegue
  para que las tareas lo lean:
  ```bash
  aws secretsmanager update-secret-version-stage --secret-id <id> \
    --version-stage AWSCURRENT --move-to-version-id <versión-anterior> --remove-from-version-id <actual>
  aws ecs update-service --cluster <c> --service <s> --force-new-deployment
  ```

### Base de datos (migraciones Flyway)

Las migraciones se escriben **compatibles hacia atrás** (*expand / contract*):

1. *Expand:* agregar columnas o tablas nuevas sin quitar las viejas.
2. Desplegar el código que usa lo nuevo.
3. *Contract:* en un despliegue posterior, borrar lo viejo.

Así la imagen anterior sigue funcionando con el esquema nuevo y el rollback de la app **no
requiere revertir la base**. Una migración destructiva solo se revierte restaurando un respaldo.

---

## 3. Respaldo

### Objetivos

| | Local (pg_dump) | AWS (RDS) |
| --- | --- | --- |
| **RPO** (datos que se pueden perder) | Hasta el último respaldo (programado cada 24 h) | **≤ 5 min** (PITR: logs de transacciones cada 5 min) |
| **RTO** (tiempo para volver) | **22 s medido** (8 KB de datos) | **≤ 30 min** (crear instancia desde PITR + cambiar endpoint) |
| Retención | 7 respaldos | 7 días (dev) / 14 días (prod) |

### Local

```bash
./scripts/backup.sh          # crea backups/parking-<fecha>.dump + .sha256 y conserva los últimos 7
```

Programado, por ejemplo con cron: `0 3 * * * cd /ruta && ./scripts/backup.sh`.
Los respaldos deben copiarse fuera del servidor (S3 con versionado y cifrado).

### AWS

- Respaldos automáticos de RDS + PITR (`backup_retention_period` en Terraform).
- Snapshot manual antes de cada migración riesgosa:
  `aws rds create-db-snapshot --db-instance-identifier <id> --db-snapshot-identifier pre-<versión>`.

---

## 4. Restauración (procedimiento comprobable)

### Local

```bash
# 1. Verificar el respaldo sin tocar la base real (checksum + restauración en base temporal)
./scripts/restore.sh backups/parking-<fecha>.dump

# 2. Aplicarlo (detiene el backend, restaura en una transacción y vuelve a levantarlo)
./scripts/restore.sh backups/parking-<fecha>.dump --apply

# 3. Comprobar
./scripts/smoke-test.sh
```

El paso 1 muestra conteos de `vehicles`, `parking_stays` y la versión de Flyway: si no
coinciden con lo esperado, no se aplica.

**Prueba realizada:** 8 vehículos y 8 estancias → respaldo → se borra el volumen de
PostgreSQL → la app arranca vacía (0 / 0) → `--apply` → 8 / 8 y smoke test correcto, en 22 s.

### AWS (PITR)

1. Restaurar a una **instancia nueva** (nunca sobre la dañada):
   ```bash
   aws rds restore-db-instance-to-point-in-time \
     --source-db-instance-identifier parking-prod \
     --target-db-instance-identifier parking-prod-restore \
     --restore-time 2026-12-20T15:00:00Z
   ```
2. Validar conteos contra la nueva instancia.
3. Apuntar el backend al nuevo endpoint (variable `DB_URL` / Terraform) y desplegar.
4. Conservar la instancia vieja hasta cerrar el incidente.

**Prueba periódica:** restaurar mensualmente en un ambiente aislado y registrar el tiempo real
(es la única forma de saber si el RTO se cumple).

---

## 5. Respuesta a incidente

> Después de un despliegue, el frontend responde, pero una parte de las solicitudes al backend
> devuelve error y la latencia aumenta. PostgreSQL reporta un crecimiento repentino de conexiones.

### 5.1 Primeros 5 minutos

1. **Declarar el incidente** y asignar un responsable (*incident commander*) y quien comunica.
2. Abrir un canal (`#inc-parking-<fecha>`) y anotar todo con hora.
3. **¿Coincide con un despliegue?** Si sí y el impacto es alto → **rollback inmediato**
   (sección 2, ~11 s en Compose, 3–5 min en ECS). Diagnosticar después.

### 5.2 Señales a revisar

| Señal | Dónde | Qué buscar |
| --- | --- | --- |
| Error ratio y 5xx por endpoint | Grafana *Parking API* / `sum by (uri,status) (rate(http_server_requests_seconds_count[5m]))` | ¿Todos los endpoints o uno? |
| Latencia p95/p99 | Grafana | ¿Subió junto con los errores? |
| Versión desplegada | `docker compose ps` / ECS *deployments* | ¿Qué imagen corre y desde cuándo? |
| Pool Hikari | `hikaricp_connections_active`, `pending` | `pending > 0` = la app espera conexiones |
| Conexiones PostgreSQL | `pg_stat_activity_count` por estado | Muchas `idle in transaction` = fuga; muchas `active` = consultas lentas |
| Detalle en la base | `select state, wait_event_type, count(*) from pg_stat_activity group by 1,2;` | Bloqueos (`Lock`), transacciones largas |
| Logs del backend | `docker compose logs backend \| grep -E 'ERROR\|timeout'` | `Connection is not available`, `leak detection` |
| Correlación | `X-Request-ID` de una petición fallida en nginx → mismo ID en backend | Ruta exacta del error |
| Réplicas | ECS *desired / running count* | ¿El despliegue multiplicó tareas? |

### 5.3 Hipótesis (de más a menos probable)

1. **Más réplicas × tamaño del pool > `max_connections`.** Ej.: 10 tareas × 10 conexiones = 100
   = límite de PostgreSQL. Las nuevas conexiones fallan → errores 5xx parciales.
2. **Fuga de conexiones** en el código nuevo (transacción que no se cierra): crecen
   `idle in transaction`; Hikari registra *leak detection* a los 30 s.
3. **Consulta lenta o sin índice** introducida en el despliegue: las conexiones se quedan
   `active` más tiempo, el pool se agota, sube la latencia.
4. **Migración que bloquea una tabla** (`ALTER TABLE` largo): esperas de tipo `Lock`.
5. **Reintentos agresivos** del cliente o del ALB que multiplican la carga.

### 5.4 Contención

- **Rollback** a la imagen anterior (resuelve 2, 3 y 5 si vienen del código).
- Si el problema son las réplicas: **reducir `desired_count`** o bajar `DB_POOL_MAX`.
- Terminar sesiones colgadas (con cuidado, solo `idle in transaction` antiguas):
  ```sql
  select pg_terminate_backend(pid) from pg_stat_activity
  where state = 'idle in transaction' and state_change < now() - interval '5 minutes';
  ```
- Si una migración bloquea: cancelarla (`pg_cancel_backend`) y revertir el despliegue.

### 5.5 Recuperación

1. Confirmar: error ratio < 0.5 %, p95 < 500 ms, `pending = 0`, conexiones estables 15 min.
2. Smoke test contra producción.
3. Si hubo datos afectados: evaluar restauración (sección 4).

### 5.6 Comunicación

| Momento | A quién | Contenido |
| --- | --- | --- |
| Inicio (≤ 15 min) | Interesados / soporte | Qué falla, impacto, que se está atendiendo |
| Cada 30 min | Mismo canal | Avance, próxima acción, siguiente actualización |
| Cierre | Todos | Resuelto, duración, impacto, error budget consumido |
| ≤ 5 días | Equipo | Postmortem **sin culpables** con acciones y responsables |

### 5.7 Acciones preventivas

- Alertas ya incluidas: `PoolConexionesEsperando`, `PoolConexionesSaturado`,
  `PostgresConexionesAltas`, `SLOBurnRateAlto`.
- Regla de capacidad: `réplicas máximas × DB_POOL_MAX < max_connections × 0.8`.
- **RDS Proxy** entre ECS y RDS para multiplexar conexiones.
- Despliegue **canary** (10 % del tráfico) con rollback automático por error ratio.
- Prueba de carga en staging antes de cambios de pool, réplicas o consultas.
- `leak-detection-threshold` ya activo (30 s) en Hikari.
- Revisión de migraciones: prohibir `ALTER` bloqueantes sin `lock_timeout`.
