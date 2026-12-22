environment = "prod"
region      = "us-east-1"
image_tag   = "1.0.0" # en prod se despliegan versiones semver

single_nat_gateway     = false # un NAT por zona
backend_desired_count  = 2
frontend_desired_count = 2
backend_cpu            = 1024
backend_memory         = 2048

# 2 réplicas x 10 conexiones = 20, muy por debajo de max_connections.
db_pool_max = 10

db_instance_class        = "db.t4g.medium"
db_allocated_storage     = 50
db_multi_az              = true
db_backup_retention_days = 14
db_deletion_protection   = true

acm_certificate_arn = "arn:aws:acm:us-east-1:111111111111:certificate/reemplazar"
log_retention_days  = 90
