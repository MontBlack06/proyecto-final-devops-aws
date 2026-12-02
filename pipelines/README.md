# Pipelines (GitHub Actions)

GitHub solo ejecuta los workflows que están en `.github/workflows/`. Esta carpeta contiene una
**copia** de esas definiciones (`github-actions/`) y los **scripts** que usan los pipelines 2 y 3.

| Pipeline | Definición | Script |
|----------|------------|--------|
| 1 - Infraestructura | `github-actions/1-infraestructura.yml` | (Terraform directo) |
| 2 - Construcción y publicación | `github-actions/2-construir-publicar.yml` | `scripts/construir_publicar.sh` |
| 3 - Despliegue | `github-actions/3-desplegar.yml` | `scripts/desplegar.sh` |

## Encadenamiento

```
Pipeline 1 (apply) ──éxito──▶ Pipeline 2 ──éxito──▶ Pipeline 3
                                  ▲
        push a aplicacion/** ─────┘
```

- Cambiar la infraestructura y aplicarla reconstruye y despliega la aplicación.
- Cambiar solo la aplicación ejecuta los pipelines 2 y 3, sin tocar la infraestructura.

## Variables del repositorio (no son secretos)

| Variable | Ejemplo |
|----------|---------|
| `AWS_ROLE_ARN` | `arn:aws:iam::123456789012:role/github-actions-devops-final` |
| `TF_STATE_BUCKET` | `devops-final-tfstate-123456789012` |

Las credenciales de AWS son temporales y se obtienen por OIDC en cada ejecución.

## Ejecutar los scripts a mano (opcional)

```bash
# Construir y publicar (requiere docker login a ECR)
bash pipelines/scripts/construir_publicar.sh backend abc1234
bash pipelines/scripts/construir_publicar.sh frontend abc1234

# Desplegar esa versión
bash pipelines/scripts/desplegar.sh abc1234
```
