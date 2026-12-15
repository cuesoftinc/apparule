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
have() { kubectl -n "$ns" get secret "$1" >/dev/null 2>&1; }

# Decided before anything is created, and only when apparule-common has to be made: an existing secret keeps its mail setting.
have apparule-common || mail=$(sh deploy/selfhost-mail.sh)

kubectl get namespace "$ns" >/dev/null 2>&1 || kubectl create namespace "$ns"
kubectl -n "$ns" apply -f deploy/local-k8s/dependencies.yaml

store="--from-literal=STORAGE_ACCESS_KEY=minioadmin --from-literal=STORAGE_SECRET_KEY=minioadmin --from-literal=KAFKA_BROKERS=kafka:9092"

# One upload-ticket key pair (Ed25519, as cmd/ticketkey writes it): the seed signs in common, the public key checks in uploads.
if have apparule-common && ! have apparule-uploads; then
	echo "helm-selfhost: apparule-common exists without apparule-uploads; delete apparule-common to start over" >&2
	exit 2
fi
if ! have apparule-common || ! have apparule-uploads; then
	kid=$(date -u +%Y-%m)
	tmp=$(mktemp -d)
	trap 'rm -rf "$tmp"' EXIT
	openssl genpkey -algorithm ed25519 -outform DER -out "$tmp/priv.der"
	openssl pkey -inform DER -in "$tmp/priv.der" -pubout -outform DER -out "$tmp/pub.der"
	seed=$(tail -c 32 "$tmp/priv.der" | b64url)
	pub=$(tail -c 32 "$tmp/pub.der" | b64url)
fi

if ! have apparule-common; then
	if [ "$mail" = real ]; then
		mailargs="--from-literal=BREVO_API_KEY=$BREVO_API_KEY --from-literal=BREVO_FROM_EMAIL=$BREVO_FROM_EMAIL"
	else
		mailargs=--from-literal=MAIL_LOG_ONLY=true
	fi
	# shellcheck disable=SC2086
	kubectl -n "$ns" create secret generic apparule-common $store \
		--from-literal=DATABASE_URL='postgres://apparule_app:apparule_app@postgres:5432/apparule?sslmode=disable' \
		--from-literal=JWT_SECRET="$(rand)" --from-literal=SESSION_SECRET="$(rand)" \
		--from-literal=GOOGLE_CLIENT_ID="${GOOGLE_CLIENT_ID:-local-not-set}" \
		--from-literal=GOOGLE_CLIENT_SECRET="${GOOGLE_CLIENT_SECRET:-local-not-set}" \
		--from-literal=UPLOAD_TICKET_PRIVATE_KEY="$kid:$seed" $mailargs
	kubectl -n "$ns" create secret generic apparule-uploads $store --from-literal=UPLOAD_TICKET_PUBLIC_KEYS="$kid:$pub"
fi
for name in segmentation commerce; do
	# shellcheck disable=SC2086
	have "apparule-$name" || kubectl -n "$ns" create secret generic "apparule-$name" $store
done

helm upgrade --install apparule deploy/helm -n "$ns" -f deploy/helm/values.yaml --wait --timeout 20m
kubectl -n "$ns" wait --for=condition=complete job/kafka-topics --timeout=120s
echo "helm-selfhost: ready. kubectl -n $ns port-forward svc/web 3000:3000 (the site) and svc/common 8080:8080 (the API)"
