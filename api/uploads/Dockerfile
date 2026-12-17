# api/uploads. Build context = the repository root, so the image can copy
# the Kafka JSON Schemas from api/common/contract:
#   docker build -f api/uploads/Dockerfile .
# ---- deps ----
FROM mirror.gcr.io/library/node:24-slim AS deps
WORKDIR /app
COPY api/uploads/package*.json api/uploads/.npmrc ./
# docker build --secret id=node_auth_token,env=NODE_AUTH_TOKEN (read:packages on the cuesoftinc registry)
RUN --mount=type=secret,id=node_auth_token \
    NODE_AUTH_TOKEN="$(cat /run/secrets/node_auth_token)" npm ci

# ---- builder ----
FROM mirror.gcr.io/library/node:24-slim AS builder
WORKDIR /app
COPY --from=deps /app/node_modules ./node_modules
COPY api/uploads/ ./
RUN npm run build

# ---- runtime ----
FROM mirror.gcr.io/library/node:24-slim AS runner
WORKDIR /app
ENV NODE_ENV=production CONTRACT_DIR=/app/contract
# ffmpeg and bubblewrap run every video re-encode (src/video/sandbox.ts); prlimit is util-linux, already here.
RUN for i in 1 2 3 4 5; do \
      apt-get -o Acquire::Retries=5 update \
      && apt-get -o Acquire::Retries=5 install -y --no-install-recommends ffmpeg bubblewrap && break; \
      [ "$i" = 5 ] && exit 1; sleep $((i * 5)); \
    done && rm -rf /var/lib/apt/lists/*
COPY api/uploads/package*.json api/uploads/.npmrc ./
RUN --mount=type=secret,id=node_auth_token \
    NODE_AUTH_TOKEN="$(cat /run/secrets/node_auth_token)" npm ci --omit=dev
COPY --from=builder /app/dist ./dist
COPY api/common/contract/*.schema.json ./contract/
COPY --from=gcr.io/datadoghq/serverless-init:1 /datadog-init /app/datadog-init
USER node
ENV PORT=8082
EXPOSE 8082
HEALTHCHECK --interval=30s --timeout=3s --start-period=10s --retries=3 \
  CMD node -e "require('http').get('http://127.0.0.1:'+(process.env.PORT||8082)+'/health',r=>process.exit(r.statusCode<500?0:1)).on('error',()=>process.exit(1))"
ENTRYPOINT ["/app/datadog-init"]
CMD ["node", "dist/main.js"]
