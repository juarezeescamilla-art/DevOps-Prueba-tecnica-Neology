# Estacionamiento Neology — entrega DevOps

Aplicación de estacionamiento (Spring Boot 3.5 + Angular 18 + PostgreSQL 16) preparada para
operar de forma segura, observable y reproducible: contenedores endurecidos, pipeline de
GitHub Actions, infraestructura en AWS con Terraform, observabilidad con SLO y procedimientos
de recuperación probados.

| Documento | Contenido |
| --- | --- |
| [docs/ARQUITECTURA.md](docs/ARQUITECTURA.md) | Diagramas local y AWS, decisiones (ADR) |
| [docs/CI-CD.md](docs/CI-CD.md) | Pipeline, política de vulnerabilidades, versionado y publicación |
| [infra/README.md](infra/README.md) | Terraform: módulos, variables por ambiente, secretos, salidas |
| [docs/SEGURIDAD.md](docs/SEGURIDAD.md) | Secretos, privilegio mínimo, escaneo, riesgos y tratamiento |
| [docs/OBSERVABILIDAD.md](docs/OBSERVABILIDAD.md) | Logs, métricas, correlación, SLI/SLO, alertas |
| [docs/RUNBOOK.md](docs/RUNBOOK.md) | Despliegue, rollback, respaldo, restauración, incidente |
| [docs/EVIDENCIA.md](docs/EVIDENCIA.md) | Resultados de las validaciones ejecutadas |

## Inicio rápido

Requisitos: Docker con Compose v2, puertos `4200` y `8080` libres.

```bash
cp .env.example .env          # y cambiar POSTGRES_PASSWORD (obligatoria)
docker compose up --build --wait
./scripts/smoke-test.sh
```

| | URL |
| --- | --- |
| Aplicación | <http://localhost:4200> |
| Salud | <http://localhost:4200/actuator/health> |
| API directa (solo local) | <http://127.0.0.1:8080/neo/vehiculos> |

Detener: `docker compose down` (conserva datos) · `docker compose down --volumes` (borra la base).

### Con observabilidad

```bash
# .env debe incluir GRAFANA_ADMIN_PASSWORD
docker compose -f docker-compose.yml -f docker-compose.observability.yml up -d --wait
```

Prometheus en <http://localhost:9090> y Grafana en <http://localhost:3000> (panel *Parking API*).

### Sin Docker (desarrollo, H2 en memoria)

Java 17, Maven 3.9+, Node 22.

```bash
cd backend && mvn spring-boot:run          # terminal 1
cd frontend && npm ci && npm start         # terminal 2
```

## Validación

```bash
./scripts/verify.sh                         # pruebas Java + build Angular
docker compose up --build --wait && ./scripts/smoke-test.sh
cd infra && terraform fmt -check -recursive && terraform init -backend=false \
  && terraform validate && terraform test
```

El pipeline ejecuta lo anterior, además de Gitleaks y Trivy (dependencias, configuración e
imágenes), y solo publica imágenes si todo pasa. Detalle en [docs/CI-CD.md](docs/CI-CD.md).

## Operación

```bash
./scripts/backup.sh                                  # respaldo con checksum
./scripts/restore.sh backups/<archivo>.dump          # verifica en base temporal
./scripts/restore.sh backups/<archivo>.dump --apply  # restaura
IMAGE_TAG=sha-<anterior> docker compose up -d --no-build --wait   # rollback
```

## Estructura

```text
.
├── .github/                 Pipeline (ci.yml) y Dependabot
├── backend/                 API Spring Boot + Flyway + Dockerfile
├── frontend/                Angular + nginx + Dockerfile
├── infra/                   Terraform (network, security, database, app) + pruebas
├── observability/           Prometheus, reglas de alerta, Grafana
├── scripts/                 verify, smoke-test, backup, restore
├── docs/                    Arquitectura, CI/CD, seguridad, observabilidad, runbook, evidencia
├── docker-compose.yml
├── docker-compose.observability.yml
├── .env.example
└── .trivyignore             Excepciones de vulnerabilidades con vencimiento
```

## Cambios principales respecto a la base

- **Contenedores:**
  - Imágenes multi-stage por capas y sin root.
  - Sistema de archivos de solo lectura y sin `curl`.
  - Healthchecks de readiness y apagado ordenado.
  - Redes segmentadas y contraseña obligatoria.
- **Base de datos:** esquema versionado con Flyway (antes `ddl-auto: update`).
- **Seguridad:**
  - Se pasó de unas 140 vulnerabilidades HIGH/CRITICAL a 0 con parche instalable.
  - Spring Boot pasó de 3.3.5 a 3.5.16 y nginx a la versión 1.30 (stable).
- **CI/CD:**
  - Pruebas, e2e con Compose, Gitleaks, Trivy y Terraform.
  - Publicación en GHCR con etiquetas `sha-<commit>` y semver, más SBOM.
- **IaC:** VPC de 3 capas, ECS Fargate, RDS con secretos gestionados y estado remoto en S3.
- **Observabilidad:**
  - Logs JSON y `X-Request-ID` de nginx al backend.
  - Métricas de Prometheus, SLO de 99.5 % y alertas de burn rate y de conexiones.
- **Recuperación:** respaldo y restauración probados (RTO local de 22 s), rollback por etiqueta (11 s) y runbook del incidente.
- **Correcciones a la base:**
  - `package-lock.json` desincronizado.
  - Scripts sin permiso de ejecución.
  - `.env.example` faltante.
  - nginx resolvía el backend una sola vez y respondía 502 tras un despliegue.

## API

| Método | Ruta | Objetivo |
| --- | --- | --- |
| `GET` | `/neo/vehiculos` | Listar vehículos |
| `GET` | `/neo/vehiculos/{placa}` | Consultar vehículo y estancias |
| `POST` | `/neo/vehiculos/oficiales` | Alta de vehículo oficial |
| `POST` | `/neo/vehiculos/residentes` | Alta de vehículo residente |
| `POST` | `/neo/vehiculos/no-residentes` | Alta de vehículo no residente |
| `POST` | `/neo/estancias/entrada` | Registrar entrada |
| `POST` | `/neo/estancias/salida` | Registrar salida y calcular cobro |
| `GET` | `/neo/residentes/pagos` | Reporte de residentes |
| `POST` | `/neo/mes/iniciar` | Reiniciar el mes |
| `GET` | `/actuator/health` | Salud del backend |

Reglas de negocio: residentes $0.05/min acumulado, no residentes $0.50/min al salir,
oficiales sin cobro; cada minuto iniciado cuenta completo (`BigDecimal`).
