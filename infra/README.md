# Infraestructura (Terraform · AWS)

```
Internet ──> ALB (subredes públicas, 80/443)
               ├── /neo/*, /actuator/health ──> ECS backend  ─┐ (subredes app, sin IP pública)
               └── /*                       ──> ECS frontend  │
                                                              └──> RDS PostgreSQL (subredes db, sin Internet)
ECS ──NAT──> ECR · Secrets Manager · CloudWatch
```

| Módulo | Recursos |
| --- | --- |
| `network` | VPC, 3 capas de subredes por zona, IGW, NAT (1 en dev, 1 por zona en prod), flow logs |
| `security` | Security groups encadenados: Internet → ALB → app → db |
| `database` | RDS PostgreSQL 16 cifrado, contraseña gestionada por AWS en Secrets Manager, PITR, Multi-AZ en prod |
| `app` | ECR inmutable, clúster ECS Fargate, servicios con circuit breaker, ALB, IAM mínimo, CloudWatch Logs |

## Validar (sin cuenta de AWS)

```bash
cd infra
terraform fmt -check -recursive
terraform init -backend=false
terraform validate
terraform test          # plan de dev y prod con provider simulado
```

## Desplegar (con cuenta)

```bash
terraform init -backend-config=envs/dev.backend.hcl     # estado remoto en S3 con bloqueo
terraform plan  -var-file=envs/dev.tfvars -var image_tag=sha-<commit>
terraform apply -var-file=envs/dev.tfvars -var image_tag=sha-<commit>
```

El bucket de estado se crea una sola vez fuera de este código (versionado y cifrado).

## Variables por ambiente

| | dev | prod |
| --- | --- | --- |
| NAT | 1 | 1 por zona |
| Réplicas backend / frontend | 1 / 1 | 2 / 2 |
| RDS | `db.t4g.micro`, una zona | `db.t4g.medium`, Multi-AZ |
| Respaldos | 7 días | 14 días |
| Protección contra borrado | no | sí |
| TLS | HTTP | HTTPS (ACM), HTTP redirige |

## Secretos

RDS crea la contraseña (`manage_master_user_password`) y la guarda en Secrets Manager.
La task definition la referencia (`secrets.valueFrom`) y ECS la inyecta al arrancar:
no aparece en el código, en el estado de Terraform ni en la imagen.

Rotar: Secrets Manager rota la contraseña → `aws ecs update-service --force-new-deployment`.

## Salidas

`app_url`, `alb_dns_name`, `ecr_repository_urls`, `ecs_cluster_name`, `ecs_service_names`,
`log_groups`, `db_endpoint`, `db_secret_arn`.

## Mejoras pendientes

- VPC endpoints (ECR, Secrets Manager, Logs) para quitar la salida por NAT.
- Llaves KMS propias para logs, ECR y Performance Insights (hallazgos LOW de Trivy).
- Usuario de base de datos propio para la app, distinto del administrador.
- Despliegue del pipeline a ECR con OIDC (sin llaves de AWS en GitHub).
