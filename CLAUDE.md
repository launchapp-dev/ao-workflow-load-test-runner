# Load Test Runner — Agent Context

Automated load testing pipeline for any HTTP API. Generates k6 test scripts from OpenAPI specs,
executes load tests, detects performance regressions against baselines, and produces reports.

## Directory Layout

```
examples/load-test-runner/
├── .ao/workflows/          # AO workflow definitions
├── config/                 # Static configuration (edit these to configure your API)
│   ├── api-spec.yaml       # OpenAPI 3.x spec of your target API
│   ├── test-profiles.yaml  # Load profiles: smoke, load, stress, spike, soak
│   ├── targets.yaml        # Target environments (staging, production, local)
│   └── thresholds.yaml     # Regression detection thresholds + k6 built-in thresholds
├── scripts/
│   ├── run-k6.sh           # Command phase: executes k6 scenarios from test-plan.json
│   ├── install-k6.sh       # Helper: installs k6 if not present
│   └── generated/          # Agent-generated k6 test scripts (don't commit these)
├── data/
│   ├── test-plan.json      # Scenario manifest (written by parse-spec phase)
│   ├── results/            # k6 raw JSON output and summary exports
│   ├── analysis/           # Analyzer output: results.json, regression-details.json
│   └── baselines/          # Performance baselines: latest.json, {date}.json, history.json
└── output/
    ├── reports/            # Per-run markdown reports: {date}-load-test.md
    └── dashboard.md        # Rolling trend dashboard
```

## Agent Roles

- **scenario-generator** (claude-sonnet-4-6): Reads API spec → generates k6 scripts. Domain expert in k6 ES6 API.
- **analyzer** (claude-sonnet-4-6): Reads k6 summary JSON → extracts metrics → detects regressions → writes analysis JSON.
- **reporter** (claude-sonnet-4-6): Reads analysis + baseline → generates markdown reports + updates dashboard → commits.
- **triage-agent** (claude-haiku-4-5): Fast verdict (pass/investigate/block-deploy) → routes pipeline.

## Key Conventions

- k6 scripts use `__ENV.API_TOKEN` for auth — never hardcode tokens
- Baselines are updated ONLY on clean (pass) runs to preserve last-known-good state
- All k6 exit codes are captured but don't fail the pipeline — analyzer determines pass/fail
- The `scripts/generated/` directory is gitignored — k6 scripts are regenerated each run
- First run has no baseline — analyzer skips regression comparison, all verdicts are "pass"

## Workflow Triggers

```bash
# Full load test (also runs nightly at 2am via schedule)
ao queue enqueue --title "load-test-runner" --description "nightly load test" --workflow-ref load-test

# Quick smoke test (pre-deploy)
ao queue enqueue --title "load-test-runner" --description "pre-deploy smoke check" --workflow-ref smoke-test
```

## Environment Variables Required

```bash
export API_STAGING_TOKEN="your-staging-api-token"
export API_PROD_TOKEN="your-prod-api-token"      # Optional
export API_LOCAL_TOKEN="your-local-api-token"    # Optional
```

## Configuring for Your API

1. Replace `config/api-spec.yaml` with your actual OpenAPI 3.x spec
2. Update `config/targets.yaml` with your API's base URLs
3. Tune `config/thresholds.yaml` regression thresholds for your SLAs
4. Choose a profile in `config/test-profiles.yaml` (default: `load`)
5. Run `bash scripts/install-k6.sh` if k6 isn't installed

## Data Flow

```
config/api-spec.yaml ──► scenario-generator ──► scripts/generated/*.js
                                            └──► data/test-plan.json
                                                       │
                                               run-k6.sh (command)
                                                       │
                                            data/results/summary/*.json
                                                       │
                                                  analyzer ──► data/analysis/results.json
                                                       │                │
                                               triage-agent             ▼
                                                  (verdict)      update-baseline
                                                       │
                                                  reporter ──► output/reports/{date}.md
                                                          └──► output/dashboard.md
```
