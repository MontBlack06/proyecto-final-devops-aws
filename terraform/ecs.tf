# ---------------------------------------------------------------------------
# Amazon ECS con Fargate (sin servidores que administrar).
#
# Terraform crea el clúster, las definiciones de tarea iniciales y los servicios
# con 0 tareas. El Pipeline 3 es quien registra nuevas revisiones con la imagen
# de cada commit y sube el número de tareas. Por eso se ignoran "task_definition"
# y "desired_count": así Terraform no deshace los despliegues de la aplicación.
# ---------------------------------------------------------------------------
resource "aws_ecs_cluster" "principal" {
  name = "${var.proyecto}-cluster"
}

resource "aws_cloudwatch_log_group" "app" {
  for_each          = local.servicios
  name              = "/ecs/${var.proyecto}/${each.key}"
  retention_in_days = 7
}

resource "aws_ecs_task_definition" "app" {
  for_each = local.servicios

  family                   = "${var.proyecto}-${each.key}"
  requires_compatibilities = ["FARGATE"]
  network_mode             = "awsvpc"
  cpu                      = var.cpu
  memory                   = var.memoria
  execution_role_arn       = aws_iam_role.ejecucion_ecs.arn

  runtime_platform {
    operating_system_family = "LINUX"
    cpu_architecture        = "X86_64"
  }

  container_definitions = jsonencode([{
    name      = each.key
    image     = "${aws_ecr_repository.app[each.key].repository_url}:latest"
    essential = true

    portMappings = [{
      containerPort = each.value.puerto
      protocol      = "tcp"
    }]

    environment = [{ name = "PORT", value = tostring(each.value.puerto) }]

    logConfiguration = {
      logDriver = "awslogs"
      options = {
        "awslogs-group"         = aws_cloudwatch_log_group.app[each.key].name
        "awslogs-region"        = var.region
        "awslogs-stream-prefix" = "ecs"
      }
    }
  }])
}

resource "aws_ecs_service" "app" {
  for_each = local.servicios

  name            = "${var.proyecto}-${each.key}"
  cluster         = aws_ecs_cluster.principal.id
  task_definition = aws_ecs_task_definition.app[each.key].arn
  desired_count   = 0 # el Pipeline 3 lo sube a 1 cuando ya existe la imagen en ECR
  launch_type     = "FARGATE"

  network_configuration {
    subnets          = aws_subnet.publica[*].id
    security_groups  = [aws_security_group.tareas.id]
    assign_public_ip = true
  }

  load_balancer {
    target_group_arn = aws_lb_target_group.app[each.key].arn
    container_name   = each.key
    container_port   = each.value.puerto
  }

  # Despliegue sin caída: primero arranca la tarea nueva y luego se apaga la vieja.
  deployment_minimum_healthy_percent = 100
  deployment_maximum_percent         = 200
  health_check_grace_period_seconds  = 30

  # Si la nueva versión no queda sana, ECS vuelve solo a la versión anterior.
  deployment_circuit_breaker {
    enable   = true
    rollback = true
  }

  lifecycle {
    ignore_changes = [task_definition, desired_count]
  }

  depends_on = [aws_lb_listener.http, aws_lb_listener_rule.api]
}
