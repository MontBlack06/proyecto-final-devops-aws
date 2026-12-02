# Proyecto Final: Tres pipelines DevOps en AWS

**Universidad Tecnológica de Panamá** · Facultad de Ingeniería de Sistemas Computacionales
Curso: Tópicos Especiales I · Grupo 1SF242 · Profesor: José Grimaldo

**Integrantes:** Belton, Marcial · Montenegro, José · Young, Jaime

Aplicación web **Gestor de Tareas** (frontend + backend comunicados por API REST) desplegada en
**Amazon ECS Fargate**, con tres pipelines de **GitHub Actions**:

| # | Pipeline | Qué hace | Herramientas |
|---|----------|----------|--------------|
| 1 | Infraestructura | Crea la red, seguridad, ECR, ECS y balanceador | Terraform |
| 2 | Construcción y publicación | Pruebas, imágenes Docker, publicación en ECR | Node.js, Docker, ECR |
| 3 | Despliegue | Actualiza ECS con las nuevas imágenes y verifica | AWS CLI, ECS |

---

## Arquitectura

```mermaid
flowchart TB
    dev([Desarrollador]) -->|git push| gh[Repositorio GitHub]
    gh --> p1

    subgraph GA[GitHub Actions]
        direction LR
        p1[Pipeline 1<br/>Terraform] -->|apply exitoso| p2[Pipeline 2<br/>Pruebas, build y push]
        p2 -->|éxito| p3[Pipeline 3<br/>Deploy y verificación]
    end

    subgraph AWS[AWS · us-east-1]
        direction LR
        iam[IAM Role<br/>vía OIDC, sin claves]
        s3[(S3<br/>estado Terraform)]
        ecr[(ECR<br/>frontend / backend)]
        subgraph VPC[VPC 10.20.0.0/16 · 2 subredes públicas]
            alb[Application<br/>Load Balancer]
            subgraph ECS[ECS Fargate]
                fe[Servicio frontend<br/>nginx :80]
                be[Servicio backend<br/>Node.js :8000]
            end
        end
        cw[CloudWatch Logs]
    end

    GA -.->|credenciales temporales| iam
    p1 -->|crea / actualiza| VPC
    p1 --- s3
    p2 -->|docker push| ecr
    p3 -->|nueva task definition| ECS
    ecr -->|pull| ECS
    usuario([Usuario]) -->|HTTP| alb
    alb -->|/*| fe
    alb -->|/api/*| be
    ECS --> cw
```

**Flujo de una petición:** el usuario entra por el **Application Load Balancer**. Las rutas `/api/*`
van al servicio **backend** y todo lo demás al **frontend**. Como los dos comparten el mismo dominio,
el frontend llama a la API con rutas relativas y no se necesita CORS.

### Decisiones de arquitectura

| Decisión | Motivo |
|----------|--------|
| **ECS Fargate** | No hay servidores que administrar ni parchear; se paga por tarea en ejecución. |
| **Un ALB con reglas por ruta** | Un solo punto de entrada para frontend y backend; health checks por servicio. |
| **Subredes públicas sin NAT Gateway** | Ahorra unos 32 USD/mes. Las tareas tienen IP pública solo para descargar de ECR; su security group **solo acepta tráfico del ALB**. |
| **Estado de Terraform en S3** | Versionado, cifrado y con bloqueo nativo (`use_lockfile`) para que dos ejecuciones no choquen. |
| **Etiqueta de imagen = commit** | Cada versión desplegada se puede rastrear hasta su código y se puede volver a cualquier versión anterior. |
| **Terraform no controla la versión desplegada** | Terraform crea los servicios con 0 tareas e ignora `task_definition`/`desired_count`; el Pipeline 3 se encarga de las versiones. Así un `apply` de infraestructura no deshace un despliegue. |
| **GitHub Actions** | Gratis, integrado al repositorio y con autenticación OIDC hacia AWS (sin claves). |
| **Imágenes base desde ECR Public** | Evita los límites de descarga anónima de Docker Hub en los runners de GitHub. |

---

## Estructura del repositorio

