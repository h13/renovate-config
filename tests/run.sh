#!/usr/bin/env bash
# Resolved-config tests for the preset.
#
# Renders the fully resolved Renovate config (presets expanded) from
# default.json, then:
#   1. compares it against tests/snapshots/resolved-config.json
#      (run with --update to refresh the snapshot), and
#   2. asserts the policy invariants that past bugs violated.
#
# Requires: npx (Node.js), jq. Uses the renovate version pinned in
# .github/workflows/validate.yml so local runs match CI.
#
# Environment:
#   RENOVATE_TEST_VERSION  resolve with this renovate version instead of the
#                          pin (the canary workflow passes "latest")
#   SNAPSHOT_MODE=soft     a snapshot mismatch warns instead of failing;
#                          invariants still fail hard (used on renovate bump
#                          PRs, where the mismatch is the expected churn and
#                          snapshot-sync refreshes the file after merge)
# shellcheck disable=SC2016 # $-names in single-quoted assertions are jq variables
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SNAPSHOT="$ROOT/tests/snapshots/resolved-config.json"
SNAPSHOT_MODE="${SNAPSHOT_MODE:-hard}"
UPDATE=false
[ "${1:-}" = "--update" ] && UPDATE=true

pinned_version() { # pinned_version <depName> — reads the version pinned in validate.yml
  awk -v dep="depName=$1\$" '$0 ~ dep {getline; gsub(/[":]/,"",$2); print $2; exit}' \
    "$ROOT/.github/workflows/validate.yml"
}
RENOVATE_VERSION="${RENOVATE_TEST_VERSION:-$(pinned_version renovate)}"
OXFMT_VERSION="$(pinned_version oxfmt)"
if [ -z "$RENOVATE_VERSION" ] || [ -z "$OXFMT_VERSION" ]; then
  echo "FATAL: could not read pinned versions from validate.yml" >&2
  exit 1
fi
echo "renovate version: $RENOVATE_VERSION"

# ── Resolve config ──────────────────────────────────────────────────
# default.json is itself a valid repository config (extends only the
# renovate-internal config:best-practices), so resolving it directly
# tests the working-tree file with no remote fetch and no network.
WORKDIR="$(mktemp -d)"
trap 'rm -rf "$WORKDIR"' EXIT
cp "$ROOT/default.json" "$WORKDIR/renovate.json"

LOG="$WORKDIR/renovate-log.jsonl"
(
  cd "$WORKDIR"
  LOG_FORMAT=json npm_config_engine_strict=false \
    npx --yes --package "renovate@$RENOVATE_VERSION" -- \
    renovate --platform=local --dry-run=extract --print-config
) >"$LOG" 2>&1 || true # tolerated: engine-mismatch warnings exit non-zero

RESOLVED="$WORKDIR/resolved.json"
# -R + fromjson? skips the non-JSON lines npm/npx prints on a cold cache
# (CI always hits this; locally only the first run does).
jq -S -R 'fromjson?
          | select(.msg == "Full resolved config and hostRules including presets")
          | .config | del(.hostRules)' "$LOG" >"$RESOLVED"
if [ ! -s "$RESOLVED" ]; then
  echo "FATAL: could not extract resolved config from renovate output; log tail:" >&2
  tail -20 "$LOG" >&2
  exit 1
fi
# Canonical form = the repo's oxfmt style, so `oxfmt --check .` accepts the snapshot.
npx --yes "oxfmt@$OXFMT_VERSION" "$RESOLVED" >/dev/null 2>&1

# ── 1. Snapshot ─────────────────────────────────────────────────────
# A snapshot failure does not stop the run: the invariants below still
# report, so a renovate-bump diff and a real policy break are told apart.
fails=0
if $UPDATE; then
  mkdir -p "$(dirname "$SNAPSHOT")"
  cp "$RESOLVED" "$SNAPSHOT"
  echo "snapshot updated: ${SNAPSHOT#"$ROOT"/}"
elif [ ! -f "$SNAPSHOT" ]; then
  echo "FAIL: snapshot missing; run tests/run.sh --update" >&2
  fails=$((fails + 1))
elif ! diff -u "$SNAPSHOT" "$RESOLVED" >"$WORKDIR/snapshot.diff"; then
  if [ "$SNAPSHOT_MODE" = "soft" ]; then
    echo "WARN: resolved config differs from snapshot (soft mode; snapshot-sync refreshes it after merge):" >&2
    cat "$WORKDIR/snapshot.diff" >&2
  else
    echo "FAIL: resolved config differs from snapshot (tests/run.sh --update after reviewing):" >&2
    cat "$WORKDIR/snapshot.diff" >&2
    fails=$((fails + 1))
  fi
else
  echo "PASS: snapshot"
fi

# ── 2. Invariants ───────────────────────────────────────────────────
assert() { # assert <name> <jq-boolean-expression>
  if [ "$(jq "$2" "$RESOLVED")" = "true" ]; then
    echo "PASS: $1"
  else
    echo "FAIL: $1" >&2
    fails=$((fails + 1))
  fi
}

# A1 (#60): the last npm-scoped minimumReleaseAge rule must say 7 days,
# beating the 3 days that config:best-practices injects internally.
assert "A1 npm minimumReleaseAge resolves to 7 days" '
  [.packageRules[]
   | select((.matchDatasources // []) | index("npm"))
   | select(has("minimumReleaseAge"))]
  | last.minimumReleaseAge == "7 days"'

# A2 (#46): vulnerability overrides live in vulnerabilityAlerts.
assert "A2 vulnerabilityAlerts bypass age and schedule" '
  .vulnerabilityAlerts.minimumReleaseAge == null
  and .vulnerabilityAlerts.schedule == ["at any time"]'

# A3 (#55/#56): the terraform-provider automerge:false rule must come
# after every unscoped automerge:true rule (last match wins).
assert "A3 terraform providers automerge:false wins" '
  (.packageRules | map(.matchManagers == ["terraform"] and .automerge == false) | index(true)) as $tf
  | ($tf != null)
    and ([.packageRules | to_entries[]
          | select(.value.automerge == true and (.value | has("matchManagers") | not))
          | .key] | max) < $tf'

# A4 (#50): nothing automerges major updates.
assert "A4 no automerge for major updates" '
  [.packageRules[]
   | select(.automerge == true)
   | select((.matchUpdateTypes // []) | index("major"))]
  | length == 0'

# A5: the devDependencies catch-all group stays before the specific
# node groups so they can override it.
assert "A5 devDependencies catch-all precedes node groups" '
  (.packageRules | map(.groupName == "dev dependencies") | index(true)) as $all
  | (.packageRules | map(.groupName == "oxc toolchain") | index(true)) as $oxc
  | $all != null and $oxc != null and $all < $oxc'

# A6 (#59): release age must be enforced even without a timestamp.
assert "A6 minimumReleaseAgeBehaviour is timestamp-required" '
  .minimumReleaseAgeBehaviour == "timestamp-required"'

[ "$fails" -eq 0 ] || {
  echo "$fails check(s) failed" >&2
  exit 1
}
echo "OK"
