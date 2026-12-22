# Observabilidad

## Cómo levantarla

```bash
# .env debe tener GRAFANA_ADMIN_PASSWORD (ver .env.example)
docker compose -f docker-compose.yml -f docker-compose.observability.yml up -d --wait
```

| Herramienta | URL | Para qué |
| --- | --- | --- |
| Prometheus | <http://localhost:9090> | Métricas, consultas y estado de alertas (`/alerts`) |
| Grafana | <http://localhost:3000> (usuario `admin`) | Panel **Parking API** |

Ambas escuchan solo en `127.0.0.1`.

## Logs

| Origen | Formato | Campos clave |
| --- | --- | --- |
| nginx | JSON (stdout) | `request_id`, `method`, `uri`, `status`, `request_time`, `upstream_status`, `upstream_time` |
| backend | JSON `logstash` (perfil `postgres`) | `request_id`, `message` (`POST /neo/... 404 87ms`), `level`, `logger_name` |

En local con H2 el backend escribe texto legible. Los logs van a stdout: en AWS los recoge
CloudWatch Logs sin agentes extra.

## Correlación frontend → backend

1. nginx toma el `X-Request-ID` de la petición o genera uno (`$request_id`).
2. Lo escribe en su log y lo reenvía al backend.
3. El backend (`CorrelationIdFilter`) lo valida, lo pone en el MDC (aparece en cada línea
   de log de esa petición) y lo devuelve en la respuesta.

```bash
curl -H "X-Request-ID: demo-1" localhost:4200/neo/vehiculos
docker compose logs frontend backend | grep demo-1
```

Siguiente paso en AWS: trazas con OpenTelemetry + X-Ray usando el mismo ID.

## Métricas

El backend expone `/actuator/prometheus` (solo en la red interna; nginx lo bloquea).

| Métrica | Qué mide |
| --- | --- |
| `http_server_requests_seconds_*` | Peticiones por endpoint, status y latencia (histograma) |
| `hikaricp_connections_active / pending / max` | Uso del pool de conexiones |
| `pg_stat_activity_count` | Conexiones de PostgreSQL por estado (postgres-exporter) |
| `pg_settings_max_connections` | Límite de conexiones de PostgreSQL |
| `up` | Si Prometheus puede leer cada servicio |

## SLI y SLO

- **SLI:** proporción de peticiones a `/neo/**` que responden **sin 5xx y en menos de 500 ms**.
- **SLO:** **99.5 %** en una ventana de 30 días.
- **Error budget:** 0.5 % ≈ 3.6 horas al mes.

```promql
sum(increase(http_server_requests_seconds_bucket{uri=~"/neo/.*", status!~"5..", le="0.5"}[30d]))
  / sum(increase(http_server_requests_seconds_count{uri=~"/neo/.*"}[30d]))
```

Los 4xx cuentan como buenos: son errores del cliente, no del servicio.

## Alertas

Definidas en [`observability/alerts.yml`](../observability/alerts.yml).

| Alerta | Condición | Severidad |
| --- | --- | --- |
| `SLOBurnRateAlto` | Error ratio > 14.4 × 0.5 % en 1 h **y** en 5 min | critical |
| `ErroresAPI5xx` | > 5 % de respuestas 5xx durante 5 min | critical |
| `LatenciaP95Alta` | p95 > 500 ms durante 10 min | warning |
| `BackendCaido` | `up == 0` durante 1 min | critical |
| `PoolConexionesEsperando` | Peticiones esperando conexión de Hikari durante 2 min | warning |
| `PoolConexionesSaturado` | Pool > 80 % durante 5 min | warning |
| `PostgresConexionesAltas` | > 80 % de `max_connections` durante 5 min | critical |

**Burn rate 14.4:** a ese ritmo se gastaría el 2 % del presupuesto mensual en una hora.
La doble ventana (1 h y 5 min) evita alertar por picos ya resueltos.

En producción, Alertmanager (o CloudWatch Alarms) enviaría las alertas a guardia
(Slack, PagerDuty). Aquí se ven en Prometheus → Alerts.

## Panel de Grafana

`Parking API` (provisionado desde `observability/grafana/dashboards/`):
SLI de 30 días, error ratio, backend arriba, peticiones por status, latencia p50/p95/p99,
pool Hikari y conexiones de PostgreSQL.

## Validación realizada

- Correlación: el mismo `request_id` aparece en nginx, en el backend y en la respuesta.
- Prometheus lee backend, postgres-exporter y a sí mismo (`up`); 13 reglas válidas (`promtool`).
- Alerta `BackendCaido`: `pending` a los 30 s, `firing` a los 90 s y se resuelve al volver el backend.
