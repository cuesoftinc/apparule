#!/bin/sh
# One-command Helm install for a trial cluster (kind, k3d, minikube): the in-cluster dependencies, the four secrets and
# the chart, in the namespace $NAMESPACE (default apparule), on the cluster kubectl currently points at.
#
#   BREVO_API_KEY=... BREVO_FROM_EMAIL=... make helm-selfhost     real mail, the way to run for real users
#   APPARULE_TRIAL=1 make helm-selfhost                          a throwaway trial: sign-in codes go to the pod's log
# With neither it refuses to start (deploy/selfhost-mail.sh): log-only mail lets anyone who can read the logs sign in as anyone.
#
# Secrets are made with random values only when they are missing; an existing secret is never overwritten, so a rerun
# keeps the install's sessions and keys. Set GOOGLE_CLIENT_ID and GOOGLE_CLIENT_SECRET before the first run for Google sign-in.
# The dependencies are single-replica stand-ins (deploy/local-k8s/dependencies.yaml); a real install points the chart at
# managed services (deploy/helm/values.yaml header).
set -eu
cd "$(dirname "$0")/../.."
ns=${NAMESPACE:-apparule}
for tool in kubectl helm openssl; do
	command -v "$tool" >/dev/null 2>&1 || { echo "helm-selfhost: $tool is required" >&2; exit 2; }
done
echo "helm-selfhost: cluster $(kubectl config current-context), namespace $ns"

b64url() { base64 | tr -d '\n=' | tr '+/' '-_'; }
rand() { openssl rand -base64 48 | tr -d '\n/+='; }
put() { printf '%s=%s\n' "$1" "$2" >> "$3"; } # name, value, file
have() { kubectl -n "$ns" get secret "$1" >/dev/null 2>&1; }

# Decided before anything is created, and only when apparule-common has to be made: an existing secret keeps its mail setting.
have apparule-common || mail=$(sh deploy/selfhost-mail.sh)

kubectl get namespace "$ns" >/dev/null 2>&1 || kubectl create namespace "$ns"
kubectl -n "$ns" apply -f deploy/local-k8s/dependencies.yaml

# Secret values go to kubectl in files, never in arguments (an argument shows in every process listing on the machine).
umask 077
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
printf 'STORAGE_ACCESS_KEY=minioadmin\nSTORAGE_SECRET_KEY=minioadmin\nKAFKA_BROKERS=kafka:9092\n' > "$tmp/store.env"

# One upload-ticket key pair (Ed25519, as cmd/ticketkey writes it): the seed signs in common, the public key checks in uploads.
if have apparule-common && ! have apparule-uploads; then
	echo "helm-selfhost: apparule-common exists without apparule-uploads; delete apparule-common to start over" >&2
	exit 2
fi

if ! have apparule-common; then
	kid=$(date -u +%Y-%m)
	openssl genpkey -algorithm ed25519 -outform DER -out "$tmp/priv.der"
	openssl pkey -inform DER -in "$tmp/priv.der" -pubout -outform DER -out "$tmp/pub.der"
	cp "$tmp/store.env" "$tmp/common.env"
	cp "$tmp/store.env" "$tmp/uploads.env"
	put DATABASE_URL 'postgres://apparule_app:apparule_app@postgres:5432/apparule?sslmode=disable' "$tmp/common.env"
	put JWT_SECRET "$(rand)" "$tmp/common.env"
	put SESSION_SECRET "$(rand)" "$tmp/common.env"
	put GOOGLE_CLIENT_ID "${GOOGLE_CLIENT_ID:-local-not-set}" "$tmp/common.env"
	put GOOGLE_CLIENT_SECRET "${GOOGLE_CLIENT_SECRET:-local-not-set}" "$tmp/common.env"
	put UPLOAD_TICKET_PRIVATE_KEY "$kid:$(tail -c 32 "$tmp/priv.der" | b64url)" "$tmp/common.env"
	put UPLOAD_TICKET_PUBLIC_KEYS "$kid:$(tail -c 32 "$tmp/pub.der" | b64url)" "$tmp/uploads.env"
	if [ "$mail" = real ]; then
		put BREVO_API_KEY "$BREVO_API_KEY" "$tmp/common.env"
		put BREVO_FROM_EMAIL "$BREVO_FROM_EMAIL" "$tmp/common.env"
	else
		put MAIL_LOG_ONLY true "$tmp/common.env"
	fi
	kubectl -n "$ns" create secret generic apparule-common --from-env-file="$tmp/common.env"
	kubectl -n "$ns" create secret generic apparule-uploads --from-env-file="$tmp/uploads.env"
fi
for name in segmentation commerce; do
	have "apparule-$name" || kubectl -n "$ns" create secret generic "apparule-$name" --from-env-file="$tmp/store.env"
done

helm upgrade --install apparule deploy/helm -n "$ns" -f deploy/helm/values.yaml --wait --timeout 20m
kubectl -n "$ns" wait --for=condition=complete job/kafka-topics --timeout=120s
echo "helm-selfhost: ready. kubectl -n $ns port-forward svc/web 3000:3000 (the site) and svc/common 8080:8080 (the API)"
