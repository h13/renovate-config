#!/usr/bin/env bash
# Resolves default.json (presets expanded, offline) and checks a snapshot
# plus policy invariants. --update refreshes the snapshot. Needs jq and a
# `pnpm install --frozen-lockfile --ignore-scripts`'d node_modules.
# RENOVATE_TEST_VERSION overrides the pin (pnpm dlx); SNAPSHOT_MODE=soft
# turns a snapshot mismatch into a warning (invariants stay hard).
# shellcheck disable=SC2016 # $-names in single-quoted assertions are jq variables
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SNAPSHOT="$ROOT/tests/snapshots/resolved-config.json"
SNAPSHOT_MODE="${SNAPSHOT_MODE:-hard}"
UPDATE=false
[ "${1:-}" = "--update" ] && UPDATE=true

BIN="$ROOT/node_modules/.bin"
if [ ! -x "$BIN/oxfmt" ] || { [ -z "${RENOVATE_TEST_VERSION:-}" ] && [ ! -x "$BIN/renovate" ]; }; then
  echo "FATAL: tools missing; run 'pnpm install --frozen-lockfile --ignore-scripts' first" >&2
  exit 1
fi
if [ -n "${RENOVATE_TEST_VERSION:-}" ]; then
  renovate() { pnpm --silent dlx "renovate@$RENOVATE_TEST_VERSION" "$@"; }
  echo "renovate version: $RENOVATE_TEST_VERSION (ad hoc)"
else
  renovate() { "$BIN/renovate" "$@"; }
  echo "renovate version: $(jq -r '.devDependencies.renovate' "$ROOT/package.json") (lockfile)"
fi

# default.json is itself a valid repo config (extends only renovate-internal
# presets), so resolving it directly tests the working tree without network.
WORKDIR="$(mktemp -d)"
trap 'rm -rf "$WORKDIR"' EXIT
cp "$ROOT/default.json" "$WORKDIR/renovate.json"

LOG="$WORKDIR/renovate-log.jsonl"
(
  cd "$WORKDIR"
  LOG_FORMAT=json renovate --platform=local --dry-run=extract --print-config
) >"$LOG" 2>&1 || true # engine-mismatch warnings exit non-zero

RESOLVED="$WORKDIR/resolved.json"
# fromjson? skips the non-JSON lines a cold pnpm dlx prints.
jq -S -R 'fromjson?
          | select(.msg == "Full resolved config and hostRules including presets")
          | .config | del(.hostRules)' "$LOG" >"$RESOLVED"
if [ ! -s "$RESOLVED" ]; then
  echo "FATAL: could not extract resolved config from renovate output; log tail:" >&2
  tail -20 "$LOG" >&2
  exit 1
fi
# oxfmt-canonical so `oxfmt --check .` accepts the snapshot.
"$BIN/oxfmt" "$RESOLVED" >/dev/null 2>&1

# Snapshot. A mismatch does not stop the run: the invariants still report.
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

assert() { # assert <name> <jq-boolean-expression>
  if [ "$(jq "$2" "$RESOLVED")" = "true" ]; then
    echo "PASS: $1"
  else
    echo "FAIL: $1" >&2
    fails=$((fails + 1))
  fi
}

# A1 (#60): our 7 days must beat the 3 days config:best-practices injects.
assert "A1 npm minimumReleaseAge resolves to 7 days" '
  [.packageRules[]
   | select((.matchDatasources // []) | index("npm"))
   | select(has("minimumReleaseAge"))]
  | last.minimumReleaseAge == "7 days"'

# A2 (#46)
assert "A2 vulnerabilityAlerts bypass age and schedule" '
  .vulnerabilityAlerts.minimumReleaseAge == null
  and .vulnerabilityAlerts.schedule == ["at any time"]'

# A3 (#55/#56): last match must win over unscoped automerge:true rules.
assert "A3 terraform providers automerge:false wins" '
  (.packageRules | map(.matchManagers == ["terraform"] and .automerge == false) | index(true)) as $tf
  | ($tf != null)
    and ([.packageRules | to_entries[]
          | select(.value.automerge == true and (.value | has("matchManagers") | not))
          | .key] | max) < $tf'

# A4 (#50)
assert "A4 no automerge for major updates" '
  [.packageRules[]
   | select(.automerge == true)
   | select((.matchUpdateTypes // []) | index("major"))]
  | length == 0'

# A5: the catch-all must precede the specific node groups.
assert "A5 devDependencies catch-all precedes node groups" '
  (.packageRules | map(.groupName == "dev dependencies") | index(true)) as $all
  | (.packageRules | map(.groupName == "oxc toolchain") | index(true)) as $oxc
  | $all != null and $oxc != null and $all < $oxc'

# A6 (#59)
assert "A6 minimumReleaseAgeBehaviour is timestamp-required" '
  .minimumReleaseAgeBehaviour == "timestamp-required"'

# A8: the preset itself must not automerge lockfile maintenance — its
# re-resolution bypasses minimumReleaseAge; automerge is opt-in per repo
# (lockfile-automerge.json) behind a package-manager-side release age.
assert "A8 lockFileMaintenance not automerged by default" '
  .lockFileMaintenance.automerge != true'

# A9: terraform lockfile maintenance stays review-gated even when a repo
# extends the lockfile-automerge preset (packageRules win over top-level).
assert "A9 terraform lockFileMaintenance automerge:false" '
  [.packageRules[]
   | select((.matchManagers // []) | index("terraform"))
   | select((.matchUpdateTypes // []) | index("lockFileMaintenance"))]
  | (length > 0) and all(.automerge == false)'

# A7: A1 generalized to every datasource — wherever any rule sets an age,
# the last matching rule must land at >= 7 days (null resets are exempt).
assert "A7 no datasource resolves below 7 days" '
  def mins: capture("(?<n>[0-9]+) (?<u>minute|hour|day|week|month|year)s?")
    | (.n|tonumber) * ({minute:1,hour:60,day:1440,week:10080,month:43200,year:525600}[.u]);
  . as $root
  | ([$root.packageRules[] | select(.minimumReleaseAge != null) | .matchDatasources // ["*"]]
     | flatten | unique) as $dss
  | [$dss[] as $ds
     | [$root.packageRules[]
        | select(.minimumReleaseAge != null)
        | select((.matchDatasources // ["*"]) | (index($ds) or index("*")))]
     | last.minimumReleaseAge | try mins catch 0]
  | all(. >= 10080)'

[ "$fails" -eq 0 ] || {
  echo "$fails check(s) failed" >&2
  exit 1
}
echo "OK"
