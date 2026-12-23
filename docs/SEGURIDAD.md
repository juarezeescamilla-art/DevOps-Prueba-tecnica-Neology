# Seguridad

## 1. Secretos

**Regla:** ningún secreto vive en el repositorio ni en las imágenes. Se inyectan en tiempo de
ejecución según el ambiente.

| Ambiente | Dónde vive el secreto | Cómo llega a la app |
| --- | --- | --- |
| Local | `.env` (ignorado por git; plantilla en `.env.example`) | Compose lo pasa como variable de entorno |
| CI | Generado al vuelo (`openssl rand`) o `GITHUB_TOKEN` automático | Variable del job; nunca se imprime |
| AWS | Secrets Manager (contraseña creada por RDS) | ECS `secrets.valueFrom` al arrancar la tarea |

Controles que lo garantizan:

- `POSTGRES_PASSWORD` es obligatoria (`${VAR:?}`): sin ella Compose no arranca. Ya no hay
  contraseñas por defecto en Compose ni en `application-postgres.yml`.
- `.gitignore` excluye `.env`, `*.pem`, `*.key`, estado de Terraform y respaldos.
- `.dockerignore` evita copiar archivos locales a las imágenes.
- **Gitleaks** revisa todo el historial en cada ejecución del pipeline.
- En AWS, la contraseña la genera RDS (`manage_master_user_password`): no pasa por Terraform,
  por el estado ni por git.

**Rotación sin reconstruir:** se rota el secreto en Secrets Manager y se fuerza un nuevo
despliegue (`aws ecs update-service --force-new-deployment`). La imagen no cambia.

## 2. Privilegio mínimo

| Capa | Control |
| --- | --- |
| Contenedores | Usuario sin privilegios (backend UID 10001, nginx UID 101); código propiedad de root |
| Contenedores | Sistema de archivos de solo lectura, `cap_drop: ALL`, `no-new-privileges`, límites de CPU/RAM |
| Red local | Base de datos en red `internal` (sin Internet); backend solo en `127.0.0.1` |
| Red AWS | Security groups encadenados: Internet → ALB → app → db; RDS y ECS sin IP pública |
| Endpoints | nginx solo publica `/actuator/health`; métricas y resto de actuator quedan internos |
| IAM (AWS) | Rol de ejecución solo lee **ese** secreto; rol de tarea sin permisos |
| Pipeline | `contents: read` global; `packages: write` solo en el job que publica |
| Pipeline | Acciones fijadas por SHA; `persist-credentials: false` |

## 3. Escaneo

| Qué | Herramienta | Dónde | ¿Bloquea? |
| --- | --- | --- | --- |
| Secretos en el historial | Gitleaks 8.30 | Job `security` | Sí |
| Dependencias npm | Trivy `fs` | Job `security` | Sí (HIGH/CRITICAL con parche) |
| Dockerfiles, Compose y Terraform | Trivy `config` | Job `security` | Sí (HIGH/CRITICAL) |
| Imágenes: SO + JARs | Trivy `image` | Job `images` | Sí (HIGH/CRITICAL con parche) |
| Inventario (SBOM) | Trivy CycloneDX | Job `images` | No (artefacto) |
| Imágenes en ECR | Scan on push | AWS | Alerta |
| Dependencias desactualizadas | Dependabot | Semanal | PR que pasa por el pipeline |

Las excepciones viven en [`.trivyignore`](../.trivyignore), cada una con **fecha de vencimiento**.

## 4. Riesgos detectados y tratamiento

| # | Riesgo encontrado en la base | Impacto | Tratamiento |
| --- | --- | --- | --- |
| 1 | **~140 vulnerabilidades HIGH/CRITICAL** en imágenes y dependencias (Tomcat 10.1.31 con CVE-2025-24813 crítica, Alpine 3.21 sin parches) | Ejecución remota, fuga de datos | Spring Boot 3.3.5 → 3.5.16, parches de Tomcat/Jackson/driver, nginx 1.30 stable, `apt/apk upgrade`. Hoy: **0 con parche instalable**. Gate de Trivy en CI |
| 2 | **Contraseña por defecto** `parking_dev_password` en Compose y en el perfil postgres | Acceso a la base con una clave conocida | Eliminada; variable obligatoria; Secrets Manager en AWS |
| 3 | **`ddl-auto: update`**: Hibernate modificaba el esquema al arrancar | Cambios no auditados, pérdida de datos | Flyway versiona el esquema; Hibernate solo `validate` |
| 4 | **Backend y actuator expuestos** en el host y a través de nginx | Superficie de ataque, fuga de información | Backend en `127.0.0.1`; nginx solo publica `/actuator/health`; SG en AWS |
| 5 | **`curl` instalado** en la imagen solo para el healthcheck | Herramienta útil para un atacante, más CVE | Eliminado; healthcheck con `wget` de la base |
| 6 | **Código propiedad del usuario de la app** | Una app comprometida podría reescribir su código | Archivos de root, proceso sin privilegios, FS de solo lectura |
| 7 | **`package-lock.json` desincronizado**: `npm ci` fallaba | Builds no reproducibles, dependencias no revisadas | Lock sincronizado; CI usa `npm ci` |
| 8 | **Node 20 en el build** (fin de soporte abril 2026) | Herramienta sin parches en la cadena de build | Node 22 LTS |
| 9 | **Consola H2 habilitada** en el perfil por defecto | Acceso a la base en memoria | Solo aplica en desarrollo local; deshabilitada en el perfil `postgres` (contenedores y AWS) |
| 10 | **Sin cabeceras de seguridad completas** en nginx | XSS, clickjacking | CSP con `script-src 'self'`, `X-Frame-Options`, `Permissions-Policy`, `server_tokens off` |

## 5. Riesgos aceptados (temporales)

| Componente | Motivo | Mitigación | Vence |
| --- | --- | --- | --- |
| Angular 18 (14 CVE) | El parche requiere Angular 19+ (cambio de código) | CSP estricta; sin HTML de usuarios | 2027-03-31 |
| parse5 7.3 vía Angular CDK (1 CVE) | El parche 8.x es solo ESM; llega al migrar Angular | Solo se usa al compilar; no llega al navegador | 2027-03-31 |
| spring-web y spring-webmvc 6.2 (3 CVE) | El parche requiere Spring Boot 4 | Plan de migración; CVE-2026-47889 solo afecta WebFlux sobre Jetty (no se usa) | 2027-03-31 |
| nginx 1.30.6 / busybox (8 CVE) | Parche aún no publicado en Alpine | Dependabot propondrá la imagen nueva | 2027-01-31 |

## 6. Mejoras siguientes

- Firmar imágenes con cosign y verificar la firma antes de desplegar.
- OIDC de GitHub hacia AWS (sin llaves de larga duración).
- VPC endpoints para quitar la salida por NAT de ECS.
- Llaves KMS propias para logs, ECR y Performance Insights.
- Usuario de base de datos propio para la app (no el administrador) y TLS hacia RDS validado.
- WAF delante del ALB.
