# Load Test Dashboard

> Updated by the reporter agent after each run.

## Latest Run

_No runs completed yet. Trigger the load-test workflow to populate this dashboard._

```
ao queue enqueue --title "load-test-runner" --description "Run load tests" --workflow-ref load-test
```

## Run History (Last 10)

| Date | Profile | Environment | Verdict | p95 Auth | p95 CRUD | p95 Search | Duration |
|------|---------|------------|---------|----------|----------|------------|----------|
| —    | —       | —          | —       | —        | —        | —          | —        |

## Trend: Auth Endpoints p95 Latency (ms)

```
No data yet
```

## Trend: Error Rate %

```
No data yet
```

## Worst-Performing Endpoints (Rolling 30 days)

| Endpoint | Avg p95 | Peak p95 | Worst Run |
|----------|---------|---------|-----------|
| —        | —       | —       | —         |

---
*Managed by [load-test-runner](https://github.com/launchapp-dev/ao-example-load-test-runner) · AO workflow*
