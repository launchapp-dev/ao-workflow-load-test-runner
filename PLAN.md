# Load Test Runner — Build Plan

## Overview

Automated load testing pipeline — parse API specs (OpenAPI/Swagger), generate k6 test
scenarios, execute load test runs, analyze latency/throughput/error-rate results,
compare against baselines, produce regression reports, and alert on performance
degradations.

Uses **k6** CLI (`npx k6`) for load generation — k6 is a real, battle-tested load
testing tool with npm distribution. All analysis, scenario generation, and reporting
is done by agents with filesystem MCP. Git MCP tracks baseline history.

---

## Agents (4)

| Agent | Model | Role |
|---|---|---|
| **scenario-generator** | claude-sonnet-4-6 | Reads API specs, generates k6 test scripts with realistic scenarios |
| **analyzer** | claude-sonnet-4-6 | Parses k6 JSON output, scores results, detects regressions against baselines |
| **reporter** | claude-sonnet-4-6 | Generates markdown reports — per-run summaries, trend dashboards, regression alerts |
| **triage-agent** | claude-haiku-4-5 | Fast decision: pass/investigate/block based on analysis — routes pipeline |

### MCP Servers Used by Agents

- **filesystem** — all agents read/write JSON/markdown data files
- **sequential-thinking** — analyzer uses for multi-factor regression reasoning
- **git** — reporter commits baseline snapshots for trend tracking

---

## Workflows (2)

### 1. `load-test` (primary — triggered per test run)

Full pipeline: API spec in → test scenarios → execution → analysis → report out.

**Phases:**

1. **parse-spec** (agent: scenario-generator)
   - Reads API spec from `config/api-spec.yaml` (OpenAPI 3.x format)
   - Reads test profile from `config/test-profiles.yaml` (defines load levels: smoke, load, stress, spike)
   - Reads target config from `config/targets.yaml` (base URLs, auth headers, env-specific settings)
   - Generates k6 test scripts into `scripts/generated/`
     - One script per endpoint group (e.g., `auth-endpoints.js`, `crud-endpoints.js`)
     - Includes realistic payloads, think times, ramping patterns from profile
     - Uses k6 thresholds for pass/fail criteria
   - Writes `data/test-plan.json` — manifest of scenarios to run with expected durations
   - Capabilities: writes_files

2. **run-load-test** (command)
   - Script: `scripts/run-k6.sh`
   - Reads `data/test-plan.json` for scenario manifest
   - For each scenario script in `scripts/generated/`:
     - `k6 run --out json=data/results/raw/{scenario}.json --summary-export=data/results/summary/{scenario}.json scripts/generated/{scenario}.js`
   - Captures both detailed JSON stream and summary export
   - Writes combined `data/results/run-metadata.json` with timestamps, k6 version, environment
   - Timeout: 600s (load tests take time)
   - Exit 0 always — individual scenario failures are in the results, not script failures

3. **analyze-results** (agent: analyzer)
   - Reads all summary files from `data/results/summary/`
   - Reads baseline from `data/baselines/latest.json` (if exists — first run creates baseline)
   - For each scenario, extracts:
     - **Latency**: p50, p95, p99, max (http_req_duration)
     - **Throughput**: requests/sec (http_reqs rate)
     - **Error rate**: % failed requests (http_req_failed)
     - **Data transfer**: bytes sent/received
   - Compares against baseline with configurable thresholds:
     - p95 latency regression > 20% → warning
     - p95 latency regression > 50% → critical
     - Error rate increase > 5% → critical
     - Throughput drop > 15% → warning
   - Writes `data/analysis/results.json` with per-scenario verdicts
   - Writes `data/analysis/regression-details.json` for any detected regressions
   - Capabilities: writes_files

4. **triage-decision** (agent: triage-agent)
   - Decision contract: `verdict` (pass | investigate | block-deploy), `reasoning`, `regressions[]`, `action`
   - Reads `data/analysis/results.json`
   - Decision logic:
     - **pass**: All scenarios within baseline thresholds, no regressions
     - **investigate**: Warning-level regressions detected, needs human review
     - **block-deploy**: Critical regressions or error rate spikes
   - **Routing:**
     - `pass` → generate-report
     - `investigate` → generate-report (with investigation flags)
     - `block-deploy` → generate-report (with alert flags)
   - Note: all verdicts advance to generate-report but with different context

5. **generate-report** (agent: reporter)
   - Reads `data/analysis/results.json` and triage decision
   - Reads `data/baselines/latest.json` for comparison data
   - Generates `output/reports/{date}-load-test.md`:
     - Run metadata (date, duration, environment, k6 version)
     - Per-scenario results table: endpoint, p50, p95, p99, rps, error%, status
     - Baseline comparison: delta columns with directional arrows
     - Regression details with severity badges
     - Overall verdict banner (PASS / INVESTIGATE / BLOCK)
     - Recommendations for any regressions found
   - Generates `output/dashboard.md`:
     - Latest run summary
     - Trend charts (last 10 runs, text-based sparklines)
     - Worst-performing endpoints across recent history
   - Capabilities: writes_files

