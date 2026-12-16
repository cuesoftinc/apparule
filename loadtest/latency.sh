#!/usr/bin/env bash
# latency.sh START END [service]: server-side request latency (ms) of a staging service over a window, from Cloud Monitoring
# run.googleapis.com/request_latencies. The percentile is taken per minute and across instances (the worst); the line shows
# the median and the maximum of those minutes, so it is a server-side p50 and p95, not an exact whole-window percentile.
# Default service apparule-api-common. Needs gcloud signed in. Staging only.
set -euo pipefail
start=$1; end=$2; svc=${3:-apparule-api-common}
for p in 50 95; do
  printf 'server p%s ' "$p"
  printf 'header = "Authorization: Bearer %s"\n' "$(gcloud auth print-access-token)" | curl -fsS -G --config - "https://monitoring.googleapis.com/v3/projects/sandbox-e306a/timeSeries" \
    --data-urlencode "filter=metric.type=\"run.googleapis.com/request_latencies\" AND resource.labels.service_name=\"$svc\"" \
    --data-urlencode "interval.startTime=$start" --data-urlencode "interval.endTime=$end" \
    --data-urlencode 'aggregation.alignmentPeriod=60s' --data-urlencode "aggregation.perSeriesAligner=ALIGN_PERCENTILE_$p" \
    --data-urlencode 'aggregation.crossSeriesReducer=REDUCE_MAX' --data-urlencode 'aggregation.groupByFields=resource.labels.service_name' |
    jq -c '[.timeSeries[]?.points[]? | (.value.doubleValue)] | sort | if length == 0 then "no data" else {median_ms: .[(length/2|floor)], max_ms: .[-1], minutes: length} end'
done
