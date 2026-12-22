# CI/CD: integración, entrega y versionado

Pipeline: [`.github/workflows/ci.yml`](../.github/workflows/ci.yml).

## Cuándo se ejecuta

| Evento | Qué hace |
| --- | --- |
| `pull_request` | Todas las validaciones; construye y escanea imágenes, **no publica** |
| `push` a `main` o `candidato/**` | Validaciones + publica imágenes en GHCR |
| `push` de tag `vX.Y.Z` | Validaciones + publica imágenes con versión semántica |
| `workflow_dispatch` | Ejecución manual |

Un push nuevo a la misma rama cancela la ejecución anterior (`concurrency`).

## Etapas y bloqueo

```
backend ──┐
frontend ─┼──> e2e ──> images (build → Trivy → SBOM → push)
security ─┘
```

| Job | Valida | Si falla |
| --- | --- | --- |
| `backend` | `mvn verify`: compila y ejecuta pruebas | No hay e2e ni imágenes |
| `frontend` | `npm ci` (lock reproducible) + build de producción | No hay e2e ni imágenes |
| `security` | Gitleaks (historial), Trivy en `package-lock.json` y Trivy config (Dockerfiles, Compose, Terraform) | No se publican imágenes |
| `e2e` | `docker compose up --wait` + `scripts/smoke-test.sh` | No se publican imágenes |
| `images` | Build, **Trivy de la imagen (bloqueante)**, SBOM y push | La imagen vulnerable nunca llega al registro |

Los jobs que dependen de otro (`needs`) no se ejecutan si el anterior falla:
ninguna imagen se publica sin pruebas, sin escaneo y sin smoke test aprobados.

## Política de vulnerabilidades

- Bloquea: severidad **HIGH o CRITICAL con parche disponible** (`--ignore-unfixed`).
- Excepciones en [`.trivyignore`](../.trivyignore): solo cuando el parche requiere
  un cambio de versión mayor o aún no es instalable. Cada una lleva justificación
  y **fecha de vencimiento** (`exp:`); al vencer, el pipeline vuelve a fallar.
- Java se escanea en la imagen (los JAR ya resueltos) y no en `pom.xml`, para no
  depender de descargas de Maven Central durante el escaneo.
- Se publica **exactamente la imagen escaneada** (mismo ID), no una reconstrucción.
- Dependabot abre PRs semanales para Maven, npm, imágenes base y acciones.

## Caché sin perder reproducibilidad

| Caché | Llave | Por qué es segura |
| --- | --- | --- |
| Maven (`~/.m2`) | hash de `pom.xml` | Si cambia el pom, se invalida; las versiones las fija el pom |
| npm (`~/.npm`) | hash de `package-lock.json` | `npm ci` instala solo lo que dice el lock |
| Capas Docker | `type=gha`, por componente | Una capa solo se reutiliza si sus entradas son idénticas |

La caché acelera, pero no decide versiones: las deciden `pom.xml`, `package-lock.json`
y las etiquetas de imagen base.

## Seguridad del pipeline

- `permissions: contents: read` global; solo `images` recibe `packages: write`.
- Acciones de terceros fijadas por **SHA** (inmutable), con la versión en comentario.
- Trivy y Gitleaks corren como imágenes con versión fija, sin acciones intermedias.
- `persist-credentials: false` en `checkout`: el token no queda en `.git/config`.
- La contraseña de PostgreSQL del e2e se genera al vuelo y no se imprime.
- En PRs (incluidos forks) no se publica ni se usan credenciales de escritura.

## Versionado y publicación de imágenes

Registro: GitHub Container Registry (`ghcr.io/<owner>/parking-backend` y `parking-frontend`).
No requiere cuenta externa y usa el `GITHUB_TOKEN` de la ejecución.

| Etiqueta | Ejemplo | Uso |
| --- | --- | --- |
| `sha-<commit>` | `sha-44bce1d` | **Inmutable**: identifica el commit exacto; base del rollback |
| Rama | `main`, `candidato-edgar-juarez` | Móvil: última imagen de la rama (entornos de prueba) |
| Semver | `1.2.0`, `1.2` | Releases: se crean con `git tag v1.2.0 && git push origin v1.2.0` |

- Cada ejecución publica el **digest** (`sha256:...`) en el resumen del job.
  Producción despliega por digest, no por etiqueta: una etiqueta se puede mover,
  un digest no.
- Las imágenes llevan etiquetas OCI (`org.opencontainers.image.revision`, `source`, `created`)
  para rastrear el commit desde la imagen.
- Se adjunta un **SBOM CycloneDX** por imagen como artefacto (30 días): permite
  saber en minutos si una CVE nueva afecta a una versión desplegada.

### Promoción entre ambientes

```
commit en main → sha-abc1234 (dev, automático)
              → git tag v1.2.0 → 1.2.0 (staging → prod, con aprobación)
```

La misma imagen (mismo digest) se promueve entre ambientes; solo cambia la
configuración inyectada (variables y secretos). Rollback = desplegar el digest
anterior (ver `docs/RUNBOOK.md`).

## Ejecutar las validaciones en local

```bash
./scripts/verify.sh                                   # backend + frontend
docker run --rm -v "$PWD:/repo" rhysd/actionlint:latest -no-color   # sintaxis del workflow
docker run --rm -v "$PWD:/repo" zricethezav/gitleaks:v8.30.1 git /repo --redact
docker run --rm -v /var/run/docker.sock:/var/run/docker.sock -v "$PWD:/src" -w /src \
  aquasec/trivy:0.77.0 image --severity HIGH,CRITICAL --ignore-unfixed \
  --ignorefile .trivyignore --exit-code 1 parking-backend:local
```
