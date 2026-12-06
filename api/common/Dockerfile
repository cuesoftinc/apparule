# api/common. One image, three entry points: ./server (API + consumers +
# outbox), ./jobs <name> (by hand; Cloud Scheduler
# calls POST /internal/jobs/<name>, system-design.md §6.7), ./liveprovider
# (the local MediaMTX live channel provider, compose only) and ./stripeemulator
# (Stripe's hosted Checkout for the local stack, compose only) and ./paystackemulator
# (Paystack's payout, refund and bank-resolve calls for the local stack, compose only).
# Build context = this directory (the contract is embedded from contract/).
# ---- build stage ----
FROM golang:1.26-alpine AS builder
WORKDIR /app
COPY go.mod go.sum ./
RUN go mod download
COPY . .
RUN CGO_ENABLED=0 go build -trimpath -ldflags="-s -w" -o /out/server ./cmd/server \
 && CGO_ENABLED=0 go build -trimpath -ldflags="-s -w" -o /out/jobs ./cmd/jobs \
 && CGO_ENABLED=0 go build -trimpath -ldflags="-s -w" -o /out/liveprovider ./cmd/liveprovider \
 && CGO_ENABLED=0 go build -trimpath -ldflags="-s -w" -o /out/stripeemulator ./cmd/stripeemulator \
 && CGO_ENABLED=0 go build -trimpath -ldflags="-s -w" -o /out/paystackemulator ./cmd/paystackemulator

# ---- runtime stage ----
FROM alpine:3.22
RUN apk add --no-cache ca-certificates && adduser -D -u 10001 appuser
WORKDIR /app
COPY --from=builder /out/server /out/jobs /out/liveprovider /out/stripeemulator /out/paystackemulator ./
USER appuser
ENV PORT=8080
EXPOSE 8080
HEALTHCHECK --interval=30s --timeout=3s --start-period=20s --retries=3 \
  CMD wget -qO- "http://127.0.0.1:${PORT:-8080}/health" || exit 1
CMD ["./server"]
