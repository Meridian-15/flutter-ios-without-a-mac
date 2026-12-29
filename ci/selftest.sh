#!/bin/bash
# Self-tests ci/secrets.sh, ci/sign-in.sh, ci/archive.sh, ci/upload.sh, ci/clean.sh,
# ci/xcode.sh, ci/test.sh, and ci/simulator.sh with synthetic OpenSSL certificates and
# stand-in tools. Needs no Apple account and no Flutter SDK.
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1
box="$(mktemp -d "${TMPDIR:-/tmp}/selftest.XXXXXX")"
trap 'rm -rf "${box:?}"' EXIT
before="$(security list-keychains -d user)"
openssl=/usr/bin/openssl

certificate() {
  printf '[req]\ndistinguished_name=d\nx509_extensions=x\nprompt=no\n[d]\nCN=Apple Distribution: %s (TEAM123456)\n[x]\nkeyUsage=critical,digitalSignature\nextendedKeyUsage=critical,codeSigning\nbasicConstraints=CA:false\n' "$1" > "$box/$1.cnf"
  "$openssl" req -x509 -newkey rsa:2048 -nodes -days 30 -config "$box/$1.cnf" -keyout "$box/$1.key" -out "$box/$1.pem" 2>/dev/null
  "$openssl" x509 -in "$box/$1.pem" -outform der -out "$box/$1.der"
  "$openssl" pkcs12 -export -inkey "$box/$1.key" -in "$box/$1.pem" -out "$box/$1.p12" -passout pass:right
}

profile() {
  cat > "$box/$1.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict>
<key>Name</key><string>Profile $1</string><key>UUID</key><string>$(uuidgen)</string><key>ExpirationDate</key><date>$3</date>
<key>IsXcodeManaged</key><${5:-false}/>
<key>TeamIdentifier</key><array><string>TEAM123456</string></array><key>DeveloperCertificates</key><array><data>$(base64 -i "$box/$4.der")</data></array>
<key>Entitlements</key><dict><key>application-identifier</key><string>TEAM123456.$2</string><key>get-task-allow</key><false/></dict></dict></plist>
PLIST
  "$openssl" smime -sign -nodetach -binary -outform der -signer "$box/$4.pem" -inkey "$box/$4.key" -in "$box/$1.plist" -out "$box/$1.mobileprovision" 2>/dev/null
}

certificate ours & certificate other & wait
profile good com.example.flutterIosWithoutMac 2099-01-01T00:00:00Z ours
profile old com.example.flutterIosWithoutMac 2020-01-01T00:00:00Z ours
profile elsewhere com.example.other 2099-01-01T00:00:00Z ours
profile managed com.example.flutterIosWithoutMac 2099-01-01T00:00:00Z ours true
profile stranger com.example.flutterIosWithoutMac 2099-01-01T00:00:00Z other
"$openssl" pkcs12 -export -nokeys -in "$box/ours.pem" -out "$box/nokey.p12" -passout pass:right

code() { if [ -n "$1" ]; then base64 -i "$box/$1"; fi; }
run() {
  local at="$box/$1"; shift
  mkdir -p "$at/temp" "$at/keep" "$at/profiles"
  GITHUB_RUN_ID="self${at##*/}" GITHUB_RUN_ATTEMPT=1 GITHUB_JOB=job RUNNER_TEMP="$at/temp" CI_KEEP="$at/keep" CI_PROFILES="$at/profiles" \
    GITHUB_ENV="$at/env" GITHUB_STEP_SUMMARY="$at/summary" "$@" > "$at/log" 2>&1
}
ok() { echo "ok      $1"; }
no() { printf 'NOT OK  %s\n%s\n' "$1" "$(sed 's/^/        /' "${2:-/dev/null}")"; touch "$box/failed"; }
refuses() {
  if CERTIFICATE_P12="$(code "$3")" CERTIFICATE_PASSWORD="$4" PROVISIONING_PROFILE="$(code "$5")" run "$2" ci/sign-in.sh; then
    no "$1: it went on" "$box/$2/log"
  elif grep -q "$6" "$box/$2/log" && grep -q "$6" "$box/$2/summary"; then
    ok "$1"
  else
    no "$1: unexpected output" "$box/$2/log"
  fi
  run "$2" ci/clean.sh after || no "$1: cleanup failed" "$box/$2/log"
}
signs() { cp /bin/echo "$1/tool" && codesign --force --sign "$2" --keychain "$3" "$1/tool" 2>&1; }

