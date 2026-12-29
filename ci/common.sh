# shellcheck shell=bash disable=SC2034
# Shared helpers for the CI scripts. Works with macOS bash 3.2 and Linux bash.

# Everything a build caches on a self-hosted Mac lives in one folder outside the checkout.
KEEP="${CI_KEEP:-${RUNNER_WORKSPACE:-$PWD/build}/flutter-ios}"
# Emptied by the runner after every job.
TEMP="${RUNNER_TEMP:-${TMPDIR:-/tmp}}"
TEMP="${TEMP%/}"
# Unique per run and job so parallel runners on one self-hosted Mac do not collide.
RUN="${GITHUB_RUN_ID:-local}-${GITHUB_RUN_ATTEMPT:-1}-${GITHUB_JOB:-job}"
KEYCHAIN="$TEMP/ios-build-$RUN.keychain-db"
# Where Xcode 16 and later look for provisioning profiles.
PROFILES="${CI_PROFILES:-$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles}"

# Prints a clear error in the log, as a GitHub annotation, and in the run summary.
stop() {
  local title="$1" text="$2"
  echo "::error title=$title::${text%%$'\n'*}"
  printf '\n%s\n\n%s\n' "$title" "$text" >&2
  if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
    printf '### %s\n\n%s\n' "$title" "$text" >> "$GITHUB_STEP_SUMMARY"
  fi
  exit 1
}

# Passes an environment variable to subsequent workflow steps.
tell() {
  if [ -n "${GITHUB_ENV:-}" ]; then
    echo "$1=$2" >> "$GITHUB_ENV"
  else
    echo "$1=$2"
  fi
}

# Checks that the iOS project exists and catches gitignored Firebase config before a long build.
check_ios_project() {
  local pbx="${CI_PBXPROJ:-ios/Runner.xcodeproj/project.pbxproj}"
  if [ ! -f "$pbx" ]; then
    stop "Missing ios/Runner.xcodeproj" "Commit your ios/ folder first. If you created this project without iOS, run \`flutter create --platforms=ios .\` on Windows or Linux and commit ios/."
  fi
  if grep -q 'GoogleService-Info\.plist' "$pbx" && ! find ios -name 'GoogleService-Info.plist' -print -quit 2>/dev/null | grep -q .; then
    stop "Missing ios/Runner/GoogleService-Info.plist" "Your Xcode project references GoogleService-Info.plist, which isn't in this checkout (it is often listed in .gitignore). Commit it if safe for your repo, or decode it from a GitHub secret before building."
  fi
}

# Finds the built .app bundle in a Flutter output directory (handles spaces and renamed PRODUCT_NAME).
find_app_bundle() {
  local dir="$1" found='' count=0 candidate=''
  if [ -d "$dir/Runner.app" ]; then
    printf '%s' "$dir/Runner.app"
    return 0
  fi
  if [ ! -d "$dir" ]; then
    return 1
  fi
  while IFS= read -r candidate; do
    [ -n "$candidate" ] || continue
    found="$candidate"
    count=$((count + 1))
  done < <(find "$dir" -maxdepth 1 -mindepth 1 -type d -name '*.app' | sort)
  if [ "$count" -eq 1 ]; then
    printf '%s' "$found"
    return 0
  fi
  return 1
}

# Reads the Flutter app target's iOS bundle ID from project.pbxproj unless CI_BUNDLE_ID is set.
app_bundle_id() {
  if [ -n "${CI_BUNDLE_ID:-}" ]; then
    printf '%s' "$CI_BUNDLE_ID"
    return 0
  fi
  local pbx="${CI_PBXPROJ:-ios/Runner.xcodeproj/project.pbxproj}"
  if [ ! -f "$pbx" ]; then
    return 1
  fi
  python3 - "$pbx" "${CI_SCHEME:-Runner}" "${CI_CONFIGURATION:-Release}" <<'PY'
import json, subprocess, sys

pbx, scheme, config_name = sys.argv[1:4]
proj = json.loads(subprocess.check_output(['plutil', '-convert', 'json', '-o', '-', pbx]).decode())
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
    sys.exit(1)

cfg_ids = objs.get(target.get('buildConfigurationList', ''), {}).get('buildConfigurations', [])
chosen = ''
for wanted in (config_name, None):
    for cid in cfg_ids:
        cfg = objs.get(cid, {})
        if wanted is not None and cfg.get('name') != wanted:
            continue
        bid = cfg.get('buildSettings', {}).get('PRODUCT_BUNDLE_IDENTIFIER', '')
        if isinstance(bid, str) and bid:
            chosen = bid.strip('"')
            break
    if chosen:
        break

if not chosen or '$(' in chosen or '${' in chosen:
    sys.exit(1)
sys.stdout.write(chosen)
PY
}

# Keychains in the user search list, one per line.
listed_keychains() {
  security list-keychains -d user | sed -e 's/^[[:space:]]*"//' -e 's/"[[:space:]]*$//'
}

# Serializes keychain list edits when two runners share one Mac.
LIST_LOCK="${TMPDIR:-/tmp}/ios-build-list.lock"
LIST_LOCKED=0
lock_list() {
  local tries=0
  until mkdir "$LIST_LOCK" 2>/dev/null || [ "$tries" -ge 100 ]; do
    tries=$((tries + 1))
    sleep 0.1
  done
  if [ "$tries" -lt 100 ]; then
    LIST_LOCKED=1
  fi
}
unlock_list() {
  if [ "${LIST_LOCKED:-0}" = 1 ]; then
    rmdir "$LIST_LOCK" 2>/dev/null || true
    LIST_LOCKED=0
  fi
}
