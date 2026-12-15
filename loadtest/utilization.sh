#!/usr/bin/env bash
# utilization.sh START END [service]: the 99th percentile CPU and memory utilization (0 to 1) of a staging service's containers over a window,
# and its busiest request concurrency, from Cloud Monitoring. Default service apparule-api-common. Needs gcloud signed in.
set -euo pipefail
start=$1; end=$2; svc=${3:-apparule-api-common}
for metric in container/cpu/utilizations container/memory/utilizations container/max_request_concurrencies; do
  printf '%s ' "$metric"
  printf 'header = "Authorization: Bearer %s"\n' "$(gcloud auth print-access-token)" | curl -fsS -G --config - "https://monitoring.googleapis.com/v3/projects/sandbox-e306a/timeSeries" \
    --data-urlencode "filter=metric.type=\"run.googleapis.com/$metric\" AND resource.labels.service_name=\"$svc\"" \
    --data-urlencode "interval.startTime=$start" --data-urlencode "interval.endTime=$end" \
    --data-urlencode 'aggregation.alignmentPeriod=60s' --data-urlencode 'aggregation.perSeriesAligner=ALIGN_PERCENTILE_99' \
    --data-urlencode 'aggregation.crossSeriesReducer=REDUCE_MAX' |
    jq -c '[.timeSeries[]?.points[]? | (.value.doubleValue // (.value.int64Value|tonumber) // .value.distributionValue.mean)] | if length == 0 then "no data" else {max: max, points: length} end'
done
