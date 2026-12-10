# Imagen de producción del CRM para Azure App Service (contenedor Linux).
#
# Tres etapas:
#   1. builder:  instala dependencias, genera el cliente de Prisma y compila
#                Next en modo standalone.
#   2. migrador: instala solo la CLI de Prisma (misma versión del lockfile),
#                para correr `prisma migrate deploy` al arrancar.
#   3. runner:   la imagen final, con el servidor standalone y el migrador.

ARG NODE_VERSION=24

# ---------------------------------------------------------------- builder
FROM node:${NODE_VERSION}-bookworm-slim AS builder
WORKDIR /app

# openssl: lo usa Prisma al generar. ca-certificates: descargas por https.
RUN apt-get update \
  && apt-get install -y --no-install-recommends openssl ca-certificates \
  && rm -rf /var/lib/apt/lists/*

# El postinstall corre `prisma generate`, así que el esquema y la config
# tienen que estar antes de `npm ci`.
COPY package.json package-lock.json prisma.config.ts ./
COPY prisma ./prisma
RUN npm ci --no-audit --no-fund

COPY . .

# NEXT_PUBLIC_* se incrusta en el bundle del navegador durante el build: en
# runtime ya es tarde. Lo pasa el workflow con --build-arg.
ARG NEXT_PUBLIC_APP_URL
ENV NEXT_PUBLIC_APP_URL=${NEXT_PUBLIC_APP_URL}
ENV NEXT_TELEMETRY_DISABLED=1

# Valores de relleno solo para compilar (no quedan en la imagen final): el
# build importa los módulos del servidor y better-auth exige un secreto. Los
# reales los pone App Service como variables de entorno.
RUN BETTER_AUTH_SECRET=build-placeholder-not-used-at-runtime \
    DATABASE_URL=postgresql://build:build@localhost:5432/build \
    npm run build

# ---------------------------------------------------------------- migrador
FROM node:${NODE_VERSION}-bookworm-slim AS migrador
WORKDIR /app/migrador

RUN apt-get update \
  && apt-get install -y --no-install-recommends openssl ca-certificates \
  && rm -rf /var/lib/apt/lists/*

# Se instala la misma versión de prisma y dotenv que fija el lockfile, para
# que la CLI de las migraciones sea la del desarrollo.
COPY package-lock.json /tmp/package-lock.json
RUN PRISMA_VERSION=$(node -p "require('/tmp/package-lock.json').packages['node_modules/prisma'].version") \
  && DOTENV_VERSION=$(node -p "require('/tmp/package-lock.json').packages['node_modules/dotenv'].version") \
  && npm init -y > /dev/null \
  && npm install --omit=dev --no-audit --no-fund "prisma@${PRISMA_VERSION}" "dotenv@${DOTENV_VERSION}"

COPY prisma.config.ts ./
COPY prisma/schema.prisma ./prisma/schema.prisma
COPY prisma/migrations ./prisma/migrations

# ---------------------------------------------------------------- runner
FROM node:${NODE_VERSION}-bookworm-slim AS runner
WORKDIR /app

RUN apt-get update \
  && apt-get install -y --no-install-recommends openssl ca-certificates \
  && rm -rf /var/lib/apt/lists/*

ENV NODE_ENV=production
ENV NEXT_TELEMETRY_DISABLED=1
ENV PORT=3000
ENV HOSTNAME=0.0.0.0

# Servidor standalone + estáticos (standalone no los copia por sí solo).
COPY --from=builder --chown=node:node /app/.next/standalone ./
COPY --from=builder --chown=node:node /app/.next/static ./.next/static
COPY --from=builder --chown=node:node /app/public ./public

COPY --from=migrador --chown=node:node /app/migrador ./migrador
COPY --chown=node:node docker/migrar.mjs docker/entrypoint.sh ./docker/
# Por si el archivo llegó con fin de línea de Windows (CRLF).
RUN sed -i 's/\r$//' ./docker/entrypoint.sh && chmod +x ./docker/entrypoint.sh

USER node
EXPOSE 3000

ENTRYPOINT ["/app/docker/entrypoint.sh"]
