output "url_aplicacion" {
  description = "Dirección pública de la aplicación"
  value       = "http://${aws_lb.principal.dns_name}"
}

output "cluster_ecs" {
  description = "Nombre del clúster ECS"
  value       = aws_ecs_cluster.principal.name
}

output "servicios_ecs" {
  description = "Servicios ECS por componente"
  value       = { for k, s in aws_ecs_service.app : k => s.name }
}

output "repositorios_ecr" {
  description = "URL de cada repositorio ECR"
  value       = { for k, r in aws_ecr_repository.app : k => r.repository_url }
}
