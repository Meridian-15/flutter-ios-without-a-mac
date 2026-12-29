#!/bin/bash
# Builds the Flutter app in Release mode, signs it with the profile from ci/sign-in.sh,
# and writes build/ipa/App.ipa and build/ipa/dSYMs.zip.
set -euo pipefail
# shellcheck source=ci/common.sh
. "$(dirname "$0")/common.sh"
: "${SIGN_IDENTITY:?Run ci/sign-in.sh first}" "${SIGN_TEAM:?}" "${SIGN_PROFILE:?}" "${SIGN_BUNDLE_ID:?}" "${SIGN_METHOD:?}"

work="$(mktemp -d "$TEMP/ios-build-$RUN.XXXXXX")"
release_xcconfig="ios/Flutter/Release.xcconfig"
xcconfig_backup=''

cleanup() {
  if [ -n "$xcconfig_backup" ] && [ -f "$xcconfig_backup" ]; then
    mv -f "$xcconfig_backup" "$release_xcconfig"
  fi
  rm -rf "${work:?}"
}
trap cleanup EXIT

mkdir -p build/ipa

echo "=== Preparing Flutter iOS release config ==="
flutter pub get
flutter build ios --release --config-only --build-number="${GITHUB_RUN_NUMBER:-1}"

# Bind PROVISIONING_PROFILE_SPECIFIER on the Runner target only (so CocoaPods/SwiftPM targets are untouched).
if [ -f "$release_xcconfig" ] && ! grep -q 'CI_PROFILE' "$release_xcconfig"; then
  xcconfig_backup="$work/Release.xcconfig.orig"
  cp "$release_xcconfig" "$xcconfig_backup"
  printf '\nPROVISIONING_PROFILE_SPECIFIER = $(CI_PROFILE)\n' >> "$release_xcconfig"
  echo "Temporarily added PROVISIONING_PROFILE_SPECIFIER = \$(CI_PROFILE) to $release_xcconfig"
fi

echo "=== Archiving and signing with Xcode ==="
xcodebuild archive \
  -workspace ios/Runner.xcworkspace \
  -scheme Runner \
  -configuration Release \
  -destination 'generic/platform=iOS' \
  -archivePath "$work/Runner.xcarchive" \
  -derivedDataPath "$work/derived-data" \
  CODE_SIGN_STYLE=Manual \
  CODE_SIGN_IDENTITY="$SIGN_IDENTITY" \
  DEVELOPMENT_TEAM="$SIGN_TEAM" \
  CI_PROFILE="$SIGN_PROFILE"

options="$work/export.plist"
plutil -create xml1 "$options"
plutil -insert method -string "$SIGN_METHOD" "$options"
plutil -insert teamID -string "$SIGN_TEAM" "$options"
plutil -insert signingStyle -string manual "$options"
plutil -insert signingCertificate -string "$SIGN_IDENTITY" "$options"
plutil -insert provisioningProfiles -dictionary "$options"
plutil -insert "provisioningProfiles.${SIGN_BUNDLE_ID//./\\.}" -string "$SIGN_PROFILE" "$options"

echo "=== Exporting signed IPA ==="
xcodebuild -exportArchive \
  -archivePath "$work/Runner.xcarchive" \
  -exportPath "$work/out" \
  -exportOptionsPlist "$options"

mv -f "$work"/out/*.ipa build/ipa/App.ipa
ditto -c -k --keepParent "$work/Runner.xcarchive/dSYMs" build/ipa/dSYMs.zip
ls -lh build/ipa
