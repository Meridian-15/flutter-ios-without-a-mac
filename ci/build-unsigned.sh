#!/bin/bash
# Builds an unsigned Release iOS device app bundle. Needs no Apple account and no signing secrets.
set -euo pipefail
# shellcheck source=ci/common.sh
. "$(dirname "$0")/common.sh"

check_ios_project

echo "=== Flutter version ==="
flutter --version

echo "=== flutter pub get ==="
flutter pub get

echo "=== flutter build ios --release --no-codesign ==="
flutter build ios --release --no-codesign

app="$(find_app_bundle build/ios/iphoneos || true)"
if [ -z "$app" ] || [ ! -d "$app" ]; then
  stop "Unsigned device build did not produce an app bundle" "Expected a .app bundle under build/ios/iphoneos after \`flutter build ios --release --no-codesign\`."
fi

ditto -c -k --keepParent "$app" build/Runner-unsigned.app.zip
ls -lh build/Runner-unsigned.app.zip

if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
  printf '### Unsigned iOS device build\n\nCompiled Release `%s` without signing and saved `build/Runner-unsigned.app.zip`. An unsigned app cannot be installed on a standard iPhone until it is signed in the `ship` job.\n' "$(basename "$app")" >> "$GITHUB_STEP_SUMMARY"
fi
