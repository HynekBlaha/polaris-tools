# Benchmarks — fork additions & reading guide

This fork extends the upstream Apache Polaris Gatling benchmarks in two ways:

1. **Generic Iceberg REST catalog support** — the suite can now target any Iceberg REST catalog
   (e.g. **Lakekeeper**), not just Polaris.
2. **Kubernetes packaging + results** — Helm charts to run the benchmarks as k8s Jobs, plus a
   sanitized results report and one example Gatling HTML report.

All benchmark data below is **sanitized**: no internal hostnames, IPs, credentials, tenant/app/
warehouse IDs, or storage accounts — those are replaced with `<placeholder>` values.

## Where things live

| Path | What it is |
|------|-----------|
| [`../README.md`](../README.md) | Upstream benchmark docs (simulations, dataset structure, config reference). Extended with a "running against Lakekeeper" section. |
| [`benchmark-report.md`](benchmark-report.md) | **Results:** Polaris vs Lakekeeper throughput/latency/error tables across DB sizes, OpenFGA and pool-size impact, architectural comparison. Start here for numbers. |
| [`example-report-html/index.html`](example-report-html/index.html) | One example Gatling HTML report (Lakekeeper read-write, D8ds_v5, t300). Open in a browser. `simulation.log` dropped; bundled config scrubbed. |
| [`../helm/polaris/`](../helm/polaris) | Helm chart to run the benchmarks against Polaris as a k8s Job (single or batch scenarios). |
| [`../helm/lakekeeper/`](../helm/lakekeeper) | Same, for Lakekeeper (adds OAuth secret ref, token-endpoint/scope, warehouse UUID). |
| [`../helm/parse-results.sh`](../helm/parse-results.sh) | Parses downloaded Gatling HTML reports into a CSV summary. |

## What changed vs upstream `apache/polaris-tools`

**Code — generic REST catalog support** (`src/gatling/...`, `benchmark-defaults.conf`):

- New config options: `http.api-prefix`, `auth.token-endpoint` (absolute URL → external IdP),
  `auth.scope`, `dataset.tree.catalog-name`, `create-catalog`, `verify-location`.
- Auth posts to a configurable token endpoint (external IdP instead of Polaris' own).
- Catalog/namespace/table/view actions honor the path prefix and skip Polaris-specific location
  assertions when `verify-location = false`; namespace property keys forced lowercase (Lakekeeper
  rejects mixed case).
- `.shareConnections` to avoid client-side ephemeral-port exhaustion at high throughput.

**Ops scripts** (`entrypoint.sh`, `run-scenario.sh`): Azure Blob report upload driven by
`AZURE_STORAGE_ACCOUNT` / `AZURE_STORAGE_CONTAINER` / `REPORT_BASE_URL` env vars (no hardcoded
account).

**New: `helm/` and `docs/`** — everything listed in the table above.

## How to run (short version)

```bash
# 1. Build & push the image (from benchmarks/)
docker build -t <registry>/polaris-benchmarks:<tag> -f Dockerfile .

# 2. Populate the dataset once, then run scenarios (Lakekeeper example)
helm install lk-init ./helm/lakekeeper --set reportFolder=lk-init \
  --set simulation=create-dataset --set scenarios=null
helm install lk-bench ./helm/lakekeeper --set reportFolder=lk-run

# 3. Download reports from Blob and summarize
./helm/parse-results.sh ./reports/lk-run > results.csv
```

See each chart's `README.md` for prerequisites (warehouse UUID, OAuth secret, workload identity).
