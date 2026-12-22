# Plan con un provider simulado: valida la lógica sin cuenta de AWS.
#   terraform init -backend=false && terraform test

mock_provider "aws" {
  mock_data "aws_availability_zones" {
    defaults = { names = ["us-east-1a", "us-east-1b", "us-east-1c"] }
  }
  mock_data "aws_iam_policy_document" {
    defaults = { json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}" }
  }
}

run "dev" {
  command = plan
  variables {
    environment            = "dev"
    image_tag              = "sha-0000000"
    single_nat_gateway     = true
    db_multi_az            = false
    db_deletion_protection = false
  }

  assert {
    condition     = length(module.network.app_subnet_ids) == 2
    error_message = "Debe haber una subred de app por zona."
  }
  assert {
    condition     = length(module.app.service_names) == 2
    error_message = "Deben existir los servicios backend y frontend."
  }
}

run "prod" {
  command = plan
  variables {
    environment           = "prod"
    image_tag             = "1.0.0"
    single_nat_gateway    = false
    db_multi_az           = true
    acm_certificate_arn   = "arn:aws:acm:us-east-1:111111111111:certificate/prueba"
    backend_desired_count = 2
  }

  assert {
    condition     = startswith(output.app_url, "https://")
    error_message = "Con certificado la app debe servirse por HTTPS."
  }
}

run "ambiente_invalido" {
  command = plan
  variables {
    environment = "qa"
    image_tag   = "sha-0000000"
  }
  expect_failures = [var.environment]
}
