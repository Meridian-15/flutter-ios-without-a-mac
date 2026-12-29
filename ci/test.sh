#!/bin/bash
# Runs Dart static analysis and Flutter widget/unit tests. Needs no Apple account.
set -euo pipefail

echo "=== Flutter version ==="
flutter --version

echo "=== flutter pub get ==="
flutter pub get

echo "=== flutter analyze ==="
flutter analyze

echo "=== flutter test ==="
flutter test
