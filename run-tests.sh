#!/usr/bin/env bash
# Runs the capsule-lint checks: capability audit, fixture tests,
# optional upstream-registry run, crush-pkg check.
# Expects crush-run / crush-pkg on PATH (or set CRUSH_RUN / CRUSH_PKG),
# and toml/semver/template library checkouts next to this repo
# (or set TOML_SRC / SEMVER_SRC / TEMPLATE_SRC).
# The upstream registry run needs a capsules checkout next to this repo
# (or set CAPSULES_DIR); it is skipped with a note when absent.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
CRUSH_RUN="${CRUSH_RUN:-crush-run}"
CRUSH_PKG="${CRUSH_PKG:-crush-pkg}"
TOML_SRC="${TOML_SRC:-$ROOT/../toml-crush/src}"
SEMVER_SRC="${SEMVER_SRC:-$ROOT/../semver-crush/src}"
TEMPLATE_SRC="${TEMPLATE_SRC:-$ROOT/../template-crush/src}"
CAPSULES_DIR="${CAPSULES_DIR:-$ROOT/../capsules}"
FIXTURES="$ROOT/tests/fixtures"

LINT() {
    "$CRUSH_RUN" run \
        -L "$TOML_SRC" -L "$SEMVER_SRC" -L "$TEMPLATE_SRC" \
        --fs --fs-root "$1" --max-steps 50000000 \
        "$ROOT/src/capsule-lint.crush" "${@:2}" < /dev/null
}

echo "=== 1. Capability audit on src/capsule-lint.crush ==="
CAPS_OUT="$("$CRUSH_RUN" caps -L "$TOML_SRC" -L "$SEMVER_SRC" -L "$TEMPLATE_SRC" "$ROOT/src/capsule-lint.crush")"
echo "$CAPS_OUT"
if ! echo "$CAPS_OUT" | grep -qF "needs these grants to run:"; then
    echo "FAIL: capsule-lint must declare its grants (expected --fs)"
    exit 1
fi
if ! echo "$CAPS_OUT" | grep -qF "    --fs: fs.exists, fs.read"; then
    echo "FAIL: capsule-lint must need exactly --fs: fs.exists, fs.read"
    exit 1
fi
echo "OK: capsule-lint needs exactly --fs: fs.exists, fs.read"

echo ""
echo "=== 2. Fixture tests ==="
echo "--- good entry passes ---"
OUT="$(LINT "$FIXTURES" capsule-lint.toml)"
echo "$OUT"
echo "$OUT" | grep -qF "capsule-lint: PASS (1 versions, latest 0.1.0)" || { echo "FAIL: good fixture must PASS"; exit 1; }
echo "$OUT" | grep -qF "1 passed, 0 failed" || { echo "FAIL: good fixture summary wrong"; exit 1; }

echo "--- bad entry fails with all 12 errors ---"
set +e
OUT="$(LINT "$FIXTURES" bad.toml)"
RC=$?
set -e
echo "$OUT"
[ "$RC" -eq 1 ] || { echo "FAIL: bad fixture must exit 1 (got $RC)"; exit 1; }
echo "$OUT" | grep -qF "FAIL bad:" || { echo "FAIL: bad fixture must report FAIL bad:"; exit 1; }
SEMI="$(echo "$OUT" | grep 'FAIL bad:' | tr -cd ';' | wc -c)"
[ "$SEMI" -eq 11 ] || { echo "FAIL: bad fixture must list 12 errors (11 separators, got $SEMI)"; exit 1; }
echo "$OUT" | grep -qF "0 passed, 1 failed" || { echo "FAIL: bad fixture summary wrong"; exit 1; }

echo "--- missing file mid-list reports and continues ---"
set +e
OUT="$(LINT "$FIXTURES" capsule-lint.toml NOPE.toml bad.toml)"
RC=$?
set -e
echo "$OUT"
[ "$RC" -eq 1 ] || { echo "FAIL: mixed run must exit 1 (got $RC)"; exit 1; }
echo "$OUT" | grep -qF "FAIL NOPE: cannot read NOPE.toml: file does not exist" || { echo "FAIL: missing file must be reported, not fatal"; exit 1; }
echo "$OUT" | grep -qF "1 passed, 2 failed" || { echo "FAIL: mixed run must check every entry"; exit 1; }

echo "--- no args prints usage ---"
set +e
OUT="$(LINT "$FIXTURES")"
RC=$?
set -e
echo "$OUT"
[ "$RC" -eq 1 ] || { echo "FAIL: no-args run must exit 1 (got $RC)"; exit 1; }
echo "$OUT" | grep -qF "usage: capsule-lint.crush" || { echo "FAIL: no-args run must print usage"; exit 1; }

echo ""
echo "=== 3. Upstream registry run (skipped if no capsules checkout) ==="
if [ -d "$CAPSULES_DIR/packages" ]; then
    # Glob must expand inside the registry checkout (entry paths are
    # relative to --fs-root).
    OUT="$(cd "$CAPSULES_DIR" && LINT "$CAPSULES_DIR" packages/*.toml)"
    echo "$OUT" | tail -2
    echo "$OUT" | grep -qF "0 failed" || { echo "FAIL: upstream registry entries must all pass"; exit 1; }
else
    echo "SKIP: no capsules checkout at $CAPSULES_DIR"
fi

echo ""
echo "=== 4. crush-pkg check ==="
(cd "$ROOT" && "$CRUSH_PKG" check)

echo ""
echo "ALL CAPSULE-LINT CHECKS PASSED."
