#!/usr/bin/env bash
# Self-check for the already-reviewed skip path: bash tests/detect-previous.test.sh
set -euo pipefail
cd "$(dirname "$0")/.."
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT

mkdir -p "$T/bin"
cat > "$T/bin/gh" <<GH
#!/usr/bin/env bash
case "\$*" in
  *"pulls/1/reviews"*submitted_at*) echo "2026-10-29T17:00:00Z" ;;
  *"pulls/1/reviews"*commit_id*) echo "abc123" ;;
  *"pulls/1/reviews"*body*) echo "Verdict: approve" ;;
  "pr view"*headRefOid*) cat "$T/head" ;;
  "pr comment"*) echo "\$*" >> "$T/gh.log" ;;
esac
GH
chmod +x "$T/bin/gh"
detect() {
  : > "$T/out"; : > "$T/gh.log"
  env PATH="$T/bin:$PATH" GITHUB_OUTPUT="$T/out" PR_NUMBER=1 REPO=x/y EVENT_TYPE=pull_request "$@" bash scripts/detect-previous.sh > /dev/null
}

echo abc123 > "$T/head"
detect SKIP_IF_ALREADY_REVIEWED=true || { echo "FAIL skip exited non-zero"; exit 1; }
grep -q '^skipped=true$' "$T/out" || { echo "FAIL skip not reported"; cat "$T/out"; exit 1; }
grep -q 'Skipping review' "$T/gh.log" || { echo "FAIL skip comment not posted"; exit 1; }

detect SKIP_IF_ALREADY_REVIEWED=false
grep -q '^skipped=' "$T/out" && { echo "FAIL skipped with skip-if-already-reviewed off"; exit 1; }
[ -s "$T/gh.log" ] && { echo "FAIL commented with skip-if-already-reviewed off"; exit 1; }

echo "PASS"
