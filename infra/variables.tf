variable "project" {
  description = "Prefijo de nombres de recursos."
  type        = string
  default     = "parking"
}

variable "environment" {
  description = "Ambiente: dev o prod."
  type        = string

  validation {
    condition     = contains(["dev", "prod"], var.environment)
    error_message = "environment debe ser dev o prod."
  }
}

variable "region" {
  description = "Región de AWS."
  type        = string
  default     = "us-east-1"
}

# --- Red ---

variable "vpc_cidr" {
  description = "Rango de la VPC."
  type        = string
  default     = "10.20.0.0/16"
}

variable "az_count" {
  description = "Zonas de disponibilidad a usar."
  type        = number
  default     = 2
}

variable "single_nat_gateway" {
  description = "Un solo NAT (más barato) o uno por zona (alta disponibilidad)."
  type        = bool
  default     = true
}

# --- Aplicación ---

variable "image_tag" {
  description = "Etiqueta de imagen a desplegar (sha-<commit> o semver)."
  type        = string
}

variable "backend_desired_count" {
  description = "Réplicas del backend."
  type        = number
  default     = 1
}

variable "frontend_desired_count" {
  description = "Réplicas del frontend."
  type        = number
  default     = 1
}

variable "backend_cpu" {
  description = "CPU del backend (unidades ECS: 1024 = 1 vCPU)."
  type        = number
  default     = 512
}

variable "backend_memory" {
  description = "Memoria del backend en MiB."
  type        = number
  default     = 1024
}

variable "db_pool_max" {
  description = "Conexiones máximas del pool Hikari por réplica."
  type        = number
  default     = 10
}

variable "acm_certificate_arn" {
  description = "Certificado TLS para el ALB. Vacío = solo HTTP (no usar en prod)."
  type        = string
  default     = ""
}

variable "log_retention_days" {
  description = "Retención de logs en CloudWatch."
  type        = number
  default     = 30
}

# --- Base de datos ---

variable "db_instance_class" {
  description = "Tamaño de la instancia RDS."
  type        = string
  default     = "db.t4g.micro"
}

variable "db_allocated_storage" {
  description = "Almacenamiento inicial en GB."
  type        = number
  default     = 20
}

variable "db_multi_az" {
  description = "Réplica en otra zona con failover automático."
  type        = bool
  default     = false
}

variable "db_backup_retention_days" {
  description = "Días de respaldos automáticos (habilita PITR)."
  type        = number
  default     = 7
}

variable "db_deletion_protection" {
  description = "Impide borrar la base por error."
  type        = bool
  default     = true
}
