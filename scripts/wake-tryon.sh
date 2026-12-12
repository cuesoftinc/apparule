#!/usr/bin/env bash
# Wakes the try on worker (POST /internal/settle) so it drains the Kafka backlog it left behind when it scaled to zero.
# Auth: the worker accepts only the common service account's ID token (Cloud Run IAM invokers and TRYON_FIT_CALLERS), so the
# token is minted by impersonating that account with the caller's gcloud identity (needs roles/iam.serviceAccountTokenCreator on it).
# Usage: wake-tryon.sh <gcp-project> [region]
set -euo pipefail
project="${1:?usage: wake-tryon.sh <gcp-project> [region]}"
region="${2:-us-central1}"
number="$(timeout 60 gcloud projects describe "$project" --format='value(projectNumber)')"
url="https://apparule-api-tryon-${number}.${region}.run.app"
account="apparule-common@${project}.iam.gserviceaccount.com"
out="$(mktemp)"
code_file="$(mktemp)"
trap 'rm -f "$out" "$code_file"' EXIT
token="$(timeout 60 gcloud auth print-identity-token --impersonate-service-account="$account" --audiences="$url" --include-email)"
printf 'header = "Authorization: Bearer %s"\n' "$token" |
	curl -sS --max-time 90 -o "$out" -w '%{http_code}' -X POST --config - "${url}/internal/settle" >"$code_file"
unset token
status="$(cat "$code_file")"
if [ "$status" != 200 ]; then
	echo "wake-tryon: ${url}/internal/settle answered HTTP ${status}" >&2
	exit 1
fi
echo "wake-tryon: ${url} answered $(cat "$out") (caught_up false means it is draining)"
