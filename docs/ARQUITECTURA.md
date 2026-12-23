# Arquitectura y decisiones

## Local (Docker Compose)

```
                 navegador
                     │ :4200
              ┌──────▼──────┐  red edge
              │  frontend   │  nginx (uid 101, solo lectura)
              │  Angular +  │  CSP · X-Request-ID · log JSON
              │  proxy /neo │
              └──────┬──────┘
                     │ backend:8080 (DNS dinámico)
              ┌──────▼──────┐  127.0.0.1:8080 (depuración)
              │   backend   │  Spring Boot (uid 10001, solo lectura)
              │  Flyway     │  /actuator/prometheus (interno)
              └──────┬──────┘
                     │ red data (internal: sin Internet)
              ┌──────▼──────┐
              │ PostgreSQL  │  volumen parking_postgres_data
              └─────────────┘

Opcional (docker-compose.observability.yml):
  Prometheus ──scrape──> backend, postgres-exporter     Grafana ──> Prometheus
```

## AWS (Terraform, `infra/`)

```
Internet
   │ 443 (80 → redirige)
┌──▼───────────────────────── VPC 10.20.0.0/16 ─────────────────────────────┐
│ subredes públicas   ALB ───────────────┐                     NAT          │
│                      │ /*              │ /neo/*, /actuator/health          │
│ subredes app     ECS frontend      ECS backend ──────────> ECR, Secrets   │
│ (sin IP pública)  (Fargate)         (Fargate)               Manager, Logs │
│                                        │ 5432                (vía NAT)    │
│ subredes db                        RDS PostgreSQL (Multi-AZ en prod)      │
│ (sin Internet)                                                            │
└───────────────────────────────────────────────────────────────────────────┘
CloudWatch Logs · Container Insights · Performance Insights · VPC Flow Logs
```

## Entrega

```
commit ─> GitHub Actions ─> pruebas · e2e · Trivy ─> imagen sha-<commit> ─> registro
                                                              │
                         dev: automático  ─────────────────────┤
                         prod: tag vX.Y.Z + aprobación ────────┘  (se despliega por digest)
```

## Decisiones (ADR breves)

| # | Decisión | Alternativas | Motivo |
| --- | --- | --- | --- |
| 1 | **ECS Fargate** para el cómputo | EKS, EC2, App Runner | Sin servidores ni plano de control que mantener; rolling update y circuit breaker incluidos. EKS es excesivo para dos servicios |
| 2 | **RDS PostgreSQL** administrado | PostgreSQL en contenedor, Aurora | Respaldos, PITR y Multi-AZ sin operación propia. Aurora cuesta más para esta carga |
| 3 | **Secretos gestionados por RDS** en Secrets Manager | Variables en tfvars, SSM | La contraseña nunca pasa por Terraform ni git; rotación nativa |
| 4 | **ALB enruta `/neo/*` al backend** | Proxy en nginx (como en local) | Escala cada servicio por separado y evita un salto extra |
| 5 | **Flyway + `ddl-auto: validate`** | `ddl-auto: update` | Esquema versionado, revisable y reproducible; la app falla si no coincide |
| 6 | **Imagen backend `temurin:17-jre-noble`** | alpine, distroless | La variante alpine de Java 17 no existe para arm64; noble es multiarquitectura e incluye `wget` para el healthcheck |
| 7 | **nginx `1.30-alpine-slim`** (stable) | mainline 1.31, imagen completa | Rama recomendada para producción; slim reduce paquetes y CVE (77 → 46 MB) |
| 8 | **Trivy + Gitleaks como contenedores** | Acciones de terceros | Versión fija, sin licencias, mismo comando en local y en CI |
| 9 | **Publicar la imagen escaneada**, sin reconstruir | Build y push en un paso | Garantiza que lo publicado es lo que pasó el escaneo |
| 10 | **Excepciones con vencimiento** (`.trivyignore`) | Bloquear todo / solo reportar | Bloquea lo corregible sin frenar por parches inexistentes; obliga a revisar |
| 11 | **GHCR** como registro del pipeline; **ECR** en AWS | Docker Hub | GHCR no requiere otra cuenta; ECR permite que ECS descargue con IAM, sin credenciales |
| 12 | **`apt/apk upgrade`** en las imágenes | Solo imagen base | Aplica parches publicados antes de que se reconstruya la base; la reproducibilidad la da el digest |
