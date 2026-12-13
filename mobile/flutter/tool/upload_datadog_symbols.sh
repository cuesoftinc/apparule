#!/usr/bin/env bash
# Uploads the symbols of a release build so Datadog can read its crashes and errors.
# Usage: tool/upload_datadog_symbols.sh <version>   (the pubspec x.y.z, no build number)
# Build first with: flutter build <appbundle|ipa> --release --split-debug-info=build/symbols --obfuscate
# Env: DD_API_KEY (the datadog-api-key secret), DATADOG_SITE (default datadoghq.com).
set -euo pipefail

version="${1:?usage: upload_datadog_symbols.sh <version>}"
: "${DD_API_KEY:?DD_API_KEY is empty}"
cd "$(dirname "$0")/.."
[ -d build/symbols ] || { echo "build/symbols is missing: build with --split-debug-info=build/symbols" >&2; exit 1; }

export DATADOG_SITE="${DATADOG_SITE:-datadoghq.com}"
npx --yes @datadog/datadog-ci@5.30.0 flutter-symbols upload \
  --service apparule-mobile --version "$version" --dart-symbols-location build/symbols
# Android: the R8 mapping of the bundle; iOS: the dSYMs of the archive.
if [ -f build/app/outputs/mapping/release/mapping.txt ]; then
  npx --yes @datadog/datadog-ci@5.30.0 flutter-symbols upload \
    --service apparule-mobile --version "$version" --android-mapping \
    --android-mapping-location build/app/outputs/mapping/release/mapping.txt
fi
if [ -d build/ios/archive/Runner.xcarchive/dSYMs ]; then
  npx --yes @datadog/datadog-ci@5.30.0 dsyms upload build/ios/archive/Runner.xcarchive/dSYMs
fi
