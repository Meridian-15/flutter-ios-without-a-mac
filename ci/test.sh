#!/bin/bash
# Runs Dart static analysis and Flutter widget/unit tests. Needs no Apple account.
set -euo pipefail

echo "=== Flutter version ==="
flutter --version

echo "=== flutter pub get ==="
flutter pub get

echo "=== flutter analyze ==="
# Errors and warnings stop the build. Notes, such as a deprecated import, are only printed.
flutter analyze --no-fatal-infos

echo "=== flutter test ==="
if [ -d test ] && find test -name '*_test.dart' -print -quit | grep -q .; then
  flutter test
else
  echo "No *_test.dart files found in test/; skipping flutter test."
fi
