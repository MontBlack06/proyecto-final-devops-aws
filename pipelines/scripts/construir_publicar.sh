#!/usr/bin/env bash
# =============================================================================
#  Pipeline 2 - Construye la imagen Docker de un componente y la publica en ECR.
#  Uso: construir_publicar.sh <frontend|backend> <etiqueta>
#  Requiere: sesión de AWS activa y "docker login" a ECR (lo hace el workflow).
# =============================================================================
set -euo pipefail

COMPONENTE="${1:?Indique frontend o backend}"
ETIQUETA="${2:?Indique la etiqueta (hash corto del commit)}"
PROYECTO="${PROYECTO:-devops-final}"
REPO="${PROYECTO}-${COMPONENTE}"
DIR="aplicacion/${COMPONENTE}"
RESUMEN="${GITHUB_STEP_SUMMARY:-/dev/null}"

case "$COMPONENTE" in frontend|backend) ;; *) echo "::error::Componente desconocido: $COMPONENTE"; exit 1 ;; esac

# 1. El repositorio ECR debe existir (lo crea el Pipeline 1)
if ! URI="$(aws ecr describe-repositories --repository-names "$REPO" \
             --query 'repositories[0].repositoryUri' --output text 2>/dev/null)"; then
  echo "::error::No existe el repositorio ECR '$REPO'. Ejecute primero el Pipeline 1 con 'apply'."
  exit 1
fi
echo "Repositorio: $URI"

# 2. Preparación del frontend: archivo con la versión que se muestra en la página
if [ "$COMPONENTE" = "frontend" ]; then
  printf '{"version":"%s","fecha":"%s"}\n' "$ETIQUETA" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
    > "$DIR/public/version.json"
  echo "Generado $DIR/public/version.json"
fi

# 3. Construir con dos etiquetas: la del commit (inmutable en la práctica) y "latest"
echo "::group::docker build $COMPONENTE"
docker build --pull \
  --build-arg APP_VERSION="$ETIQUETA" \
  -t "$URI:$ETIQUETA" \
  -t "$URI:latest" \
  "$DIR"
echo "::endgroup::"

# 4. Publicar en ECR
docker push "$URI:$ETIQUETA"
docker push "$URI:latest"
echo "Publicado $URI:$ETIQUETA"

# 5. Resultado del escaneo de vulnerabilidades de ECR (informativo, no detiene el pipeline)
HALLAZGOS="(escaneo en proceso)"
for _ in $(seq 1 12); do
  ESTADO="$(aws ecr describe-image-scan-findings --repository-name "$REPO" \
    --image-id imageTag="$ETIQUETA" --query 'imageScanStatus.status' --output text 2>/dev/null || echo PENDIENTE)"
  if [ "$ESTADO" = "COMPLETE" ]; then
    HALLAZGOS="$(aws ecr describe-image-scan-findings --repository-name "$REPO" \
      --image-id imageTag="$ETIQUETA" \
      --query 'imageScanFindings.findingSeverityCounts' --output json)"
    break
  fi
  sleep 5
done

{
  echo "### Imagen $COMPONENTE publicada"
  echo "| Dato | Valor |"
  echo "|---|---|"
  echo "| Repositorio | \`$URI\` |"
  echo "| Etiquetas | \`$ETIQUETA\`, \`latest\` |"
  echo "| Escaneo ECR | \`$(echo "$HALLAZGOS" | tr -d '\n ')\` |"
} >> "$RESUMEN"
