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
flutter test
