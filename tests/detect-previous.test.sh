#!/usr/bin/env bash
set -euo pipefail
SCRIPT="$(cd "$(dirname "$0")/.." && pwd)/scripts/detect-previous.sh"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
export T

mkdir -p "$T/bin"
cat > "$T/bin/gh" <<'GH'
#!/usr/bin/env bash
case "$*" in
  *"/reviews"*submitted_at*) [ -z "$REVIEWED" ] || echo "2026-01-01T00:00:00Z" ;;
  *"/reviews"*commit_id*) echo "$REVIEWED" ;;
  *"/reviews"*body*) [ -z "$REVIEWED" ] || echo "Verdict: approve" ;;
  "pr view"*headRefOid*) git rev-parse HEAD ;;
  "pr view"*baseRefName*) echo main ;;
  "api graphql"*) git rev-list "$REVIEWED..HEAD" ;;
  "api repos/x/y/commits/"*)
    [ -z "${LOOKUP_FAILS:-}" ] || exit 1
    git show --format= --name-only "${2##*/}" | jq -Rn '{files: [inputs | select(. != "") | {filename: .}], commit: {message: "change"}}' ;;
  "pr comment"*) echo "$*" >> "$T/gh.log" ;;
esac
GH
chmod +x "$T/bin/gh"

fail() { echo "FAIL: $*"; cat "$T/out"; exit 1; }
detect() {
  : > "$T/out"; : > "$T/gh.log"
  env PATH="$T/bin:$PATH" GITHUB_OUTPUT="$T/out" GITHUB_RUN_ID=1 PR_NUMBER=1 REPO=x/y EVENT_TYPE=pull_request SKIP_IF_ALREADY_REVIEWED=true "$@" bash "$SCRIPT" > /dev/null || fail "exited non-zero: $*"
}
skips() { grep -q '^skipped=true$' "$T/out" && grep -q 'Skipping review' "$T/gh.log" || fail "$1: should skip"; }
reviews() { ! grep -q '^skipped=' "$T/out" && [ ! -s "$T/gh.log" ] || fail "$1: should not skip"; }

git init -q --bare -b main "$T/origin"
git init -q -b main "$T/repo"
cd "$T/repo"
git config user.name test; git config user.email test@example.com
git remote add origin "$T/origin"
echo base > base.txt; git add .; git commit -qm base; git push -q origin main
git checkout -qb feature
echo one > feature.txt; git add .; git commit -qm feature
APPROVED=$(git rev-parse HEAD)

detect REVIEWED=
reviews "first review"
grep -q '^has_previous=false$' "$T/out" || fail "first review: wrong has_previous"

detect REVIEWED="$APPROVED"
skips "same HEAD"

detect REVIEWED="$APPROVED" SKIP_IF_ALREADY_REVIEWED=false
reviews "same HEAD, skip off"

detect REVIEWED="$APPROVED" EVENT_TYPE=issue_comment
reviews "same HEAD, comment trigger"

git commit -q --allow-empty -m empty
detect REVIEWED="$APPROVED"
skips "empty commit"

detect REVIEWED="$APPROVED" LOOKUP_FAILS=1
reviews "failed commit lookup"

git checkout -q main; echo more >> base.txt; git commit -qam "base change"; git push -q origin main
git checkout -q feature; git merge -q --no-edit main
detect REVIEWED="$APPROVED"
skips "base merge"

echo two >> feature.txt; git commit -qam "feature change"
detect REVIEWED="$APPROVED"
reviews "relevant commit"
grep -q "^$(git rev-parse --short=7 HEAD) change$" "$T/out" || fail "relevant commit: not listed"

echo PASS
