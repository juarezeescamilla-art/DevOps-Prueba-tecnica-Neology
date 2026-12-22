locals {
  name = "${var.project}-${var.environment}"
  azs  = slice(data.aws_availability_zones.available.names, 0, var.az_count)
}

module "network" {
  source = "./modules/network"

  name               = local.name
  cidr               = var.vpc_cidr
  azs                = local.azs
  single_nat_gateway = var.single_nat_gateway
  log_retention_days = var.log_retention_days
}

module "security" {
  source = "./modules/security"

  name     = local.name
  vpc_id   = module.network.vpc_id
  vpc_cidr = var.vpc_cidr
}

module "database" {
  source = "./modules/database"

  name                  = local.name
  subnet_ids            = module.network.db_subnet_ids
  security_group_id     = module.security.db_sg_id
  instance_class        = var.db_instance_class
  allocated_storage     = var.db_allocated_storage
  multi_az              = var.db_multi_az
  backup_retention_days = var.db_backup_retention_days
  deletion_protection   = var.db_deletion_protection
}

module "app" {
  source = "./modules/app"

  name                = local.name
  region              = var.region
  vpc_id              = module.network.vpc_id
  public_subnet_ids   = module.network.public_subnet_ids
  app_subnet_ids      = module.network.app_subnet_ids
  alb_sg_id           = module.security.alb_sg_id
  app_sg_id           = module.security.app_sg_id
  acm_certificate_arn = var.acm_certificate_arn
  log_retention_days  = var.log_retention_days

  image_tag              = var.image_tag
  backend_desired_count  = var.backend_desired_count
  frontend_desired_count = var.frontend_desired_count
  backend_cpu            = var.backend_cpu
  backend_memory         = var.backend_memory
  db_pool_max            = var.db_pool_max

  db_url        = "jdbc:postgresql://${module.database.endpoint}/${module.database.db_name}?sslmode=require"
  db_secret_arn = module.database.master_secret_arn
}