6. **update-baseline** (agent: analyzer)
   - Decision contract: `verdict` (update | skip), `reasoning`
   - Only updates baseline on `pass` runs — preserves last known good state
   - If verdict is `update`:
     - Copies current results to `data/baselines/latest.json`
     - Archives previous baseline to `data/baselines/{date}.json`
   - If verdict is `skip` (regressions found): keeps existing baseline
   - Writes `data/baselines/history.json` — log of all baseline updates
   - Capabilities: writes_files, mutates_state, requires_commit

### 2. `smoke-test` (on-demand — quick validation)

Lightweight single-endpoint smoke test for pre-deploy checks.

**Phases:**

1. **quick-scenario** (agent: scenario-generator)
   - Generates minimal k6 script for a single endpoint group
   - Uses "smoke" profile (1 VU, 10 iterations) from test-profiles.yaml
   - Writes to `scripts/generated/smoke-test.js`

2. **run-smoke** (command)
   - `k6 run --summary-export=data/results/summary/smoke.json scripts/generated/smoke-test.js`
   - Quick execution — timeout 60s

3. **check-smoke** (agent: triage-agent)
   - Decision contract: `verdict` (pass | fail), `reasoning`, `latency_p95`, `error_rate`
   - Simple pass/fail on thresholds — no baseline comparison needed
   - Reports in `output/reports/smoke-latest.md`

---

## Data Model

### Config Files (static — read-only reference)

| File | Content |
|---|---|
| `config/api-spec.yaml` | OpenAPI 3.x spec of target API (or path to external spec URL) |
| `config/test-profiles.yaml` | Load profiles: smoke (1 VU), load (50 VU/5min), stress (200 VU/10min), spike (500 VU/1min) |
| `config/targets.yaml` | Target environments: base URLs, auth tokens, headers, rate limits |
| `config/thresholds.yaml` | Regression detection thresholds per metric (latency %, error rate %, throughput %) |

### Data Files (mutable — written by agents/scripts)

| File | Content | Writers |
|---|---|---|
| `data/test-plan.json` | Scenario manifest with scripts to run | scenario-generator |
| `data/results/raw/{scenario}.json` | Raw k6 JSON stream per scenario | run-k6.sh |
| `data/results/summary/{scenario}.json` | k6 summary export per scenario | run-k6.sh |
| `data/results/run-metadata.json` | Run timestamps, environment, k6 version | run-k6.sh |
| `data/analysis/results.json` | Per-scenario analysis with verdicts | analyzer |
| `data/analysis/regression-details.json` | Detailed regression breakdowns | analyzer |
| `data/baselines/latest.json` | Current performance baseline | analyzer |
| `data/baselines/{date}.json` | Archived baseline snapshots | analyzer |
| `data/baselines/history.json` | Log of baseline updates | analyzer |

### Output Files (generated artifacts)

| File | Content |
|---|---|
| `output/reports/{date}-load-test.md` | Full load test report |
| `output/reports/smoke-latest.md` | Latest smoke test result |
| `output/dashboard.md` | Trend dashboard with historical data |

---

## Command Phase Scripts (2)

### `scripts/run-k6.sh`
- Reads `data/test-plan.json` for scenario manifest
- Iterates scenario scripts in `scripts/generated/`
- Runs each with `k6 run --out json=... --summary-export=... {script}`
- Writes `data/results/run-metadata.json` with run info
- Exit 0 always — captures k6 exit codes per scenario in metadata
- Handles missing k6 gracefully (checks `which k6` first, prints install instructions)

### `scripts/install-k6.sh`
- Helper script to install k6 if not present
- macOS: `brew install k6`
- Linux: downloads from k6 releases
- Verifies installation with `k6 version`

---

## Schedules

| Schedule | Cron | Workflow |
|---|---|---|
| `nightly-load-test` | `0 2 * * *` (2am daily) | load-test |

(`smoke-test` is triggered on-demand via queue, e.g., pre-deploy hooks)

---

## AO Features Demonstrated

1. **Command phases with real CLIs** — k6 for actual load generation (not simulated)
2. **Multi-agent pipeline** — 4 agents: scenario-generator, analyzer, reporter, triage-agent
3. **Multi-model routing** — Haiku for fast triage decisions, Sonnet for analysis/generation
4. **Decision contracts** — Performance triage (pass/investigate/block-deploy), baseline update (update/skip)
5. **Rework loops** — None needed (load tests run once, analysis is deterministic)
6. **Scheduled automation** — Nightly load test runs via cron
7. **Baseline tracking** — Maintains performance baselines with historical snapshots
8. **Regression detection** — Automated comparison against baselines with configurable thresholds