```
.
├── terraform/                  # Pipeline 1: infraestructura como código
│   ├── versions.tf             # Terraform, proveedor AWS y backend S3
│   ├── variables.tf            # Variables (región, prefijo, CPU, memoria)
│   ├── locals.tf               # Definición de los dos servicios
│   ├── red.tf                  # VPC, subredes, internet gateway, rutas
│   ├── seguridad.tf            # Security groups y rol de ejecución de ECS
│   ├── ecr.tf                  # Repositorios ECR con escaneo y limpieza
│   ├── alb.tf                  # Balanceador, target groups y reglas
│   ├── ecs.tf                  # Clúster, logs, task definitions y servicios
│   ├── outputs.tf              # URL de la app, repositorios, servicios
│   ├── terraform.tfvars.example
│   └── README.md               # Cómo ejecutar Terraform
├── aplicacion/
│   ├── backend/                # API REST en Node.js + Express (con pruebas)
│   │   ├── src/  test/  package.json  Dockerfile
│   └── frontend/               # HTML/CSS/JS servido por nginx
│       ├── public/  nginx.conf  Dockerfile
├── pipelines/
│   ├── github-actions/         # Copia de las definiciones de los 3 pipelines
│   ├── scripts/                # Scripts que ejecutan los pipelines 2 y 3
│   └── README.md
├── .github/workflows/          # Definiciones activas (GitHub las lee de aquí)
├── bootstrap/bootstrap.sh      # Preparación inicial de AWS (una sola vez)
└── README.md
```

---

## Los tres pipelines

### Pipeline 1: Infraestructura (Terraform)
Archivo: `.github/workflows/1-infraestructura.yml`

- **Disparo:** manual (*Run workflow* → `plan`, `apply` o `destroy`). Un `push` que cambie `terraform/**` ejecuta solo `plan`.
- **Pasos:** credenciales OIDC → `terraform fmt` → `init` (estado en S3) → `validate` → `plan` → `apply`.
- **Crea:** VPC, 2 subredes públicas, internet gateway, tablas de rutas, 2 security groups, rol IAM de ejecución, 2 repositorios ECR, clúster ECS, 2 task definitions, 2 servicios Fargate, ALB, 2 target groups, regla `/api/*` y 2 grupos de logs.
- Al terminar un `apply` exitoso **dispara automáticamente el Pipeline 2**.

### Pipeline 2: Construcción y publicación en ECR
Archivo: `.github/workflows/2-construir-publicar.yml` · Script: `pipelines/scripts/construir_publicar.sh`

- **Disparo:** `push` que cambie `aplicacion/**`, después del Pipeline 1, o manual.
- **Job "Pruebas y preparación":** instala dependencias del backend y ejecuta **6 pruebas automáticas** de la API; revisa los archivos del frontend.
- **Job "Construir y publicar"** (en paralelo para frontend y backend): genera `version.json`, construye la imagen Docker, la etiqueta con el **commit** y con `latest`, la publica en ECR y muestra el resultado del **escaneo de vulnerabilidades**.
- Si termina bien **dispara automáticamente el Pipeline 3**.

### Pipeline 3: Despliegue en ECS
Archivo: `.github/workflows/3-desplegar.yml` · Script: `pipelines/scripts/desplegar.sh`

- **Disparo:** al terminar bien el Pipeline 2, o manual (permite indicar una etiqueta anterior para volver a una versión previa).
- **Pasos:** verifica que la imagen exista en ECR → registra una nueva **task definition** con esa imagen → actualiza los servicios → espera a que ECS quede estable → confirma que no hubo rollback → **prueba de humo** (`/api/health`, `/version.json` y `/` deben responder con la versión nueva).

---

## Manejo de credenciales

