# node:*-slim (Debian/glibc) — Next 16's Turbopack build workers are unreliable
# on Alpine/musl; slim matches the host toolchain.
# Build context is the REPO ROOT (docker-compose `context: .`,
# `dockerfile: web/Dockerfile`): prebuild embeds the canonical OpenAPI
# document (docs/api/openapi.yaml) as a string asset, so the spec must
# ship into the context alongside web/. Context contents are pruned by
# web/Dockerfile.dockerignore (BuildKit per-Dockerfile ignore).
# ---- deps ----
FROM mirror.gcr.io/library/node:24-slim AS deps
WORKDIR /app/web
COPY web/package*.json web/.npmrc ./
# @cuesoftinc packages come from GitHub Packages: docker build --secret id=node_auth_token,env=NODE_AUTH_TOKEN
RUN --mount=type=secret,id=node_auth_token \
    NODE_AUTH_TOKEN="$(cat /run/secrets/node_auth_token 2>/dev/null)" npm ci

# ---- builder ----
FROM mirror.gcr.io/library/node:24-slim AS builder
WORKDIR /app/web
COPY --from=deps /app/web/node_modules ./node_modules
COPY web/ ./
COPY docs/api/openapi.yaml /app/docs/api/openapi.yaml
# the public-asset check reads the email header hash from the email contract
COPY api/common/contract/email/brand.json /app/api/common/contract/email/brand.json
# TEST_MODE is a build-time switch like every other NEXT_PUBLIC_*: Next inlines
# it at `next build`, so a container env var at runtime would be ignored. Unset
# by default, so production images are byte-identical to before.
ARG NEXT_PUBLIC_TEST_MODE
ENV NEXT_PUBLIC_TEST_MODE=$NEXT_PUBLIC_TEST_MODE
# Cloudflare Turnstile site key (public), inlined the same way; unset shows no
# human check on the email code form.
ARG NEXT_PUBLIC_TURNSTILE_SITE_KEY
ENV NEXT_PUBLIC_TURNSTILE_SITE_KEY=$NEXT_PUBLIC_TURNSTILE_SITE_KEY
# EDITION is build-time too: `open-source` appends the open-source home
# sections after the landing; unset is the commercial edition.
ARG NEXT_PUBLIC_EDITION
ENV NEXT_PUBLIC_EDITION=$NEXT_PUBLIC_EDITION
# The public origin (canonicals, sitemap, link cards, llms.txt) is build-time
# too; unset takes the edition's own host.
ARG NEXT_PUBLIC_SITE_URL
ENV NEXT_PUBLIC_SITE_URL=$NEXT_PUBLIC_SITE_URL
# Datadog browser RUM and logs (public ids, inlined at build); unset keeps both off.
ARG NEXT_PUBLIC_DD_APPLICATION_ID
ENV NEXT_PUBLIC_DD_APPLICATION_ID=$NEXT_PUBLIC_DD_APPLICATION_ID
ARG NEXT_PUBLIC_DD_CLIENT_TOKEN
ENV NEXT_PUBLIC_DD_CLIENT_TOKEN=$NEXT_PUBLIC_DD_CLIENT_TOKEN
ARG NEXT_PUBLIC_DD_ENV
ENV NEXT_PUBLIC_DD_ENV=$NEXT_PUBLIC_DD_ENV
ARG NEXT_PUBLIC_LOG_LEVEL
ENV NEXT_PUBLIC_LOG_LEVEL=$NEXT_PUBLIC_LOG_LEVEL
RUN mkdir -p public
# DD_API_KEY and DD_UPLOAD_SOURCEMAPS=true reach this step only from App Hosting; the image path uploads nothing and removes the maps.
RUN npm run build

# ---- runner ----
FROM mirror.gcr.io/library/node:24-slim AS runner
WORKDIR /app
ENV NODE_ENV=production
ENV PORT=3000
ENV HOSTNAME=0.0.0.0
# Use the built-in non-root "node" user (uid 1000) shipped in the node image.
COPY --from=builder /app/web/public ./public
COPY --from=builder --chown=node:node /app/web/.next/standalone ./
COPY --from=builder --chown=node:node /app/web/.next/static ./.next/static
# The address-signing guard and the two modules it reads run before the server on Cloud Run (docker/entrypoint.sh).
COPY --from=builder --chown=node:node /app/web/src/boot/guard.mjs /app/boot/boot/guard.mjs
COPY --from=builder --chown=node:node /app/web/src/config/env.ts /app/boot/config/env.ts
COPY --from=builder --chown=node:node /app/web/src/lib/client-address.ts /app/boot/lib/client-address.ts
COPY --from=builder --chown=node:node /app/web/docker/entrypoint.sh /app/entrypoint.sh
USER node
EXPOSE 3000
HEALTHCHECK --interval=30s --timeout=3s --start-period=15s --retries=3 \
  CMD node -e "require('http').get('http://127.0.0.1:'+(process.env.PORT||3000)+'/',r=>process.exit(r.statusCode<500?0:1)).on('error',()=>process.exit(1))"
CMD ["/app/entrypoint.sh"]