works() {
  local at="$box/works" chain identity said
  CERTIFICATE_P12="$(code ours.p12)" CERTIFICATE_PASSWORD=right PROVISIONING_PROFILE="$(code good.mobileprovision)" run works ci/sign-in.sh || { no "valid secrets: reads bundle ID from project.pbxproj and signs" "$at/log"; return; }
  chain="$at/temp/ios-build-selfworks-1-job.keychain-db"
  identity="$(sed -n 's/^SIGN_IDENTITY=//p' "$at/env")"
  if [ -e "$at/temp/ios-build-selfworks-1-job.p12" ] || [ -e "$at/temp/ios-build-selfworks-1-job.mobileprovision" ]; then
    no "sign-in removes decoded temp secret files right away" "$at/log"
  else
    ok "sign-in removes decoded temp secret files right away"
  fi
  if said="$(signs "$at" "$identity" "$chain")" && codesign --verify "$at/tool"; then ok "valid secrets: signs with isolated keychain"; else no "valid secrets: signs ($said)" "$at/log"; fi
  if grep -q '^SIGN_BUNDLE_ID=com.example.flutterIosWithoutMac$' "$at/env"; then ok "reads bundle ID from ios/Runner.xcodeproj/project.pbxproj"; else no "bundle ID read" "$at/env"; fi
  said="$(security show-keychain-info "$chain" 2>&1)"
  if [[ "$said" == *timeout=21600s* ]]; then ok "keychain stays unlocked for six hours"; else no "keychain timeout" "$at/log"; fi
  if [ "$(find "$at/profiles" -name '*.mobileprovision' | wc -l | tr -d ' ')" = 1 ] && grep -q '^SIGN_METHOD=app-store-connect$' "$at/env"; then ok "profile installed for Xcode"; else no "profile install" "$at/log"; fi
  run works ci/clean.sh after || no "cleanup after signing" "$at/log"
  if [ -z "$(find "$at/temp" "$at/profiles" "$at/keep" -type f)" ]; then ok "cleanup leaves nothing behind"; else no "leftovers remain" "$at/log"; fi
}

stays() {
  local at="$box/stays" uuid
  uuid="$(plutil -extract UUID raw "$box/good.plist")"
  mkdir -p "$at/profiles" && cp "$box/good.mobileprovision" "$at/profiles/$uuid.mobileprovision"
  CERTIFICATE_P12="$(code ours.p12)" CERTIFICATE_PASSWORD=right PROVISIONING_PROFILE="$(code good.mobileprovision)" run stays ci/sign-in.sh && run stays ci/clean.sh after
  if [ -e "$at/profiles/$uuid.mobileprovision" ]; then ok "pre-existing profile stays"; else no "pre-existing profile removed" "$at/log"; fi
}

old() {
  local at="$box/old"
  mkdir -p "$at/keep/derived-data" "$at/profiles"
  echo ABC-1 > "$at/keep/profile-9-1-job"
  touch "$at/profiles/ABC-1.mobileprovision" "$at/profiles/MINE.mobileprovision" "$at/keep/since"
  touch -t 202601010000 "$at/keep/profile-9-1-job" "$at/keep/since"
  run old ci/clean.sh before
  if [ ! -e "$at/keep/derived-data" ] && [ ! -e "$at/profiles/ABC-1.mobileprovision" ] && [ -e "$at/profiles/MINE.mobileprovision" ]; then ok "old leftovers removed, unrelated files stay"; else no "stale cleanup" "$at/log"; fi
}

