# Imagen del backend (Node.js + Express)
FROM public.ecr.aws/docker/library/node:20-alpine

WORKDIR /app
ENV NODE_ENV=production

# Primero solo las dependencias, para aprovechar la caché de Docker
COPY package.json package-lock.json ./
RUN npm ci --omit=dev && npm cache clean --force

COPY src ./src

# Versión de la imagen (el Pipeline 2 pasa el hash del commit)
ARG APP_VERSION=local
ENV APP_VERSION=$APP_VERSION PORT=8000

# No se ejecuta como root
USER node
EXPOSE 8000

HEALTHCHECK --interval=30s --timeout=3s --retries=3 \
  CMD wget -qO- http://127.0.0.1:8000/api/health || exit 1

CMD ["node", "src/server.js"]
