output "app_url" {
  description = "URL pública de la aplicación."
  value       = module.app.app_url
}

output "alb_dns_name" {
  description = "DNS del balanceador (para el registro CNAME)."
  value       = module.app.alb_dns_name
}

output "ecr_repository_urls" {
  description = "Repositorios donde el pipeline publica las imágenes."
  value       = module.app.ecr_repository_urls
}

output "ecs_cluster_name" {
  description = "Clúster ECS (para despliegue y rollback)."
  value       = module.app.cluster_name
}

output "ecs_service_names" {
  description = "Servicios ECS."
  value       = module.app.service_names
}

output "log_groups" {
  description = "Grupos de logs en CloudWatch."
  value       = module.app.log_groups
}

output "db_endpoint" {
  description = "Endpoint privado de PostgreSQL."
  value       = module.database.endpoint
}

output "db_secret_arn" {
  description = "Secreto con las credenciales de la base (gestionado por RDS)."
  value       = module.database.master_secret_arn
}
