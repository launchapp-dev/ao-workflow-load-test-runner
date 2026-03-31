# load-test-runner

Automated load testing pipeline — generate k6 test scenarios from OpenAPI specs, execute runs, detect performance regressions against baselines, and produce reports.

## Workflow Diagram

```
┌─────────────────────────────────────────────────────────────────────┐
│                         load-test workflow                          │
│                                                                     │
│  config/api-spec.yaml                                               │
│  config/test-profiles.yaml ──► [parse-spec]  ──► scripts/generated/│
│  config/targets.yaml             (scenario-generator)    *.js      │
│  config/thresholds.yaml     └──► data/test-plan.json               │
│                                        │                            │
│                                        ▼                            │
│                               [run-load-test]                       │
│                               (k6 CLI command)                      │
│                               data/results/summary/*.json           │
│                                        │                            │
│                                        ▼                            │
│                              [analyze-results]                      │
│                              (analyzer agent)                       │
│                              data/analysis/results.json             │
│                                        │                            │
│                                        ▼                            │
│                             ┌─[triage-decision]─┐                  │
│                             │  (triage-agent)   │                  │
│                             │                   │                  │
│                         pass│            block  │investigate       │
│                             └────────┬──────────┘                  │
│                                      ▼                              │
│                              [generate-report]                      │
│                              (reporter agent)                       │
│                              output/reports/{date}.md               │
│                              output/dashboard.md                    │
│                                      │                              │
│                                      ▼                              │
│                             [update-baseline]                       │
│                             (analyzer agent)                        │
│                             data/baselines/latest.json              │
└─────────────────────────────────────────────────────────────────────┘

┌──────────────────────────────────────────────┐
│              smoke-test workflow             │
│                                              │
│  [quick-scenario] ──► [run-smoke] ──► [check-smoke]                │
│  (scenario-gen)       (k6 CLI)        verdict: pass | fail         │
└──────────────────────────────────────────────┘
```

## Quick Start

```bash
cd examples/load-test-runner

# Install k6 if needed
bash scripts/install-k6.sh

# Set your API token
export API_STAGING_TOKEN="your-token-here"

# Start AO daemon
ao daemon start --autonomous

# Run full load test
ao queue enqueue \
  --title "load-test-runner" \
  --description "Run load test against staging" \
  --workflow-ref load-test

# Run smoke test (pre-deploy validation)
ao queue enqueue \
  --title "load-test-runner" \
  --description "Pre-deploy smoke check" \
  --workflow-ref smoke-test

# Watch live progress
ao daemon stream --pretty
```

## Agents

| Agent | Model | Role |
|-------|-------|------|
| **scenario-generator** | claude-sonnet-4-6 | Reads OpenAPI spec, generates realistic k6 test scripts with staged load patterns |
| **analyzer** | claude-sonnet-4-6 | Parses k6 JSON output, extracts metrics, compares against baseline, detects regressions |
| **reporter** | claude-sonnet-4-6 | Generates markdown reports and dashboard, commits to git |
| **triage-agent** | claude-haiku-4-5 | Fast verdict: pass / investigate / block-deploy based on analysis |

## AO Features Demonstrated

| Feature | Where |
|---------|-------|
| **Command phases** | `run-load-test` — executes real k6 CLI |
| **Decision contracts** | `triage-decision` (pass/investigate/block-deploy), `update-baseline` (update/skip), `check-smoke` (pass/fail) |
| **Multi-model routing** | Haiku for fast triage, Sonnet for generation/analysis |
| **Scheduled automation** | Nightly 2am load test via cron schedule |
| **Non-linear routing** | All triage verdicts route to generate-report (different context per path) |
| **Baseline tracking** | Analyzer maintains baselines, only updates on clean pass runs |
| **Multi-agent pipeline** | 4 agents with distinct specializations across 6 phases |

## Requirements

### Tools
- **k6** — `brew install k6` or `bash scripts/install-k6.sh`
- **python3** — for JSON manipulation in shell scripts (standard on macOS/Linux)

### MCP Servers (auto-installed via npx)
- `@modelcontextprotocol/server-filesystem` — file read/write
- `mcp-fetch` — fetch external API specs
- `mcp-git` — commit reports
- `@modelcontextprotocol/server-sequential-thinking` — multi-factor regression reasoning

### Environment Variables
```bash
export API_STAGING_TOKEN="your-staging-api-token"   # Required
export API_PROD_TOKEN="your-prod-api-token"         # Optional (production env)
export API_LOCAL_TOKEN="your-local-api-token"       # Optional (local env)
```

## Configuration

| File | Purpose |
|------|---------|
| `config/api-spec.yaml` | OpenAPI 3.x spec of your target API |
| `config/test-profiles.yaml` | Load profiles: smoke, load, stress, spike, soak |
| `config/targets.yaml` | Target environments, base URLs, auth config |
| `config/thresholds.yaml` | Regression detection thresholds + k6 built-in thresholds |

## Output

| File | Content |
|------|---------|
| `output/reports/{date}-load-test.md` | Full per-run report with baseline comparison |
| `output/reports/smoke-latest.md` | Latest smoke test result |
| `output/dashboard.md` | Rolling trend dashboard (last 10 runs) |
| `data/analysis/results.json` | Machine-readable analysis results |
| `data/baselines/latest.json` | Current performance baseline |

## Sample Report

```
# Load Test Report — 2026-03-31

**Verdict: PASS** | Environment: staging | Duration: 10m 12s | k6 v0.49.0

## Summary
| Scenario        | p50  | p95   | p99   | RPS   | Errors | Status |
|-----------------|------|-------|-------|-------|--------|--------|
| auth-endpoints  | 45ms | 120ms | 280ms | 85.2  | 0.1%   | PASS   |
| crud-endpoints  | 62ms | 185ms | 420ms | 120.4 | 0.3%   | PASS   |
| search-endpoints| 95ms | 310ms | 680ms | 45.1  | 0.8%   | PASS   |

## Baseline Comparison
| Scenario        | Metric | Baseline | Current | Delta  | Status |
|-----------------|--------|----------|---------|--------|--------|
| auth-endpoints  | p95    | 115ms    | 120ms   | +4.3%  | OK     |
| crud-endpoints  | p95    | 180ms    | 185ms   | +2.8%  | OK     |
| search-endpoints| p95    | 295ms    | 310ms   | +5.1%  | OK     |
```

---
*Part of [ao-examples](https://github.com/launchapp-dev/ao-examples) · Built with [AO](https://github.com/launchapp-dev/ao)*
