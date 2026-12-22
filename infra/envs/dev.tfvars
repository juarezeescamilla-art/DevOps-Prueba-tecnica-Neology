environment = "dev"
region      = "us-east-1"
image_tag   = "sha-0000000" # lo reemplaza el pipeline

single_nat_gateway     = true
backend_desired_count  = 1
frontend_desired_count = 1

db_instance_class        = "db.t4g.micro"
db_multi_az              = false
db_backup_retention_days = 7
db_deletion_protection   = false

log_retention_days = 14