- **Ninguna clave de acceso en el repositorio ni en GitHub.** GitHub Actions se autentica con **OIDC**: en cada ejecución obtiene credenciales temporales (1 hora) asumiendo un rol IAM.
- La **política de confianza** del rol solo acepta tokens de **este repositorio** (`repo:USUARIO/REPO:*`).
- El rol solo tiene permisos sobre los servicios del proyecto (EC2/VPC, ELB, ECS, ECR, Logs), restringidos a `us-east-1`; en IAM solo puede gestionar roles con prefijo `devops-final-`, y en S3 solo el bucket del estado.
- En GitHub solo se guardan dos **variables** que no son secretas: el ARN del rol y el nombre del bucket de estado.
- Las tareas de ECS usan un **rol de ejecución** con la política administrada `AmazonECSTaskExecutionRolePolicy` (descargar de ECR y escribir logs).
- `.gitignore` excluye `*.tfstate`, `terraform.tfvars`, `.env` y llaves.

## Manejo de errores

| Situación | Qué pasa |
|-----------|----------|
| Faltan las variables de GitHub | Los jobs se omiten; no se ejecuta nada contra AWS. |
| Terraform con error de sintaxis o configuración | `validate` o `plan` fallan y no se aplica nada. |
| Dos ejecuciones de Terraform a la vez | `concurrency` en GitHub y el bloqueo del estado en S3 lo impiden. |
| Falla una prueba del backend | El Pipeline 2 se detiene y **no se publica ninguna imagen**. |
| No existe el repositorio ECR | El Pipeline 2 falla con un mensaje claro: ejecutar primero el Pipeline 1. |
| La imagen a desplegar no existe | El Pipeline 3 se detiene antes de tocar ECS. |
| La nueva versión no arranca o no pasa el health check | El **circuit breaker de ECS** vuelve solo a la versión anterior y el Pipeline 3 marca el error. |
| La app no responde tras el despliegue | La prueba de humo falla y el pipeline queda en rojo. |
| Error interno o JSON inválido en la API | El backend responde 400/500 con un mensaje limpio, sin mostrar trazas. |
| Volver a una versión anterior | Ejecutar el Pipeline 3 manualmente con la etiqueta (commit) deseada. |

Los registros de cada contenedor quedan en **CloudWatch Logs** (`/ecs/devops-final/frontend` y `/ecs/devops-final/backend`).

---

## Requisitos

- Cuenta de AWS con permisos de administrador (solo para el paso inicial).
- Repositorio en GitHub con este código (rama `main`).
- No hace falta instalar nada en la computadora: el paso inicial se hace en **AWS CloudShell** y todo lo demás en **GitHub Actions**.

## Pasos para reproducir

1. **Subir el código** a un repositorio de GitHub (rama `main`).
2. **Preparación inicial en AWS** (una sola vez). En AWS CloudShell, región `us-east-1`:
   ```bash
   bash bootstrap/bootstrap.sh USUARIO/REPOSITORIO
   ```
   Crea el bucket del estado de Terraform, el proveedor OIDC de GitHub y el rol para los pipelines.
3. **Configurar GitHub:** *Settings → Secrets and variables → Actions → Variables* y crear:
   - `AWS_ROLE_ARN` = ARN que mostró el script
   - `TF_STATE_BUCKET` = nombre del bucket que mostró el script
4. **Ejecutar el Pipeline 1:** *Actions → Pipeline 1 - Infraestructura → Run workflow →* `apply`.
   Al terminar se ejecutan solos el Pipeline 2 y el Pipeline 3 (unos 8 a 10 minutos en total).
5. **Abrir la aplicación** con la URL que aparece en el resumen del Pipeline 1 o del Pipeline 3.
6. **Probar el flujo completo:** cambiar algo en `aplicacion/` y hacer *commit* en `main`; los pipelines 2 y 3 se ejecutan solos y la página muestra la nueva versión.

### Eliminar todo
*Actions → Pipeline 1 → Run workflow →* `destroy`. Después, si se desea, borrar en AWS el bucket
`devops-final-tfstate-<cuenta>` y el rol `github-actions-devops-final`.

**Costo aproximado mientras está encendido:** ALB (~0.03 USD/h) + 2 tareas Fargate de 0.25 vCPU (~0.02 USD/h) + IPs públicas (~0.02 USD/h): menos de 2 USD por día.

---

## Evidencia de la demo

- URL de la aplicación: `http://________________________.us-east-1.elb.amazonaws.com`
- Ejecuciones de los pipelines: pestaña **Actions** del repositorio.
