# Imagen del frontend: archivos estáticos servidos por nginx
FROM public.ecr.aws/docker/library/nginx:1.27-alpine

COPY nginx.conf /etc/nginx/conf.d/default.conf
COPY public/ /usr/share/nginx/html/

# El Pipeline 2 genera public/version.json con el hash del commit.
# Si se construye en local sin ese paso, se usa "local".
RUN [ -f /usr/share/nginx/html/version.json ] || echo '{"version":"local"}' > /usr/share/nginx/html/version.json

EXPOSE 80

HEALTHCHECK --interval=30s --timeout=3s --retries=3 \
  CMD wget -qO- http://127.0.0.1/health || exit 1