---

## Sample Data

### Sample Test Profiles (`config/test-profiles.yaml`)
```yaml
profiles:
  smoke:
    description: "Quick validation — 1 virtual user, 10 iterations"
    vus: 1
    iterations: 10
    duration: null

  load:
    description: "Standard load test — ramp to 50 VUs over 5 minutes"
    stages:
      - duration: "1m"
        target: 10
      - duration: "3m"
        target: 50
      - duration: "1m"
        target: 0

  stress:
    description: "Stress test — ramp to 200 VUs, find breaking point"
    stages:
      - duration: "2m"
        target: 50
      - duration: "5m"
        target: 200
      - duration: "2m"
        target: 200
      - duration: "1m"
        target: 0

  spike:
    description: "Spike test — sudden burst to 500 VUs"
    stages:
      - duration: "10s"
        target: 500
      - duration: "1m"
        target: 500
      - duration: "10s"
        target: 0
```

### Sample Targets (`config/targets.yaml`)
```yaml
environments:
  staging:
    base_url: "https://api.staging.example.com"
    auth:
      type: bearer
      token: "${API_STAGING_TOKEN}"
    headers:
      X-Environment: staging

  production:
    base_url: "https://api.example.com"
    auth:
      type: bearer
      token: "${API_PROD_TOKEN}"
    headers:
      X-Environment: production

default_environment: staging
```

### Sample Thresholds (`config/thresholds.yaml`)
```yaml
regression_thresholds:
  latency:
    p95:
      warning: 20      # % increase triggers warning
      critical: 50     # % increase triggers critical
    p99:
      warning: 30
      critical: 75
  error_rate:
    warning: 2          # % absolute increase
    critical: 5
  throughput:
    warning: 15         # % decrease triggers warning
    critical: 30

# k6 built-in thresholds applied during test execution
k6_thresholds:
  http_req_duration:
    - "p(95)<500"       # 95th percentile under 500ms
    - "p(99)<1500"      # 99th percentile under 1500ms
  http_req_failed:
    - "rate<0.05"       # Less than 5% failure rate
  http_reqs:
    - "rate>10"         # At least 10 requests per second
```

### Sample Report Output (`output/reports/2026-03-31-load-test.md`)
```markdown
# Load Test Report — 2026-03-31

**Verdict: PASS** | Environment: staging | Duration: 10m 12s | k6 v0.49.0

## Summary

| Scenario | p50 | p95 | p99 | RPS | Errors | Status |
|---|---|---|---|---|---|---|
| auth-endpoints | 45ms | 120ms | 280ms | 85 | 0.1% | PASS |
| crud-endpoints | 62ms | 185ms | 420ms | 120 | 0.3% | PASS |
| search-endpoints | 95ms | 310ms | 680ms | 45 | 0.8% | PASS |

## Baseline Comparison

| Scenario | Metric | Baseline | Current | Delta | Status |
|---|---|---|---|---|---|
| auth-endpoints | p95 | 115ms | 120ms | +4.3% | OK |
| crud-endpoints | p95 | 180ms | 185ms | +2.8% | OK |
| search-endpoints | p95 | 295ms | 310ms | +5.1% | OK |

## Baseline
- Last updated: 2026-03-28
- All metrics within threshold — baseline eligible for update

---
*Generated by [load-test-runner](https://github.com/launchapp-dev/ao-example-load-test-runner)*
```

---

## Directory Structure

```
examples/load-test-runner/
├── .ao/workflows/
│   ├── agents.yaml
│   ├── phases.yaml
│   ├── workflows.yaml
│   ├── mcp-servers.yaml
│   └── schedules.yaml
├── config/
│   ├── api-spec.yaml          # Sample OpenAPI spec (petstore or similar)
│   ├── test-profiles.yaml     # Load profiles: smoke, load, stress, spike
│   ├── targets.yaml           # Target URLs, auth, environment config
│   └── thresholds.yaml        # Regression detection thresholds
├── scripts/
│   ├── run-k6.sh              # Runs k6 scenarios from test plan
│   ├── install-k6.sh          # Helper to install k6
│   └── generated/             # Agent-generated k6 test scripts (gitignored)
├── data/
│   ├── results/
│   │   ├── raw/               # k6 JSON stream output
│   │   └── summary/           # k6 summary exports
│   ├── analysis/              # Analyzer output
│   ├── baselines/             # Performance baselines
│   └── test-plan.json         # Scenario manifest
├── output/
│   ├── reports/               # Per-run markdown reports
│   └── dashboard.md           # Trend dashboard
├── CLAUDE.md
└── README.md
```