xcodes() {
  local at="$box/xcodes" one name
  mkdir -p "$at/apps"
  for one in 26.6 27.1 27.2 27.10 "27.11 Release_Candidate"; do
    name="$at/apps/Xcode_${one// /_}.app"
    mkdir -p "$name/Contents/Developer"
    plutil -create xml1 "$name/Contents/version.plist"
    plutil -insert CFBundleShortVersionString -string "${one%% *}" "$name/Contents/version.plist"
  done
  ln -s "$at/apps/Xcode_27.11_Release_Candidate.app" "$at/apps/Xcode_27.11.app"
  if CI_APPLICATIONS="$at/apps" run xcodes ci/xcode.sh 27 && grep -q 'Xcode_27.10.app/Contents/Developer' "$at/env"; then ok "picks newest finished Xcode 27"; else no "xcode 27 pick" "$at/log"; fi
  if CI_APPLICATIONS="$at/apps" run xcodes ci/xcode.sh 28; then no "missing Xcode 28 should fail" "$at/log"; elif grep -q "There's no Xcode 28 on this Mac" "$at/log"; then ok "missing Xcode 28 reports clear message"; else no "missing Xcode 28 message" "$at/log"; fi
}

upload_checks() {
  if CERTIFICATE_P12=a CERTIFICATE_PASSWORD=b PROVISIONING_PROFILE=c run upload ci/secrets.sh upload; then
    no "missing upload secrets should fail" "$box/upload/log"
  elif grep -q 'missing: APP_STORE_KEY, APP_STORE_KEY_ID, APP_STORE_ISSUER_ID$' "$box/upload/log" && run upload env CERTIFICATE_P12=a CERTIFICATE_PASSWORD=b PROVISIONING_PROFILE=c ci/secrets.sh; then
    ok "missing TestFlight secrets named plainly"
  else
    no "missing TestFlight secrets message" "$box/upload/log"
  fi

  local at="$box/upload_run"
  mkdir -p "$at/work/build/ipa" "$at/bin" "$at/temp" "$at/keep" "$at/profiles"
  printf 'fakeipa' > "$at/work/build/ipa/App.ipa"
  cat > "$at/bin/xcrun" <<'FAKE'
#!/bin/bash
[ -f "$API_PRIVATE_KEYS_DIR/AuthKey_KEY1234567.p8" ] || exit 2
if grep -q $'\r' "$API_PRIVATE_KEYS_DIR/AuthKey_KEY1234567.p8"; then exit 3; fi
echo "uploaded $*"
FAKE
  chmod +x "$at/bin/xcrun"
  local upload_script="$PWD/ci/upload.sh"
  if (cd "$at/work" && PATH="$at/bin:$PATH" APP_STORE_KEY="bm90LWEtcGVt" APP_STORE_KEY_ID="KEY1234567" APP_STORE_ISSUER_ID="ISS-1" RUNNER_TEMP="$at/temp" "$upload_script" > "$at/bad.log" 2>&1); then
    no "upload refuses base64 APP_STORE_KEY" "$at/bad.log"
  elif grep -q "isn't a raw .p8 private key" "$at/bad.log"; then
    ok "upload refuses base64 APP_STORE_KEY"
  else
    no "upload refuses base64 APP_STORE_KEY" "$at/bad.log"
  fi
  local crlf_key
  crlf_key="$(printf '%s\r\n%s\r\n%s\r\n' '-----BEGIN PRIVATE KEY-----' 'ABC' '-----END PRIVATE KEY-----')"
  if (cd "$at/work" && PATH="$at/bin:$PATH" APP_STORE_KEY="$crlf_key" APP_STORE_KEY_ID=" KEY1234567 " APP_STORE_ISSUER_ID=" ISS-1 " RUNNER_TEMP="$at/temp" "$upload_script" > "$at/ok.log" 2>&1) \
    && grep -q -- '--api-key KEY1234567 --api-issuer ISS-1' "$at/ok.log"; then
    ok "upload strips Windows CRLF and trims key/issuer IDs"
  else
    no "upload CRLF/trim handling" "$at/ok.log"
  fi
}

