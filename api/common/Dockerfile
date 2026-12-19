# api/common. One image, three entry points: ./server (API + consumers +
# outbox), ./jobs <name> (by hand; Cloud Scheduler
# calls POST /internal/jobs/<name>, system-design.md §6.7), ./liveprovider
# (the local MediaMTX live channel provider, compose only) and ./stripeemulator
# (Stripe's hosted Checkout for the local stack, compose only) and ./paystackemulator
# (Paystack's payout, refund and bank-resolve calls for the local stack, compose only).
# Build context = this directory (the contract is embedded from contract/).
# Private module fetch (the observability module is private): CI forwards an SSH agent holding the read-only deploy key
# (docker build --ssh default); a local build may instead pass a token with docker build --secret id=gh_token,env=GH_PACKAGES_TOKEN.
# The three binaries Cloud Run starts are built with Orchestrion, so dd-trace-go instruments them at compile time;
# the local emulators carry no tracing.
# ---- build stage ----
FROM mirror.gcr.io/library/golang:1.26-alpine AS builder
RUN for i in 1 2 3 4 5; do apk add --no-cache git openssh-client && break; [ "$i" = 5 ] && exit 1; sleep $((i * 5)); done
WORKDIR /app
ENV GOPRIVATE=github.com/cuesoftinc/*
COPY go.mod go.sum ./
# The credential reaches git only through the environment of this one command, so no layer holds it. A non-empty token
# wins (local builds); otherwise git goes over SSH to the forwarded agent, against GitHub's pinned ed25519 host key.
RUN --mount=type=secret,id=gh_token --mount=type=ssh sh -c ' \
    if [ -s /run/secrets/gh_token ]; then \
      export GIT_CONFIG_COUNT=1 \
        GIT_CONFIG_KEY_0="url.https://x-access-token:$(cat /run/secrets/gh_token)@github.com/.insteadOf" \
        GIT_CONFIG_VALUE_0="https://github.com/"; \
    else \
      echo "github.com ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOMqqnkVzrm0SdG6UOoqKLsabgH5C9okWi0dh2l9GKJl" > /tmp/known_hosts; \
      export GIT_CONFIG_COUNT=2 \
        GIT_CONFIG_KEY_0="url.ssh://git@github.com/cuesoftinc/observability.insteadOf" \
        GIT_CONFIG_VALUE_0="https://github.com/cuesoftinc/observability" \
        GIT_CONFIG_KEY_1="core.sshCommand" \
        GIT_CONFIG_VALUE_1="ssh -o UserKnownHostsFile=/tmp/known_hosts -o StrictHostKeyChecking=yes"; \
    fi; \
    go mod download && \
    go install github.com/DataDog/orchestrion'
COPY . .
RUN CGO_ENABLED=0 orchestrion go build -trimpath -ldflags="-s -w" -o /out/server ./cmd/server \
 && CGO_ENABLED=0 orchestrion go build -trimpath -ldflags="-s -w" -o /out/jobs ./cmd/jobs \
 && CGO_ENABLED=0 orchestrion go build -trimpath -ldflags="-s -w" -o /out/liveprovider ./cmd/liveprovider \
 && CGO_ENABLED=0 go build -trimpath -ldflags="-s -w" -o /out/stripeemulator ./cmd/stripeemulator \
 && CGO_ENABLED=0 go build -trimpath -ldflags="-s -w" -o /out/paystackemulator ./cmd/paystackemulator

# ---- runtime stage ----
FROM mirror.gcr.io/library/alpine:3.22
RUN for i in 1 2 3 4 5; do apk add --no-cache ca-certificates && break; [ "$i" = 5 ] && exit 1; sleep $((i * 5)); done \
 && adduser -D -u 10001 appuser
WORKDIR /app
# Alpine runs on musl: the glibc build of datadog-init cannot load here.
COPY --from=gcr.io/datadoghq/serverless-init:1-alpine /datadog-init /app/datadog-init
COPY --from=builder /out/server /out/jobs /out/liveprovider /out/stripeemulator /out/paystackemulator ./
USER appuser
ENV PORT=8080
EXPOSE 8080
HEALTHCHECK --interval=30s --timeout=3s --start-period=20s --retries=3 \
  CMD wget -qO- "http://127.0.0.1:${PORT:-8080}/health" || exit 1
ENTRYPOINT ["/app/datadog-init"]
CMD ["./server"]
