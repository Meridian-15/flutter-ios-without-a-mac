# shellcheck shell=bash disable=SC2034
# Shared helpers for the CI scripts. Works with macOS bash 3.2 and Linux bash.

# Everything a build caches on a self-hosted Mac lives in one folder outside the checkout.
KEEP="${CI_KEEP:-${RUNNER_WORKSPACE:-$PWD/build}/flutter-ios}"
# Emptied by the runner after every job.
TEMP="${RUNNER_TEMP:-${TMPDIR:-/tmp}}"
TEMP="${TEMP%/}"
# Unique per run so two runners on one Mac do not collide.
RUN="${GITHUB_RUN_ID:-local}-${GITHUB_RUN_ATTEMPT:-1}"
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

# Reads the Flutter app's iOS bundle ID from project.pbxproj unless CI_BUNDLE_ID is set.
app_bundle_id() {
  if [ -n "${CI_BUNDLE_ID:-}" ]; then
    printf '%s' "$CI_BUNDLE_ID"
    return 0
  fi
  local pbx="${CI_PBXPROJ:-ios/Runner.xcodeproj/project.pbxproj}"
  if [ ! -f "$pbx" ]; then
    return 1
  fi
  sed -n 's/^[[:space:]]*PRODUCT_BUNDLE_IDENTIFIER = \(.*\);$/\1/p' "$pbx" \
    | tr -d '"' \
    | grep -v '\.RunnerTests$' \
    | head -1
}

# Keychains in the user search list, one per line.
listed_keychains() {
  security list-keychains -d user | sed -e 's/^[[:space:]]*"//' -e 's/"[[:space:]]*$//'
}

# Serializes keychain list edits when two runners share one Mac.
LIST_LOCK="${TMPDIR:-/tmp}/ios-build-list.lock"
lock_list() {
  local tries=0
  until mkdir "$LIST_LOCK" 2>/dev/null || [ "$tries" -ge 100 ]; do
    tries=$((tries + 1))
    sleep 0.1
  done
}
unlock_list() { rmdir "$LIST_LOCK" 2>/dev/null || true; }
