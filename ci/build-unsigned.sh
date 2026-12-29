#!/bin/bash
# Builds an unsigned Release iOS device app bundle. Needs no Apple account and no signing secrets.
set -euo pipefail
# shellcheck source=ci/common.sh
. "$(dirname "$0")/common.sh"

echo "=== Flutter version ==="
flutter --version

echo "=== flutter pub get ==="
flutter pub get

echo "=== flutter build ios --release --no-codesign ==="
flutter build ios --release --no-codesign

app="build/ios/iphoneos/Runner.app"
if [ ! -d "$app" ]; then
  stop "Unsigned device build did not produce Runner.app" "Expected $app after \`flutter build ios --release --no-codesign\`."
fi

ditto -c -k --keepParent "$app" build/Runner-unsigned.app.zip
ls -lh build/Runner-unsigned.app.zip

if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
  printf '### Unsigned iOS device build\n\nCompiled Release `Runner.app` without signing and saved `build/Runner-unsigned.app.zip`. An unsigned app cannot be installed on a standard iPhone until it is signed in the `ship` job.\n' >> "$GITHUB_STEP_SUMMARY"
fi
