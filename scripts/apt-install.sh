#!/usr/bin/env bash
# Install apt packages on a CI runner with the retry pattern the Dockerfiles use: a mirror caught mid-sync answers 404 for a package, so
# every attempt re-runs update. scripts/check-apt-retry.py holds every apt-get and apk call in the repo to this pattern.
set -euo pipefail
for i in 1 2 3 4 5; do
  if sudo apt-get -o Acquire::Retries=5 update && sudo apt-get -o Acquire::Retries=5 install -y --no-install-recommends "$@"; then exit 0; fi
  [ "$i" = 5 ] && break
  echo "apt attempt $i failed; retrying" >&2
  sleep $((i * 5))
done
exit 1
