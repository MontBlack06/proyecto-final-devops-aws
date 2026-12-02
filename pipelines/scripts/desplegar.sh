#!/usr/bin/env bash
# =============================================================================
#  Pipeline 3 - Despliega una versión (etiqueta de imagen) en ECS Fargate.
#  Uso: desplegar.sh <etiqueta>
#
#  Pasos por cada servicio (backend primero, luego frontend):
#    1. Verifica que la imagen exista en ECR.
#    2. Copia la definición de tarea actual cambiando solo la imagen.
#    3. Registra la nueva revisión y actualiza el servicio.
#  Después espera a que ECS quede estable, confirma que no hubo rollback
#  y hace una prueba de humo contra el balanceador.
# =============================================================================
set -euo pipefail

ETIQUETA="${1:?Indique la etiqueta a desplegar}"
PROYECTO="${PROYECTO:-devops-final}"
CLUSTER="${PROYECTO}-cluster"
TAREAS="${TAREAS_POR_SERVICIO:-1}"
RESUMEN="${GITHUB_STEP_SUMMARY:-/dev/null}"
COMPONENTES=(backend frontend)
declare -A NUEVA_TD

# --- 1 a 3: nuevas revisiones de las definiciones de tarea ------------------
for COMP in "${COMPONENTES[@]}"; do
  REPO="${PROYECTO}-${COMP}"
  SERVICIO="${PROYECTO}-${COMP}"

  if ! aws ecr describe-images --repository-name "$REPO" \
         --image-ids imageTag="$ETIQUETA" >/dev/null 2>&1; then
    if [ "${DISPARO:-}" = "workflow_run" ]; then
      # El Pipeline 2 terminó sin publicar imágenes (por ejemplo, sus pasos se omitieron).
      echo "::notice::No hay imagen '$ETIQUETA' en $REPO; no hay nada nuevo que desplegar."
      echo "No hay imágenes nuevas para desplegar (etiqueta $ETIQUETA)." >> "$RESUMEN"
      exit 0
    fi
    echo "::error::La imagen '$REPO:$ETIQUETA' no existe en ECR. Ejecute primero el Pipeline 2."
    exit 1
  fi

  URI="$(aws ecr describe-repositories --repository-names "$REPO" \
          --query 'repositories[0].repositoryUri' --output text)"
  TD_ACTUAL="$(aws ecs describe-services --cluster "$CLUSTER" --services "$SERVICIO" \
          --query 'services[0].taskDefinition' --output text)"
  if [ -z "$TD_ACTUAL" ] || [ "$TD_ACTUAL" = "None" ]; then
    echo "::error::No existe el servicio $SERVICIO en $CLUSTER. Ejecute primero el Pipeline 1."
    exit 1
  fi

  aws ecs describe-task-definition --task-definition "$TD_ACTUAL" \
    --query taskDefinition --output json > "td-${COMP}.json"

  # Cambia la imagen y la variable APP_VERSION; quita campos que AWS no acepta al registrar.
  jq --arg img "$URI:$ETIQUETA" --arg ver "$ETIQUETA" '
      .containerDefinitions[0].image = $img
    | .containerDefinitions[0].environment =
        (((.containerDefinitions[0].environment // []) | map(select(.name != "APP_VERSION")))
         + [{"name": "APP_VERSION", "value": $ver}])
    | del(.taskDefinitionArn, .revision, .status, .requiresAttributes,
          .compatibilities, .registeredAt, .registeredBy, .deregisteredAt)
  ' "td-${COMP}.json" > "td-${COMP}-nueva.json"

  NUEVA_TD[$COMP]="$(aws ecs register-task-definition \
      --cli-input-json "file://td-${COMP}-nueva.json" \
      --query 'taskDefinition.taskDefinitionArn' --output text)"
  echo "[$COMP] Nueva definición de tarea: ${NUEVA_TD[$COMP]}"

  aws ecs update-service --cluster "$CLUSTER" --service "$SERVICIO" \
    --task-definition "${NUEVA_TD[$COMP]}" --desired-count "$TAREAS" >/dev/null
  echo "[$COMP] Servicio $SERVICIO actualizado"
done

# --- 4: esperar a que ECS termine el despliegue -----------------------------
SERVICIOS=("${PROYECTO}-backend" "${PROYECTO}-frontend")
echo "Esperando a que los servicios queden estables (puede tardar 2-4 minutos)..."
if ! aws ecs wait services-stable --cluster "$CLUSTER" --services "${SERVICIOS[@]}"; then
  echo "::error::Los servicios no quedaron estables a tiempo. Últimos eventos de ECS:"
  aws ecs describe-services --cluster "$CLUSTER" --services "${SERVICIOS[@]}" \
    --query 'services[].events[:5].message' --output text
  exit 1
fi

# --- 5: confirmar que corre la versión nueva (si falló, ECS hizo rollback) ---
for COMP in "${COMPONENTES[@]}"; do
  read -r TD_PRIMARIA ESTADO < <(aws ecs describe-services --cluster "$CLUSTER" \
      --services "${PROYECTO}-${COMP}" \
      --query 'services[0].deployments[?status==`PRIMARY`] | [0].[taskDefinition, rolloutState]' \
      --output text)
  if [ "$TD_PRIMARIA" != "${NUEVA_TD[$COMP]}" ]; then
    echo "::error::[$COMP] La nueva versión falló y ECS volvió automáticamente a la anterior (circuit breaker)."
    exit 1
  fi
  echo "[$COMP] Despliegue $ESTADO"
done

# --- 6: prueba de humo a través del balanceador -----------------------------
DNS="$(aws elbv2 describe-load-balancers --names "${PROYECTO}-alb" \
        --query 'LoadBalancers[0].DNSName' --output text)"
URL="http://${DNS}"
echo "Probando $URL ..."

OK=0
for intento in $(seq 1 20); do
  VER_BACK="$(curl -fsS --max-time 5 "$URL/api/health" 2>/dev/null | jq -r '.version' 2>/dev/null || true)"
  VER_FRONT="$(curl -fsS --max-time 5 "$URL/version.json" 2>/dev/null | jq -r '.version' 2>/dev/null || true)"
  CODIGO="$(curl -s -o /dev/null -w '%{http_code}' --max-time 5 "$URL/" || true)"
  if [ "$VER_BACK" = "$ETIQUETA" ] && [ "$VER_FRONT" = "$ETIQUETA" ] && [ "$CODIGO" = "200" ]; then
    OK=1; break
  fi
  echo "  intento $intento: backend=$VER_BACK frontend=$VER_FRONT http=$CODIGO"
  sleep 6
done

if [ "$OK" != "1" ]; then
  echo "::error::La aplicación no respondió con la versión $ETIQUETA en $URL"
  exit 1
fi

echo "Aplicación operativa en $URL (versión $ETIQUETA)"
{
  echo "## Despliegue completado"
  echo "| Dato | Valor |"
  echo "|---|---|"
  echo "| Versión | \`$ETIQUETA\` |"
  echo "| URL | $URL |"
  echo "| Backend | ${NUEVA_TD[backend]##*/} |"
  echo "| Frontend | ${NUEVA_TD[frontend]##*/} |"
  echo "| Prueba de humo | /api/health, /version.json y / respondieron correctamente |"
} >> "$RESUMEN"
