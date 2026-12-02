# ---------------------------------------------------------------------------
# Application Load Balancer: punto de acceso público de la aplicación.
#   /api/*  -> servicio backend (puerto 8000)
#   todo lo demás -> servicio frontend (puerto 80)
# Así el frontend llama a la API con rutas relativas y no necesita CORS.
# ---------------------------------------------------------------------------
resource "aws_lb" "principal" {
  name               = "${var.proyecto}-alb"
  load_balancer_type = "application"
  internal           = false
  security_groups    = [aws_security_group.alb.id]
  subnets            = aws_subnet.publica[*].id
}

resource "aws_lb_target_group" "app" {
  for_each = local.servicios

  name                 = "${var.proyecto}-${each.value.corto}"
  port                 = each.value.puerto
  protocol             = "HTTP"
  target_type          = "ip" # obligatorio para Fargate (red awsvpc)
  vpc_id               = aws_vpc.principal.id
  deregistration_delay = 15 # despliegues más rápidos

  health_check {
    path                = each.value.salud
    matcher             = "200"
    interval            = 15
    timeout             = 5
    healthy_threshold   = 2
    unhealthy_threshold = 3
  }
}

resource "aws_lb_listener" "http" {
  load_balancer_arn = aws_lb.principal.arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.app["frontend"].arn
  }
}

resource "aws_lb_listener_rule" "api" {
  listener_arn = aws_lb_listener.http.arn
  priority     = 10

  action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.app["backend"].arn
  }

  condition {
    path_pattern {
      values = ["/api/*"]
    }
  }
}
