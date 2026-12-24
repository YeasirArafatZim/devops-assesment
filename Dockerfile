# Alpine keeps HEALTHCHECK simple (Node fetch) without extra packages.
# Distroless would be smaller; we accept ~alpine runtime for operability.
# Final image size (linux/amd64, uncompressed): ~264 MiB
ARG NODE_IMAGE=node:24.24.0-alpine3.25@sha256:deb5d6677935319519001805859a80efb24b45a7e9e291f574809f3b938eba6f

FROM ${NODE_IMAGE} AS builder

WORKDIR /app

COPY package.json package-lock.json ./
RUN npm ci

COPY tsconfig.json ./
COPY src ./src

RUN npm run build

FROM ${NODE_IMAGE} AS production

WORKDIR /app

ARG APP_VERSION=1.0.0

ENV NODE_ENV=production \
    PORT=8080 \
    APP_ENV=production \
    LOG_LEVEL=info \
    APP_VERSION=${APP_VERSION}

LABEL org.opencontainers.image.title="devops-assessment-api" \
      org.opencontainers.image.description="Small web service for the DevOps assessment task" \
      org.opencontainers.image.version="${APP_VERSION}" \
      org.opencontainers.image.licenses="ISC"

COPY package.json package-lock.json ./
RUN npm ci --omit=dev && npm cache clean --force

COPY --from=builder --chown=node:node /app/dist ./dist

RUN chown -R node:node /app

USER node

EXPOSE 8080

HEALTHCHECK --interval=30s --timeout=5s --start-period=10s --retries=3 \
  CMD ["node", "-e", "fetch('http://127.0.0.1:'+(process.env.PORT||8080)+'/health').then((r)=>process.exit(r.ok?0:1)).catch(()=>process.exit(1))"]

CMD ["node", "dist/server.js"]
