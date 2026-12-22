# terraform init -backend-config=envs/prod.backend.hcl
bucket       = "parking-terraform-state-111111111111"
key          = "parking/prod/terraform.tfstate"
region       = "us-east-1"
encrypt      = true
use_lockfile = true
