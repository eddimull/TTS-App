#!/usr/bin/env bash
# Is the version in pubspec.yaml still uploadable to App Store Connect?
#
# Apple rejects any upload whose CFBundleShortVersionString is not higher
# than the version already approved — and the iOS Build workflow uploads
# every push to main labelled with the pubspec version. This prints the
# pubspec version, the latest GitHub release, the version live on the App
# Store, the last iOS Build result, and a verdict.
#
# Usage: check_store_version.sh   (run from anywhere inside the repo)
set -euo pipefail

cd "$(git rev-parse --show-toplevel)"

BUNDLE_ID="band.tts.mate"
WORKFLOW="ios.yml"

pubspec_full="$(sed -n 's/^version: *//p' pubspec.yaml | head -1)"
pubspec_ver="${pubspec_full%%+*}"
pubspec_build="${pubspec_full#*+}"

# REST, not `gh release list` (GraphQL), so it also works where only `gh api`
# is allowed. A published release has been submitted to the stores by
# release-deploy.yml, so its version counts as taken even before Apple
# approves it or while it waits for manual release.
latest_tag="$(gh api 'repos/{owner}/{repo}/releases/latest' --jq .tag_name 2>/dev/null || true)"
release_ver="${latest_tag#v}"

lookup="$(curl -fsS --max-time 15 "https://itunes.apple.com/lookup?bundleId=${BUNDLE_ID}" 2>/dev/null || true)"
store_ver="$(printf '%s' "$lookup" | python3 -c 'import sys,json
try:
    d=json.load(sys.stdin); r=d["results"][0]; print(r["version"], r["currentVersionReleaseDate"])
except Exception: print("")' 2>/dev/null || true)"
store_version="${store_ver%% *}"
store_date="${store_ver#* }"

run_json="$(gh api "repos/{owner}/{repo}/actions/workflows/${WORKFLOW}/runs?branch=main&per_page=1" \
  --jq '[.workflow_runs[] | {databaseId: .id, conclusion, headSha: .head_sha}]' 2>/dev/null || echo '[]')"
run_id="$(printf '%s' "$run_json" | python3 -c 'import sys,json; r=json.load(sys.stdin); print(r[0]["databaseId"] if r else "")')"
run_concl="$(printf '%s' "$run_json" | python3 -c 'import sys,json; r=json.load(sys.stdin); print(r[0]["conclusion"] if r else "")')"
run_sha="$(printf '%s' "$run_json" | python3 -c 'import sys,json; r=json.load(sys.stdin); print(r[0]["headSha"][:7] if r else "")')"

echo "pubspec.yaml:        ${pubspec_ver}  (build ${pubspec_build})"
echo "Latest GitHub release: ${latest_tag:-?}"
if [ -n "$store_version" ]; then
  echo "App Store (live):    ${store_version}  released ${store_date}"
else
  echo "App Store (live):    lookup failed (offline, or app not found for ${BUNDLE_ID})"
fi
if [ -n "$run_id" ]; then
  echo "Last iOS Build (main): ${run_concl} @ ${run_sha}  (run ${run_id})"
  if [ "$run_concl" = "failure" ]; then
    reason="$(gh run view "$run_id" --log-failed 2>/dev/null | grep -o 'CFBundleShortVersionString \[[^]]*\][^.]*\.' | head -1 || true)"
    [ -n "$reason" ] && echo "  upload rejected: ${reason}"
  fi
fi
echo

# Verdict: pubspec must be strictly greater than both the live store version
# and the latest GitHub release (submitted, maybe not yet live).
taken=""
for v in "$store_version" "$release_ver"; do
  [ -n "$v" ] || continue
  taken="$(printf '%s\n%s\n' "$taken" "$v" | sed '/^$/d' | sort -V | tail -1)"
done
if [ -z "$taken" ]; then
  echo "VERDICT: unknown — could not read the App Store version or the latest release."
  exit 2
fi
source="the App Store version"
[ "$taken" = "$release_ver" ] && source="release v${release_ver}"
highest="$(printf '%s\n%s\n' "$pubspec_ver" "$taken" | sort -V | tail -1)"
if [ "$pubspec_ver" = "$taken" ] || [ "$highest" != "$pubspec_ver" ]; then
  IFS=. read -r maj min pat <<<"$taken"
  next="${maj}.${min}.$((pat + 1))"
  echo "VERDICT: BUMP NEEDED — ${pubspec_ver} is not above ${taken} (${source})."
  echo "         The next push to main will fail at upload. Bump pubspec.yaml to ${next}+$((pubspec_build + 1))."
  exit 1
fi
echo "VERDICT: OK — ${pubspec_ver} is above ${taken} (${source}); uploads will be accepted."
