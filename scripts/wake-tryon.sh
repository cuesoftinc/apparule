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
token="$(timeout 60 gcloud auth print-identity-token --impersonate-service-account="$account" --audiences="$url" --include-email)"
out="$(mktemp)"
trap 'rm -f "$out"' EXIT
code="$(curl -sS --max-time 90 -o "$out" -w '%{http_code}' -X POST -H "Authorization: Bearer ${token}" "${url}/internal/settle")"
body="$(cat "$out")"
if [ "$code" != 200 ]; then
	echo "wake-tryon: ${url}/internal/settle answered ${code}: ${body}" >&2
	exit 1
fi
echo "wake-tryon: ${url} answered ${body} (caught_up false means it is draining)"
