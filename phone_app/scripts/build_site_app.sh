#!/bin/bash
# Builds the public browser version into build/site (~/src/utils/site_app).
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."
flutter build web -t lib/main_site.dart --release --csp --no-web-resources-cdn \
    --no-source-maps --no-wasm-dry-run \
    --base-href "${SITE_BASE:-/apps/wake-alarm/}" --dart-define=SITE_APP=true \
    -o build/site

# --no-source-maps still ships flutter.js.map, and the publisher refuses maps.
find build/site -name '*.map' -delete
