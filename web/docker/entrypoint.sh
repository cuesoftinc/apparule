#!/bin/sh
# Cloud Run only (K_SERVICE is set there): the address-signing guard runs before the server, which refuses to start on a bad config.
set -e
if [ -n "${K_SERVICE:-}" ]; then
  node --disable-warning=ExperimentalWarning /app/boot/boot/guard.mjs
fi
exec node server.js
