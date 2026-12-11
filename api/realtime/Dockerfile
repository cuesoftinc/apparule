# api/realtime. Build context = the repository root:
#   docker build -f api/realtime/Dockerfile .
# ---- deps ----
FROM mirror.gcr.io/library/node:24-slim AS deps
WORKDIR /app
COPY api/realtime/package*.json api/realtime/.npmrc ./
# docker build --secret id=node_auth_token,env=NODE_AUTH_TOKEN (read:packages on the cuesoftinc registry)
RUN --mount=type=secret,id=node_auth_token \
    NODE_AUTH_TOKEN="$(cat /run/secrets/node_auth_token)" npm ci

# ---- builder ----
FROM mirror.gcr.io/library/node:24-slim AS builder
WORKDIR /app
COPY --from=deps /app/node_modules ./node_modules
COPY api/realtime/ ./
RUN npm run build

# ---- runtime ----
FROM mirror.gcr.io/library/node:24-slim AS runner
WORKDIR /app
ENV NODE_ENV=production
COPY api/realtime/package*.json api/realtime/.npmrc ./
RUN --mount=type=secret,id=node_auth_token \
    NODE_AUTH_TOKEN="$(cat /run/secrets/node_auth_token)" npm ci --omit=dev
COPY --from=builder /app/dist ./dist
COPY --from=gcr.io/datadoghq/serverless-init:1 /datadog-init /app/datadog-init
USER node
ENV PORT=8086
EXPOSE 8086
HEALTHCHECK --interval=30s --timeout=3s --start-period=10s --retries=3 \
  CMD node -e "require('http').get('http://127.0.0.1:'+(process.env.PORT||8086)+'/health',r=>process.exit(r.statusCode<500?0:1)).on('error',()=>process.exit(1))"
ENTRYPOINT ["/app/datadog-init"]
CMD ["node", "dist/main.js"]
