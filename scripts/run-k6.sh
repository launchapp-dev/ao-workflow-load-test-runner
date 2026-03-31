#!/usr/bin/env bash
# run-k6.sh — Execute k6 scenarios from data/test-plan.json
# Called by the run-load-test command phase

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

cd "$PROJECT_ROOT"

# ─── Preflight ──────────────────────────────────────────────────────────────

if ! command -v k6 &>/dev/null; then
  echo "ERROR: k6 not found in PATH."
  echo "Install with: brew install k6  (macOS) or see scripts/install-k6.sh"
  echo "Or run: bash scripts/install-k6.sh"
  exit 1
fi

K6_VERSION=$(k6 version 2>&1 | head -1)
echo "k6 found: $K6_VERSION"

if [ ! -f "data/test-plan.json" ]; then
  echo "ERROR: data/test-plan.json not found. Run parse-spec phase first."
  exit 1
fi

# ─── Read Test Plan ─────────────────────────────────────────────────────────

RUN_ID=$(python3 -c "import json; d=json.load(open('data/test-plan.json')); print(d.get('run_id', 'unknown'))")
PROFILE=$(python3 -c "import json; d=json.load(open('data/test-plan.json')); print(d.get('profile', 'load'))")
ENVIRONMENT=$(python3 -c "import json; d=json.load(open('data/test-plan.json')); print(d.get('environment', 'staging'))")

echo ""
echo "=== Load Test Run ==="
echo "Run ID:      $RUN_ID"
echo "Profile:     $PROFILE"
echo "Environment: $ENVIRONMENT"
echo "Start:       $(date -u +%Y-%m-%dT%H:%M:%SZ)"
echo ""

# ─── Create Output Directories ──────────────────────────────────────────────

mkdir -p data/results/raw
mkdir -p data/results/summary
mkdir -p data/analysis
mkdir -p data/baselines
mkdir -p output/reports

# ─── Run Scenarios ──────────────────────────────────────────────────────────

START_TS=$(date -u +%Y-%m-%dT%H:%M:%SZ)
START_EPOCH=$(date +%s)

SCENARIOS=$(python3 -c "
import json
d = json.load(open('data/test-plan.json'))
for s in d.get('scenarios', []):
    print(s['name'] + '|' + s['script'])
")

declare -A SCENARIO_EXIT_CODES
PASSED=0
FAILED=0
TOTAL=0

while IFS='|' read -r SCENARIO_NAME SCRIPT_PATH; do
  [ -z "$SCENARIO_NAME" ] && continue
  TOTAL=$((TOTAL + 1))

  echo "--- Running scenario: $SCENARIO_NAME ---"
  echo "    Script: $SCRIPT_PATH"

  if [ ! -f "$SCRIPT_PATH" ]; then
    echo "    SKIP: script not found at $SCRIPT_PATH"
    SCENARIO_EXIT_CODES["$SCENARIO_NAME"]="missing"
    continue
  fi

  RAW_OUT="data/results/raw/${SCENARIO_NAME}.json"
  SUMMARY_OUT="data/results/summary/${SCENARIO_NAME}.json"

  # Run k6 — capture exit code without failing the script (set +e)
  set +e
  k6 run \
    --out "json=${RAW_OUT}" \
    --summary-export "${SUMMARY_OUT}" \
    "$SCRIPT_PATH"
  EXIT_CODE=$?
  set -e

  SCENARIO_EXIT_CODES["$SCENARIO_NAME"]="$EXIT_CODE"

  if [ "$EXIT_CODE" -eq 0 ]; then
    echo "    RESULT: PASS (k6 exit 0)"
    PASSED=$((PASSED + 1))
  else
    echo "    RESULT: THRESHOLDS EXCEEDED (k6 exit $EXIT_CODE)"
    FAILED=$((FAILED + 1))
  fi
  echo ""

done <<< "$SCENARIOS"

END_TS=$(date -u +%Y-%m-%dT%H:%M:%SZ)
END_EPOCH=$(date +%s)
DURATION_SECS=$((END_EPOCH - START_EPOCH))

# ─── Write Run Metadata ─────────────────────────────────────────────────────

# Build scenario exit codes JSON
EXIT_CODES_JSON="{"
FIRST=1
for SCENARIO in "${!SCENARIO_EXIT_CODES[@]}"; do
  [ "$FIRST" -eq 0 ] && EXIT_CODES_JSON+=","
  EXIT_CODES_JSON+="\"${SCENARIO}\": ${SCENARIO_EXIT_CODES[$SCENARIO]}"
  FIRST=0
done
EXIT_CODES_JSON+="}"

python3 - <<PYEOF
import json

metadata = {
    "run_id": "$RUN_ID",
    "profile": "$PROFILE",
    "environment": "$ENVIRONMENT",
    "k6_version": "$K6_VERSION",
    "started_at": "$START_TS",
    "completed_at": "$END_TS",
    "duration_secs": $DURATION_SECS,
    "scenarios_total": $TOTAL,
    "scenarios_passed": $PASSED,
    "scenarios_failed": $FAILED,
    "exit_codes": $EXIT_CODES_JSON
}

with open("data/results/run-metadata.json", "w") as f:
    json.dump(metadata, f, indent=2)

print("Metadata written to data/results/run-metadata.json")
PYEOF

# ─── Summary ────────────────────────────────────────────────────────────────

echo ""
echo "=== Run Complete ==="
echo "Duration:  ${DURATION_SECS}s"
echo "Scenarios: $TOTAL total, $PASSED passed, $FAILED exceeded thresholds"
echo ""

# Always exit 0 — k6 threshold failures are captured in results JSON
# The analyzer phase determines pass/fail based on data, not script exit code
exit 0
