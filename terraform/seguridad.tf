# ---------------------------------------------------------------------------
# Seguridad
#   - ALB: acepta HTTP (80) desde internet.
#   - Tareas ECS: solo aceptan tráfico que venga del ALB (no se puede entrar directo).
#   - Rol de ejecución de ECS: solo lo necesario para descargar de ECR y escribir logs.
# ---------------------------------------------------------------------------
resource "aws_security_group" "alb" {
  name        = "${var.proyecto}-alb-sg"
  description = "Trafico HTTP publico hacia el balanceador"
  vpc_id      = aws_vpc.principal.id

  ingress {
    description = "HTTP desde internet"
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    description = "Salida hacia las tareas"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = { Name = "${var.proyecto}-alb-sg" }
}

resource "aws_security_group" "tareas" {
  name        = "${var.proyecto}-tareas-sg"
  description = "Tareas ECS: solo reciben trafico del ALB"
  vpc_id      = aws_vpc.principal.id

  dynamic "ingress" {
    for_each = local.servicios
    content {
      description     = "Desde el ALB hacia ${ingress.key}"
      from_port       = ingress.value.puerto
      to_port         = ingress.value.puerto
      protocol        = "tcp"
      security_groups = [aws_security_group.alb.id]
    }
  }

  egress {
    description = "Salida para descargar imagenes de ECR y enviar logs"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = { Name = "${var.proyecto}-tareas-sg" }
}

data "aws_iam_policy_document" "asumir_ecs" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["ecs-tasks.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "ejecucion_ecs" {
  name               = "${var.proyecto}-ecs-ejecucion"
  assume_role_policy = data.aws_iam_policy_document.asumir_ecs.json
}

# Política administrada por AWS: descargar imágenes de ECR y escribir en CloudWatch Logs.
resource "aws_iam_role_policy_attachment" "ejecucion_ecs" {
  role       = aws_iam_role.ejecucion_ecs.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AmazonECSTaskExecutionRolePolicy"
}