real_app_checks() {
  local at="$box/realapp"
  mkdir -p "$at/ios/Runner.xcodeproj" "$at/work/ios/Runner.xcodeproj" "$at/work/ios/Runner.xcworkspace" "$at/bin" "$at/temp" "$at/keep" "$at/profiles"
  # Synthetic pbxproj with an extension target listed BEFORE Runner, plus pre-existing Automatic signing on Runner.
  cat > "$at/ios/Runner.xcodeproj/project.pbxproj" <<'PBX'
// !$*UTF8*$!
{
	archiveVersion = 1;
	objectVersion = 54;
	objects = {
		111111111111111111111111 /* WidgetExtension */ = {
			isa = PBXNativeTarget;
			buildConfigurationList = 111111111111111111111112;
			name = WidgetExtension;
			productType = "com.apple.product-type.app-extension";
		};
		111111111111111111111112 = {
			isa = XCConfigurationList;
			buildConfigurations = (111111111111111111111113);
		};
		111111111111111111111113 /* Release */ = {
			isa = XCBuildConfiguration;
			buildSettings = {
				CODE_SIGN_STYLE = Automatic;
				PRODUCT_BUNDLE_IDENTIFIER = com.example.realApp.WidgetExtension;
			};
			name = Release;
		};
		97C146ED1CF9000F007C117D /* Runner */ = {
			isa = PBXNativeTarget;
			buildConfigurationList = 97C147051CF9000F007C117D;
			name = Runner;
			productType = "com.apple.product-type.application";
		};
		97C147051CF9000F007C117D = {
			isa = XCConfigurationList;
			buildConfigurations = (97C147071CF9000F007C117D);
		};
		97C147071CF9000F007C117D /* Release */ = {
			isa = XCBuildConfiguration;
			buildSettings = {
				CODE_SIGN_STYLE = Automatic;
				DEVELOPMENT_TEAM = OLDTEAM999;
				PRODUCT_BUNDLE_IDENTIFIER = com.example.realApp;
				PROVISIONING_PROFILE_SPECIFIER = "";
			};
			name = Release;
		};
	};
}
PBX

  # 1. app_bundle_id picks Runner over earlier WidgetExtension target.
  local bid
  bid="$(CI_PBXPROJ="$at/ios/Runner.xcodeproj/project.pbxproj" bash -c '. ci/common.sh && app_bundle_id')"
  if [ "$bid" = "com.example.realApp" ]; then
    ok "app_bundle_id picks Runner target even when an extension appears earlier"
  else
    no "app_bundle_id with extension (got: $bid)"
  fi

  # 2. check_ios_project catches missing GoogleService-Info.plist referenced in pbxproj.
  cp "$at/ios/Runner.xcodeproj/project.pbxproj" "$at/firebase.pbxproj"
  printf '\n/* GoogleService-Info.plist */\n' >> "$at/firebase.pbxproj"
  if (cd "$at" && CI_PBXPROJ="$at/firebase.pbxproj" bash -c ". \"$PWD/../../ci/common.sh\" 2>/dev/null || . \"$OLDPWD/ci/common.sh\"; check_ios_project" > "$at/fb.log" 2>&1); then
    no "check_ios_project catches missing Firebase GoogleService-Info.plist" "$at/fb.log"
  elif grep -q 'Missing ios/Runner/GoogleService-Info.plist' "$at/fb.log"; then
    ok "check_ios_project catches missing Firebase GoogleService-Info.plist"
  else
    no "check_ios_project missing Firebase message" "$at/fb.log"
  fi

  # 3. archive.sh dry-run: --no-codesign passed, target-only pbxproj patch, no global CODE_SIGN_STYLE, spaces in .ipa, pbxproj restored.
  cp "$at/ios/Runner.xcodeproj/project.pbxproj" "$at/work/ios/Runner.xcodeproj/project.pbxproj"
  cp "$at/ios/Runner.xcodeproj/project.pbxproj" "$at/orig.pbxproj"
  cat > "$at/bin/flutter" <<'FAKE'
#!/bin/bash
echo "flutter $*" >> "$TEST_LOG"
FAKE
  cat > "$at/bin/xcodebuild" <<'FAKE'
#!/bin/bash
echo "xcodebuild $*" >> "$TEST_LOG"
if [ "$1" = archive ]; then
  cp ios/Runner.xcodeproj/project.pbxproj "$TEST_PATCHED"
  while [ $# -gt 0 ]; do
    if [ "$1" = "-archivePath" ]; then mkdir -p "$2/dSYMs"; fi
    shift
  done
elif [ "$1" = "-exportArchive" ]; then
  while [ $# -gt 0 ]; do
    if [ "$1" = "-exportPath" ]; then mkdir -p "$2"; printf 'ipa' > "$2/My App.ipa"; fi
    shift
  done
fi
FAKE
  chmod +x "$at/bin/flutter" "$at/bin/xcodebuild"
  local archive_script="$PWD/ci/archive.sh"
  cat > "$at/verify_patch.py" <<'PY'
import json, subprocess, sys
d = json.loads(subprocess.check_output(['plutil', '-convert', 'json', '-o', '-', sys.argv[1]]).decode())['objects']
runner = d['97C147071CF9000F007C117D']['buildSettings']
widget = d['111111111111111111111113']['buildSettings']
assert runner['CODE_SIGN_STYLE'] == 'Manual', runner
assert runner['CODE_SIGN_IDENTITY'] == 'AABBCC112233', runner
assert runner['CODE_SIGN_IDENTITY[sdk=iphoneos*]'] == 'AABBCC112233', runner
assert runner['DEVELOPMENT_TEAM'] == 'TEAM123456', runner
assert runner['PROVISIONING_PROFILE_SPECIFIER'] == 'UUID-1234', runner
assert widget['CODE_SIGN_STYLE'] == 'Automatic', widget
assert 'PROVISIONING_PROFILE_SPECIFIER' not in widget, widget
PY
  if (cd "$at/work" && PATH="$at/bin:$PATH" TEST_LOG="$at/cmd.log" TEST_PATCHED="$at/patched.pbxproj" \
    SIGN_IDENTITY=AABBCC112233 SIGN_TEAM=TEAM123456 SIGN_PROFILE=UUID-1234 SIGN_BUNDLE_ID=com.example.realApp SIGN_METHOD=app-store-connect \
    GITHUB_RUN_ID=selfarch GITHUB_RUN_ATTEMPT=1 GITHUB_JOB=ship GITHUB_RUN_NUMBER=42 RUNNER_TEMP="$at/temp" CI_KEEP="$at/keep" CI_PROFILES="$at/profiles" \
    "$archive_script" > "$at/arch.log" 2>&1) \
    && grep -q -- 'flutter build ios --release --no-codesign --config-only --build-number=42' "$at/cmd.log" \
    && ! grep -q 'CODE_SIGN_STYLE=Manual' "$at/cmd.log" \
    && plutil -lint "$at/patched.pbxproj" >/dev/null \
    && python3 "$at/verify_patch.py" "$at/patched.pbxproj" \
    && cmp -s "$at/orig.pbxproj" "$at/work/ios/Runner.xcodeproj/project.pbxproj" \
    && [ -s "$at/work/build/ipa/App.ipa" ] && [ -s "$at/work/build/ipa/dSYMs.zip" ]; then
    ok "archive.sh uses --no-codesign, patches Runner target only, handles spaced .ipa, and restores pbxproj"
  else
    no "archive.sh target-only signing dry-run" "$at/arch.log"
  fi

  # 4. test.sh skips flutter test cleanly when test/ has no *_test.dart files.
  mkdir -p "$at/notest"
  local test_script="$PWD/ci/test.sh"
  if (cd "$at/notest" && PATH="$at/bin:$PATH" TEST_LOG="$at/test.log" "$test_script" > "$at/test.out" 2>&1) \
    && grep -q 'skipping flutter test' "$at/test.out" \
    && ! grep -q 'flutter test' "$at/test.log"; then
    ok "test.sh skips flutter test when no *_test.dart exists"
  else
    no "test.sh empty test dir handling" "$at/test.out"
  fi
}

simulator() {
  local at="$box/sim"
  mkdir -p "$at/bin" "$at/work/ios/Runner.xcodeproj"
  cp ios/Runner.xcodeproj/project.pbxproj "$at/work/ios/Runner.xcodeproj/project.pbxproj"
  cat > "$at/bin/flutter" <<'FAKE'
#!/bin/bash
mkdir -p "build/ios/iphonesimulator/My App.app"
plutil -create xml1 "build/ios/iphonesimulator/My App.app/Info.plist"
plutil -insert CFBundleIdentifier -string com.example.flutterIosWithoutMac "build/ios/iphonesimulator/My App.app/Info.plist"
plutil -insert CFBundleExecutable -string "My App" "build/ios/iphonesimulator/My App.app/Info.plist"
FAKE
  cat > "$at/bin/xcrun" <<'FAKE'
#!/bin/bash
if [ "$1" = simctl ] && [ "$2" = list ]; then
  cat <<'OUT'
== Devices ==
-- iOS 26.2 --
    iPhone 17 (00000000-0000-0000-0000-000000000262) (Shutdown)
-- iOS 26.5 --
    iPhone 17 Pro (00000000-0000-0000-0000-000000000265) (Shutdown)
-- watchOS 26.5 --
    Apple Watch SE 3 (00000000-0000-0000-0000-00000000A7C4) (Shutdown)
OUT
elif [ "$1" = simctl ] && [ "$2" = io ]; then
  out="${@: -1}"
  python3 - "$out" <<'PY'
import struct, sys, zlib
w, h = 40, 40
def chunk(t, d): return struct.pack('>I', len(d)) + t + d + struct.pack('>I', zlib.crc32(t + d) & 0xffffffff)
ihdr = struct.pack('>IIBBBBB', w, h, 8, 2, 0, 0, 0)
rows = b''.join(bytes([0]) + b''.join(bytes([(x * 6) % 256, (y * 6) % 256, 128]) for x in range(w)) for y in range(h))
with open(sys.argv[1], 'wb') as f:
    f.write(b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', ihdr) + chunk(b'IDAT', zlib.compress(rows)) + chunk(b'IEND', b''))
PY
elif [ "$1" = simctl ] && [ "$2" = launch ]; then
  echo "com.example.flutterIosWithoutMac: 12345"
fi
FAKE
  printf '#!/bin/bash\nexit 0\n' > "$at/bin/sleep"
  chmod +x "$at"/bin/*
  local script_path="$PWD/ci/simulator.sh"
  mkdir -p "$at/temp" "$at/keep" "$at/profiles"
  if (cd "$at/work" && PATH="$at/bin:$PATH" GITHUB_RUN_ID=selfsim GITHUB_RUN_ATTEMPT=1 GITHUB_JOB=simulator RUNNER_TEMP="$at/temp" CI_KEEP="$at/keep" CI_PROFILES="$at/profiles" GITHUB_ENV="$at/env" GITHUB_STEP_SUMMARY="$at/summary" "$script_path" > "$at/log" 2>&1) \
    && [ -s "$at/work/build/simulator.png" ] \
    && grep -q 'iPhone 17 Pro (iOS 26.5, 00000000-0000-0000-0000-000000000265)' "$at/log" \
    && grep -q 'First rendered frame detected' "$at/log"; then
    ok "simulator script handles spaced app names, picks newest iPhone, detects rendered PNG, and saves screenshot"
  else
    no "simulator script dry-run" "$at/log"
  fi
}

refuses 'no secrets: names all three' none '' '' '' 'CERTIFICATE_P12, CERTIFICATE_PASSWORD, PROVISIONING_PROFILE' &
refuses 'one secret missing: names that one' one ours.p12 '' good.mobileprovision 'missing: CERTIFICATE_PASSWORD$' &
refuses 'wrong password' wrong ours.p12 wrong good.mobileprovision "can't open the certificate" &
refuses 'certificate without private key' nokey nokey.p12 right good.mobileprovision 'private key is missing' &
refuses 'expired profile' expired ours.p12 right old.mobileprovision 'profile has expired' &
refuses 'profile for another bundle ID' elsewhere ours.p12 right elsewhere.mobileprovision "It's for com.example.other" &
refuses 'Xcode-managed profile' managed ours.p12 right managed.mobileprovision 'Xcode manages this profile' &
refuses 'profile for another certificate' stranger ours.p12 right stranger.mobileprovision "don't belong together" &
refuses 'invalid profile data' junk ours.p12 right ours.der "isn't a valid profile" &
upload_checks & works & stays & old & xcodes & real_app_checks & simulator &
wait

if [ "$(security list-keychains -d user)" = "$before" ]; then
  ok "macOS keychain list restored"
else
  no "macOS keychain list changed"
fi
if [ -e "$box/failed" ]; then exit 1; fi
