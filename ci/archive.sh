#!/bin/bash
# Builds the Flutter app in Release mode, signs it with the profile from ci/sign-in.sh,
# and writes build/ipa/App.ipa and build/ipa/dSYMs.zip.
set -euo pipefail
# shellcheck source=ci/common.sh
. "$(dirname "$0")/common.sh"
: "${SIGN_IDENTITY:?Run ci/sign-in.sh first}" "${SIGN_TEAM:?}" "${SIGN_PROFILE:?}" "${SIGN_BUNDLE_ID:?}" "${SIGN_METHOD:?}"

check_ios_project

pbxproj="${CI_PBXPROJ:-ios/Runner.xcodeproj/project.pbxproj}"
scheme="${CI_SCHEME:-Runner}"
configuration="${CI_CONFIGURATION:-Release}"
workspace="${CI_WORKSPACE:-ios/Runner.xcworkspace}"

if [ ! -d "$workspace" ]; then
  stop "Missing $workspace" "Expected $workspace in your Flutter iOS project."
fi

work="$(mktemp -d "$TEMP/ios-build-$RUN.XXXXXX")"
pbx_backup="$work/project.pbxproj.orig"
cp "$pbxproj" "$pbx_backup"

cleanup() {
  if [ -f "$pbx_backup" ]; then
    mv -f "$pbx_backup" "$pbxproj"
  fi
  rm -rf "${work:?}"
}
trap cleanup EXIT

mkdir -p build/ipa

echo "=== Preparing Flutter iOS release config ==="
flutter pub get
# --no-codesign skips Flutter's development-certificate lookup while still generating
# Generated.xcconfig, updating SwiftPM deployment targets, and running pod install if needed.
flutter build ios --release --no-codesign --config-only --build-number="${CI_BUILD_NUMBER:-${GITHUB_RUN_NUMBER:-1}}"

# Patch manual signing strictly on the Runner target's Release configuration so existing
# project.pbxproj signing settings are overridden without affecting CocoaPods or SwiftPM targets.
python3 - "$pbxproj" "$scheme" "$configuration" "$SIGN_IDENTITY" "$SIGN_TEAM" "$SIGN_PROFILE" <<'PY'
import json, re, subprocess, sys

pbx_path, scheme, config_name, identity, team, profile = sys.argv[1:7]
proj = json.loads(subprocess.check_output(['plutil', '-convert', 'json', '-o', '-', pbx_path]).decode())
objs = proj.get('objects', {})

target = None
for obj in objs.values():
    if obj.get('isa') == 'PBXNativeTarget' and obj.get('name') == scheme:
        target = obj
        break
if target is None:
    for obj in objs.values():
        if obj.get('isa') == 'PBXNativeTarget' and obj.get('productType') == 'com.apple.product-type.application':
            target = obj
            break
if target is None:
    sys.exit(f"Could not find iOS application target {scheme!r} in {pbx_path}")

cfg_ids = objs.get(target.get('buildConfigurationList', ''), {}).get('buildConfigurations', [])
cfg_id = None
for cid in cfg_ids:
    if objs.get(cid, {}).get('name') == config_name:
        cfg_id = cid
        break
if cfg_id is None:
    sys.exit(f"Could not find {config_name!r} build configuration on target {target.get('name')!r}")

with open(pbx_path, 'r', encoding='utf-8') as f:
    text = f.read()

cfg_pat = re.compile(
    r'(\b' + re.escape(cfg_id) + r'\b[^{]*\{[^}]*?buildSettings\s*=\s*\{)(.*?)(\n[ \t]*\};)',
    re.S,
)
match = cfg_pat.search(text)
if not match:
    sys.exit(f"Could not locate buildSettings block for configuration {cfg_id} in {pbx_path}")

body = match.group(2)
indent_m = re.search(r'\n([ \t]+)[A-Z"]', body)
indent = indent_m.group(1) if indent_m else '\t\t\t\t'

updates = [
    ('CODE_SIGN_STYLE', 'Manual'),
    ('CODE_SIGN_IDENTITY', f'"{identity}"'),
    ('"CODE_SIGN_IDENTITY[sdk=iphoneos*]"', f'"{identity}"'),
    ('DEVELOPMENT_TEAM', team),
    ('PROVISIONING_PROFILE_SPECIFIER', f'"{profile}"'),
]

for key, val in updates:
    line_pat = re.compile(r'^[ \t]*' + re.escape(key) + r'\s*=.*?;[ \t]*$', re.M)
    replacement = f'{indent}{key} = {val};'
    if line_pat.search(body):
        body = line_pat.sub(lambda _, r=replacement: r, body)
    else:
        body += f'\n{replacement}'

new_text = text[:match.start(2)] + body + text[match.end(2):]
with open(pbx_path, 'w', encoding='utf-8') as f:
    f.write(new_text)
PY

plutil -lint "$pbxproj" >/dev/null

echo "=== Archiving and signing with Xcode ==="
xcodebuild archive \
  -workspace "$workspace" \
  -scheme "$scheme" \
  -configuration "$configuration" \
  -destination 'generic/platform=iOS' \
  -archivePath "$work/Runner.xcarchive" \
  -derivedDataPath "$work/derived-data"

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

ipa=''
for candidate in "$work"/out/*.ipa; do
  if [ -f "$candidate" ]; then
    ipa="$candidate"
    break
  fi
done
if [ -z "$ipa" ]; then
  stop "Signed IPA was not created" "xcodebuild -exportArchive finished without writing a .ipa file to $work/out."
fi

mv -f "$ipa" build/ipa/App.ipa
if [ -d "$work/Runner.xcarchive/dSYMs" ]; then
  ditto -c -k --keepParent "$work/Runner.xcarchive/dSYMs" build/ipa/dSYMs.zip
fi
ls -lh build/ipa
