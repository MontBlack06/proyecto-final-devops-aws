#!/usr/bin/env bash
# =============================================================================
#  Preparación inicial (se ejecuta UNA sola vez, en AWS CloudShell)
#
#  Crea lo mínimo para que GitHub Actions pueda trabajar en AWS SIN claves:
#    1. Bucket S3 para el estado de Terraform (versionado y cifrado).
#    2. Proveedor OIDC de GitHub en IAM.
#    3. Rol IAM que solo puede asumir ESTE repositorio de GitHub.
#
#  Uso:   bash bootstrap.sh USUARIO/REPOSITORIO
#  Ej.:   bash bootstrap.sh josemontenegro/proyecto-final-devops-aws
# =============================================================================
set -euo pipefail

REPO="${1:-}"
if [[ ! "$REPO" =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$ ]]; then
  echo "Uso: bash bootstrap.sh USUARIO/REPOSITORIO"
  echo "Ejemplo: bash bootstrap.sh josemontenegro/proyecto-final-devops-aws"
  exit 1
fi

REGION="us-east-1"
PROYECTO="devops-final"
CUENTA="$(aws sts get-caller-identity --query Account --output text)"
BUCKET="${PROYECTO}-tfstate-${CUENTA}"
ROL="github-actions-${PROYECTO}"   # nombre fuera del patron devops-final-* para que no pueda modificarse a si mismo
OIDC_URL="token.actions.githubusercontent.com"
OIDC_ARN="arn:aws:iam::${CUENTA}:oidc-provider/${OIDC_URL}"

echo "Cuenta: $CUENTA | Region: $REGION | Repositorio: $REPO"
echo

# ---------------------------------------------------------------------------
# 1. Bucket para el estado de Terraform
# ---------------------------------------------------------------------------
if aws s3api head-bucket --bucket "$BUCKET" 2>/dev/null; then
  echo "[ok] Bucket de estado $BUCKET ya existe"
else
  aws s3api create-bucket --bucket "$BUCKET" --region "$REGION" >/dev/null
  echo "[+] Bucket de estado $BUCKET creado"
fi
aws s3api put-bucket-versioning --bucket "$BUCKET" --versioning-configuration Status=Enabled
aws s3api put-bucket-encryption --bucket "$BUCKET" --server-side-encryption-configuration \
  '{"Rules":[{"ApplyServerSideEncryptionByDefault":{"SSEAlgorithm":"AES256"}}]}'
aws s3api put-public-access-block --bucket "$BUCKET" --public-access-block-configuration \
  BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true
echo "    Versionado, cifrado y bloqueo de acceso publico activados"

# ---------------------------------------------------------------------------
# 2. Proveedor OIDC de GitHub (permite que GitHub Actions se autentique sin claves)
# ---------------------------------------------------------------------------
if aws iam get-open-id-connect-provider --open-id-connect-provider-arn "$OIDC_ARN" >/dev/null 2>&1; then
  echo "[ok] Proveedor OIDC de GitHub ya existe"
else
  aws iam create-open-id-connect-provider --url "https://${OIDC_URL}" \
    --client-id-list sts.amazonaws.com \
    --thumbprint-list 6938fd4d98bab03faadb97b34396831e3780aea1 >/dev/null
  echo "[+] Proveedor OIDC de GitHub creado"
fi

# ---------------------------------------------------------------------------
# 3. Rol para GitHub Actions
#    Confianza: solo el repositorio indicado puede asumirlo.
#    Permisos: solo los servicios que usa el proyecto.
# ---------------------------------------------------------------------------
cat > confianza-github.json <<EOF
{
  "Version": "2012-10-17",
  "Statement": [{
    "Effect": "Allow",
    "Principal": { "Federated": "${OIDC_ARN}" },
    "Action": "sts:AssumeRoleWithWebIdentity",
    "Condition": {
      "StringEquals": { "${OIDC_URL}:aud": "sts.amazonaws.com" },
      "StringLike":   { "${OIDC_URL}:sub": "repo:${REPO}:*" }
    }
  }]
}
EOF

cat > permisos-github.json <<EOF
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Sid": "ServiciosDelProyecto",
      "Effect": "Allow",
      "Action": ["ec2:*", "elasticloadbalancing:*", "ecs:*", "ecr:*", "logs:*"],
      "Resource": "*",
      "Condition": { "StringEquals": { "aws:RequestedRegion": "${REGION}" } }
    },
    {
      "Sid": "TokenECR",
      "Effect": "Allow",
      "Action": "ecr:GetAuthorizationToken",
      "Resource": "*"
    },
    {
      "Sid": "SoloRolesDelProyecto",
      "Effect": "Allow",
      "Action": "iam:*",
      "Resource": "arn:aws:iam::${CUENTA}:role/${PROYECTO}-*"
    },
    {
      "Sid": "RolesVinculadosDeServicio",
      "Effect": "Allow",
      "Action": "iam:CreateServiceLinkedRole",
      "Resource": "*",
      "Condition": { "StringLike": { "iam:AWSServiceName": ["ecs.amazonaws.com", "elasticloadbalancing.amazonaws.com"] } }
    },
    {
      "Sid": "EstadoTerraform",
      "Effect": "Allow",
      "Action": ["s3:ListBucket", "s3:GetObject", "s3:PutObject", "s3:DeleteObject"],
      "Resource": ["arn:aws:s3:::${BUCKET}", "arn:aws:s3:::${BUCKET}/*"]
    },
    {
      "Sid": "Identidad",
      "Effect": "Allow",
      "Action": "sts:GetCallerIdentity",
      "Resource": "*"
    }
  ]
}
EOF

if aws iam get-role --role-name "$ROL" >/dev/null 2>&1; then
  aws iam update-assume-role-policy --role-name "$ROL" --policy-document file://confianza-github.json
  echo "[ok] Rol $ROL ya existia: confianza actualizada"
else
  aws iam create-role --role-name "$ROL" --assume-role-policy-document file://confianza-github.json \
    --description "Rol que asume GitHub Actions (OIDC) para los pipelines del proyecto" >/dev/null
  echo "[+] Rol $ROL creado"
fi
aws iam put-role-policy --role-name "$ROL" --policy-name permisos-pipelines \
  --policy-document file://permisos-github.json
echo "[+] Permisos del rol aplicados"

ROL_ARN="$(aws iam get-role --role-name "$ROL" --query Role.Arn --output text)"

echo
echo "=============================================================================="
echo " LISTO. Copie estos dos valores en GitHub:"
echo "   Repositorio > Settings > Secrets and variables > Actions > pestaña Variables"
echo "   > New repository variable"
echo
echo "   Nombre: AWS_ROLE_ARN       Valor: ${ROL_ARN}"
echo "   Nombre: TF_STATE_BUCKET    Valor: ${BUCKET}"
echo
echo " (No son secretos: no contienen claves. GitHub obtiene credenciales temporales"
echo "  en cada ejecucion mediante OIDC.)"
echo "=============================================================================="
