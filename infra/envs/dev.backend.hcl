# terraform init -backend-config=envs/dev.backend.hcl
bucket       = "parking-terraform-state-111111111111"
key          = "parking/dev/terraform.tfstate"
region       = "us-east-1"
encrypt      = true
use_lockfile = true # bloqueo nativo en S3
