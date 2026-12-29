#!/bin/bash
# Leaves the Mac clean. Runs before a build for leftovers from crashed runs, and after it.
#   ci/clean.sh before     remove stale leftovers only
#   ci/clean.sh after      also remove this run's keychain and temporary profile
set -euo pipefail
# shellcheck source=ci/common.sh
. "$(dirname "$0")/common.sh"
trap unlock_list EXIT
when="${1:-after}" days="${CI_KEEP_DAYS:-7}"

take_profile() {
  local uuid
  uuid="$(cat "$1")"
  if [[ "$uuid" =~ ^[0-9A-Za-z-]+$ ]]; then
    rm -f "${PROFILES:?}/${uuid:?}.mobileprovision"
    echo "Removed provisioning profile $uuid"
  fi
  rm -f "${1:?}"
}

if [ "$when" = after ]; then
  if [ -e "$KEYCHAIN" ]; then
    lock_list
    if security delete-keychain "$KEYCHAIN" 2>/dev/null; then
      echo "Removed this run's temporary keychain"
    else
      rm -f "${KEYCHAIN:?}"
    fi
    unlock_list
  fi
  if [ -e "$KEEP/profile-$RUN" ]; then take_profile "$KEEP/profile-$RUN"; fi
  for ending in p12 plist mobileprovision; do rm -f "${TEMP:?}/ios-build-${RUN:?}.$ending"; done
fi

if [ -d "$KEEP" ]; then
  while IFS= read -r note; do take_profile "$note"; done < <(find "$KEEP" -maxdepth 1 -name 'profile-*' -mmin +360)
  if [ -d "$KEEP/derived-data" ]; then
    if [ ! -e "$KEEP/since" ]; then touch "$KEEP/since"; fi
    if [ -n "$(find "$KEEP/since" -mtime +"$days")" ]; then
      echo "Removed derived data older than $days days: $(du -sh "$KEEP/derived-data" | cut -f1)"
      rm -rf "${KEEP:?}/derived-data" "${KEEP:?}/since"
    fi
  fi
fi

lock_list
stay=() gone=0
while IFS= read -r line; do
  case "$line" in
    '') ;;
    */ios-build-*.keychain-db)
      if [ -e "$line" ] && [ -z "$(find "$line" -mmin +360)" ]; then
        stay+=("$line")
      else
        rm -f "${line:?}"
        gone=1
      fi
      ;;
    *) stay+=("$line") ;;
  esac
done < <(listed_keychains)
if [ "$gone" = 1 ]; then
  security list-keychains -d user -s ${stay[@]+"${stay[@]}"}
  echo "Removed stale CI keychains from the macOS search list"
fi
unlock_list

df -h "$HOME" | awk 'NR == 2 {print $4 " free on this Mac"}'
