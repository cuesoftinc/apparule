#!/usr/bin/env bash
# instances.sh [START END]: the highest instance count of each capture-path service on staging (active and idle, per minute),
# from Cloud Monitoring. With no arguments, the last four minutes; with two RFC 3339 times, that window. Needs gcloud signed in.
set -euo pipefail
PROJECT=${LOADTEST_GCP_PROJECT:-sandbox-e306a}
case "$PROJECT" in sandbox-e306a) ;; *) echo "instances: staging only" >&2; exit 2 ;; esac
end=${2:-$(TZ=UTC date +%Y-%m-%dT%H:%M:%SZ)}
start=${1:-$(TZ=UTC date -v-4M +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || TZ=UTC date -d '-4 minutes' +%Y-%m-%dT%H:%M:%SZ)}
printf 'header = "Authorization: Bearer %s"\n' "$(gcloud auth print-access-token)" | curl -fsS -G --config - "https://monitoring.googleapis.com/v3/projects/$PROJECT/timeSeries" \
  --data-urlencode 'filter=metric.type="run.googleapis.com/container/instance_count" AND resource.labels.service_name=monitoring.regex.full_match("apparule-api-.*")' \
  --data-urlencode "interval.startTime=$start" --data-urlencode "interval.endTime=$end" \
  --data-urlencode 'aggregation.alignmentPeriod=60s' --data-urlencode 'aggregation.perSeriesAligner=ALIGN_MAX' \
  --data-urlencode 'aggregation.crossSeriesReducer=REDUCE_SUM' --data-urlencode 'aggregation.groupByFields=resource.label.service_name' |
  jq -r '[.timeSeries[]? | {service: .resource.labels.service_name, max: ([.points[].value.int64Value | tonumber] | max)}] | sort_by(.service)[] | "\(.service) \(.max)"'
