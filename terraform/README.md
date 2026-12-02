# Terraform: infraestructura del proyecto

Lo normal es ejecutarlo desde el **Pipeline 1** de GitHub Actions. Estas instrucciones son para
ejecutarlo a mano (por ejemplo, desde AWS CloudShell).

## Recursos que crea

| Archivo | Recursos |
|---------|----------|
| `red.tf` | VPC, 2 subredes públicas en zonas distintas, internet gateway, tabla de rutas |
| `seguridad.tf` | Security group del ALB (HTTP público), security group de las tareas (solo desde el ALB), rol de ejecución de ECS |
| `ecr.tf` | Repositorios `devops-final-frontend` y `devops-final-backend` con escaneo al subir y política de limpieza |
| `alb.tf` | Application Load Balancer, target groups (frontend :80, backend :8000), listener HTTP y regla `/api/*` |
| `ecs.tf` | Clúster, grupos de logs, task definitions y servicios Fargate con circuit breaker |
| `outputs.tf` | URL de la aplicación, clúster, servicios y repositorios |

## Ejecución manual

Requiere Terraform 1.10 o superior y el bucket de estado creado por `bootstrap/bootstrap.sh`.

```bash
cd terraform

# (Opcional) cambiar valores por defecto
cp terraform.tfvars.example terraform.tfvars

terraform init \
  -backend-config="bucket=devops-final-tfstate-<ID_DE_CUENTA>" \
  -backend-config="key=proyecto-final/terraform.tfstate" \
  -backend-config="region=us-east-1" \
  -backend-config="encrypt=true" \
  -backend-config="use_lockfile=true"

terraform validate
terraform plan -out=tfplan
terraform apply tfplan

# Para eliminar todo
terraform destroy
```

## Variables

| Variable | Valor por defecto | Descripción |
|----------|-------------------|-------------|
| `region` | `us-east-1` | Región de AWS |
| `proyecto` | `devops-final` | Prefijo de todos los recursos (los scripts de los pipelines usan este mismo valor) |
| `vpc_cidr` | `10.20.0.0/16` | Rango de la VPC |
| `cpu` | `256` | CPU por tarea (0.25 vCPU) |
| `memoria` | `512` | Memoria por tarea en MiB |

> Los servicios ECS se crean con **0 tareas**. El Pipeline 3 los sube a 1 cuando ya existen imágenes en ECR.
