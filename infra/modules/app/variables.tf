variable "name" {
  type = string
}

variable "region" {
  type = string
}

variable "vpc_id" {
  type = string
}

variable "public_subnet_ids" {
  type = list(string)
}

variable "app_subnet_ids" {
  type = list(string)
}

variable "alb_sg_id" {
  type = string
}

variable "app_sg_id" {
  type = string
}

variable "acm_certificate_arn" {
  type = string
}

variable "log_retention_days" {
  type = number
}

variable "image_tag" {
  type = string
}

variable "backend_desired_count" {
  type = number
}

variable "frontend_desired_count" {
  type = number
}

variable "backend_cpu" {
  type = number
}

variable "backend_memory" {
  type = number
}

variable "db_pool_max" {
  type = number
}

variable "db_url" {
  type = string
}

variable "db_secret_arn" {
  type = string
}
