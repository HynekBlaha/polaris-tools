# Polaris Benchmarks (Helm)

Gatling benchmarks for Apache Polaris catalog, packaged as a Kubernetes Job.

## Image

Built from the [`benchmarks/`](../../) directory of this repo.

```bash
VERSION=1.0.0
docker buildx build --platform linux/amd64 \
  -t your-registry.example.com/polaris-benchmarks:${VERSION} \
  -f ../../Dockerfile ../.. --push
```

Set `image.repository` / `image.tag` in `values.yaml` accordingly.

## Deploy

### Batch mode (multiple scenarios)

Define scenarios in `values.yaml` to run several benchmarks sequentially (30s pause between each):

```yaml
scenarios:
  - name: "read-write-t100"
    simulation: read-update-simulation
    throughput: 100
    readWriteRatio: 0.8
    durationInMinutes: 1
```

```bash
# reportFolder is required
helm install polaris-bench-batch ./ --set reportFolder=polaris-replicas-2
```

Reports are uploaded to Azure Blob under the given folder:
`reports/<reportFolder>/<scenario>-readupdatetreedataset-<timestamp>/index.html`

> Report upload uses the container's Azure CLI + workload identity. Bind `serviceAccountName` to a
> managed identity with `Storage Blob Data Contributor` on the report container, and set the
> `AZURE_STORAGE_ACCOUNT` / `AZURE_STORAGE_CONTAINER` env in the image runner.

### Analyze results

```bash
# Download from blob
az storage blob download-batch \
  --account-name <storage-account> \
  --source <container> \
  --pattern "reports/polaris-replicas-2/*" \
  --destination ./reports

# Parse to CSV
../parse-results.sh ./reports/polaris-replicas-2 > results.csv
```

Columns: scenario, target_throughput, total_requests, ok_requests, ko_requests, ko_pct, actual_rps,
min_ms, p25_ms, p50_ms, p75_ms, p99_ms, max_ms, mean_ms, stddev_ms

### View job

```bash
kubectl get jobs -l app.kubernetes.io/name=polaris-benchmarks
kubectl logs job/polaris-bench-batch-batch
```

## Sample findings

From an internal read/update run against a Postgres-backed Polaris (numbers are illustrative):

| Target rps | 1 replica RPS | 1R KO% | 1R p50 | 2 replica RPS | 2R KO% | 2R p50 |
|------------|---------------|--------|--------|---------------|--------|--------|
| 100 | 49 | 0% | 16ms | 49 | 0% | 16ms |
| 200 | 98 | 0% | 18ms | 98 | 0% | 18ms |
| 250 | 123 | 0.01% | 27ms | 133 | 12% | 257ms |
| 300 | 171 | 22% | 11.9s | 135 | 43% | 18.3s |

**Bottleneck was the PostgreSQL database** (CPU saturation, connection-pool exhaustion around
~100 actual rps). Two replicas performed *worse* than one due to DB contention.

Note: read replicas are **not supported** — Polaris requires read-your-writes consistency for
entity-cache validation and optimistic locking; async replicas cause stale reads →
`CommitFailedException`.
