output "app_url" {
  value = local.app_url
}

output "alb_dns_name" {
  value = aws_lb.this.dns_name
}

output "ecr_repository_urls" {
  value = { for k, r in aws_ecr_repository.this : k => r.repository_url }
}

output "cluster_name" {
  value = aws_ecs_cluster.this.name
}

output "service_names" {
  value = [for s in aws_ecs_service.this : s.name]
}

output "log_groups" {
  value = { for k, g in aws_cloudwatch_log_group.this : k => g.name }
}
