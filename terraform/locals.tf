locals {
  # Los dos componentes de la aplicación. Todo lo que depende de ellos
  # (repositorios ECR, target groups, tareas y servicios ECS) se crea con for_each.
  servicios = {
    frontend = {
      corto  = "front"
      puerto = 80
      salud  = "/health"
    }
    backend = {
      corto  = "back"
      puerto = 8000
      salud  = "/api/health"
    }
  }
}
