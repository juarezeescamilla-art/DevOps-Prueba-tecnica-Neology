terraform {
  required_version = ">= 1.6"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }

  # Estado remoto en S3 con bloqueo. Se configura por ambiente:
  #   terraform init -backend-config=envs/dev.backend.hcl
  backend "s3" {}
}
