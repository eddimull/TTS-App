#!/usr/bin/env bash
# Fail when pubspec.yaml's version is not above the version already taken on
# the App Store.
#
# The iOS Build workflow uploads every push to main to TestFlight under the
# pubspec version, and Apple rejects an upload whose CFBundleShortVersionString
# is not higher than the version already approved. A published GitHub release
# has been submitted to the stores by release-deploy.yml, so its version counts
# as taken even before Apple approves it. The App Store lookup is best effort:
# it catches a version live in the store that no release here accounts for.
#
# Usage: check_version_bump.sh [pubspec.yaml]
# Needs `gh` authenticated (GH_TOKEN) and run inside the repository.
set -euo pipefail

PUBSPEC="${1:-pubspec.yaml}"
BUNDLE_ID="band.tts.mate"

pubspec_full="$(sed -n 's/^version: *//p' "$PUBSPEC" | head -1 | tr -d '"'"'"' ')"
pubspec_ver="${pubspec_full%%+*}"
if ! [[ "$pubspec_ver" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "::error file=${PUBSPEC}::Could not read an X.Y.Z version from ${PUBSPEC} (got '${pubspec_full}')."
  exit 1
fi

repo_path="repos/{owner}/{repo}"
[ -n "${GITHUB_REPOSITORY:-}" ] && repo_path="repos/${GITHUB_REPOSITORY}"
latest_tag="$(gh api "${repo_path}/releases/latest" --jq .tag_name 2>/dev/null || true)"
# On an API error gh prints the error body; keep only a real vX.Y.Z tag.
[[ "$latest_tag" =~ ^v?[0-9]+\.[0-9]+\.[0-9]+$ ]] || latest_tag=""
release_ver="${latest_tag#v}"

store_ver="$(curl -fsS --max-time 15 "https://itunes.apple.com/lookup?bundleId=${BUNDLE_ID}" 2>/dev/null \
  | python3 -c 'import sys, json
try:
    print(json.load(sys.stdin)["results"][0]["version"])
except Exception:
    print("")' 2>/dev/null || true)"

echo "pubspec.yaml version:   ${pubspec_full}"
echo "Latest GitHub release:  ${latest_tag:-none found}"
echo "App Store (live):       ${store_ver:-lookup failed}"

taken=""
source=""
for candidate in "release:${release_ver}" "store:${store_ver}"; do
  v="${candidate#*:}"
  [[ "$v" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || continue
  if [ -z "$taken" ] || [ "$(printf '%s\n%s\n' "$taken" "$v" | sort -V | tail -1)" != "$taken" ]; then
    taken="$v"
    if [ "${candidate%%:*}" = "release" ]; then source="release v${v}"; else source="live on the App Store"; fi
  fi
done

if [ -z "$taken" ]; then
  echo "::error::Could not read the latest GitHub release or the App Store version to compare against."
  exit 1
fi

highest="$(printf '%s\n%s\n' "$pubspec_ver" "$taken" | sort -V | tail -1)"
if [ "$pubspec_ver" = "$taken" ] || [ "$highest" != "$pubspec_ver" ]; then
  IFS=. read -r maj min pat <<<"$taken"
  build="${pubspec_full#*+}"
  [[ "$build" =~ ^[0-9]+$ ]] || build=0
  next="${maj}.${min}.$((pat + 1))+$((build + 1))"
  msg="pubspec.yaml version ${pubspec_ver} is not above ${taken} (${source}), so the iOS upload after merging would be rejected. Bump 'version:' in pubspec.yaml to ${next}."
  echo "::error file=${PUBSPEC}::${msg}"
  if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
    printf '### Version bump needed\n\n%s\n' "$msg" >> "$GITHUB_STEP_SUMMARY"
  fi
  exit 1
fi

echo "OK: ${pubspec_ver} is above ${taken} (${source})."
