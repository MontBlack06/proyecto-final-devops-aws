# ---------------------------------------------------------------------------
# Repositorios ECR: uno para el frontend y otro para el backend.
# Escaneo de vulnerabilidades al subir cada imagen y limpieza automática.
# ---------------------------------------------------------------------------
resource "aws_ecr_repository" "app" {
  for_each = local.servicios

  name                 = "${var.proyecto}-${each.key}"
  image_tag_mutability = "MUTABLE" # la etiqueta "latest" se mueve; las etiquetas por commit no se reutilizan
  force_delete         = true      # permite "terraform destroy" aunque tenga imágenes

  image_scanning_configuration {
    scan_on_push = true
  }

  encryption_configuration {
    encryption_type = "AES256"
  }
}

# Conserva solo las 10 imágenes más recientes para no acumular costo.
resource "aws_ecr_lifecycle_policy" "app" {
  for_each   = aws_ecr_repository.app
  repository = each.value.name

  policy = jsonencode({
    rules = [{
      rulePriority = 1
      description  = "Conservar las 10 imagenes mas recientes"
      selection = {
        tagStatus   = "any"
        countType   = "imageCountMoreThan"
        countNumber = 10
      }
      action = { type = "expire" }
    }]
  })
}
