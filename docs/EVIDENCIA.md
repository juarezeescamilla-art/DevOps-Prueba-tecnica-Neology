# Evidencia de validaciones

Ejecutadas el 2026-12-20 en macOS (Apple Silicon) con Docker Desktop, siguiendo
`GUIA_EVALUACION.md`.

## 1. Pruebas y compilación — `./scripts/verify.sh`

```
[INFO] Tests run: 6, Failures: 0, Errors: 0, Skipped: 0
[INFO] BUILD SUCCESS
Application bundle generation complete. [1.665 seconds]
VALIDACIÓN CORRECTA: backend y frontend compilan; las pruebas finalizaron correctamente.
```

## 2. Stack completo

`docker compose config` → correcto. `docker compose build --no-cache` → 1 min 45 s.

```
$ docker compose up --detach --wait && docker compose ps
SERVICE    IMAGE                    STATUS                    PORTS
backend    parking-backend:local    Up 10 seconds (healthy)   127.0.0.1:8080->8080/tcp
database   postgres:16-alpine       Up 16 seconds (healthy)   5432/tcp
frontend   parking-frontend:local   Up 5 seconds (healthy)    0.0.0.0:4200->8080/tcp
```

```
$ ./scripts/smoke-test.sh
[1/6] Verificando salud del backend...
[2/6] Registrando residente DEV-153042...
[3/6] Registrando entrada...
[4/6] Registrando salida...
[5/6] Verificando reporte de residentes...
[6/6] Verificando frontend cuando está disponible...
Frontend y proxy hacia la API disponibles.
SMOKE TEST CORRECTO para la placa DEV-153042.
```

| Control | Resultado |
| --- | --- |
| Usuarios | backend `uid=10001(app)`, frontend `uid=101(nginx)` |
| FS de solo lectura | `touch /app/x` → `Read-only file system` |
| Base sin Internet | red `data` con `internal=true`; conexión a 1.1.1.1:443 falla |
| Actuator | `/actuator/health` 200, `/actuator/info` 404 vía nginx |
| Apagado ordenado | `Graceful shutdown complete` en ~0.2 s |
| Tamaño de imágenes | backend 539 MB (capa de código ~229 kB), frontend 45.8 MB |

## 3. Seguridad

```
trivy fs npm (gate):        exit=0
trivy config (gate):        exit=0
trivy image backend (gate): exit=0
trivy image frontend (gate): exit=0
gitleaks: 19 commits scanned no leaks found
git ls-files | grep .env/.pem/id_rsa → Sin secretos versionados
```

| Vulnerabilidades HIGH/CRITICAL | Antes | Después |
| --- | --- | --- |
| Imagen frontend (SO) | 78 | 12 (sin parche publicado; excepción con vencimiento) |
| Imagen backend (SO) | 2 | 0 |
| JARs backend | 44 | 2 (requieren Spring Boot 4; excepción) |
| npm | 17 | 17 (requieren Angular 19+; excepción) |
| **Con parche instalable** | **~140** | **0** |

## 4. Pipeline

`actionlint` → sin observaciones. Ejecución en GitHub: ver la pestaña *Actions* de la rama
`candidato/edgar-juarez`.

**El gate funcionó en la primera ejecución**
([run 51113031167](https://github.com/juarezeescamilla-art/DevOps-Prueba-tecnica-Neology/actions/runs/51113031167)):
Trivy detectó `parse5` CVE-2026-133245 (HIGH), publicada después del último escaneo
local, y el job de imágenes no corrió. Se aceptó con vencimiento (ver
[SEGURIDAD.md §5](SEGURIDAD.md#5-riesgos-aceptados-temporales)).

## 5. Infraestructura

```
$ cd infra
$ terraform fmt -check -recursive      → OK
$ terraform init -backend=false        → hashicorp/aws v6.75.0
$ terraform validate                   → Success! The configuration is valid.
$ terraform test                       → Success! 3 passed, 0 failed.
```

Trivy `config` sobre `infra/`: 72 controles aprobados, 0 fallas MEDIUM/HIGH/CRITICAL
(5 LOW: uso de llaves KMS propias, documentadas como mejora).

`terraform plan` contra AWS real requiere credenciales; `terraform test` ejecuta el plan de
dev y prod con un provider simulado.

## 6. Observabilidad

| Prueba | Resultado |
| --- | --- |
| Correlación | `X-Request-ID: demo-correlacion-3` en el log de nginx, en el log JSON del backend y en la respuesta |
| Prometheus | targets `backend`, `postgres`, `prometheus` → `up` |
| Reglas | 13 válidas (`promtool check rules`) |
| Métricas | ~2 req/s por status, p95 = 95 ms, error ratio = 0 |
| Alerta | Backend detenido → `BackendCaido` `pending` (30 s) → `firing` (90 s) → resuelta al volver |
| Grafana | Panel *Parking API* provisionado automáticamente |
| Hallazgo | Tras recrear el backend, nginx respondía **502** (resolvía la IP una sola vez). Corregido con `resolver` + `resolve`; el smoke test ahora también prueba la API a través de nginx |

## 7. Recuperación

```
ANTES: 8 vehículos, 8 estancias
./scripts/backup.sh                → parking-20261220T212042Z.dump (8 KB) + .sha256
./scripts/restore.sh <dump>        → checksum OK; base temporal: vehicles 8, parking_stays 8, flyway 1
docker volume rm ..._parking_postgres_data   (desastre simulado)
DESPUÉS DEL DESASTRE: 0 vehículos, 0 estancias
./scripts/restore.sh <dump> --apply
RESTAURADO: 8 vehículos, 8 estancias
RTO local medido: 22 s
SMOKE TEST CORRECTO
```

Rollback de aplicación: `IMAGE_TAG=sha-288c67a docker compose up -d --no-build --wait` →
**11 s**, servicios sanos y smoke test correcto.
