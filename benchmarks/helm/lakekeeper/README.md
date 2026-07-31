# Lakekeeper Benchmarks (Helm)

Gatling benchmarks for the Lakekeeper Iceberg REST catalog, packaged as a Kubernetes Job.

Uses the **same image** as the `polaris` chart (built from this repo's [`benchmarks/`](../../),
which supports both Polaris and Lakekeeper via configuration). Only the Helm values differ. Image
tag **>= 1.1.1** is required (`1.1.0` added `api-prefix`, `token-endpoint`, `scope`, `catalog-name`,
`create-catalog`, `verify-location`; `1.1.1` added `shareConnections` to avoid client-side
ephemeral-port exhaustion at high throughput).

## Prerequisites

1. **Warehouse UUID.** Lakekeeper uses the warehouse UUID (not its name) as the Iceberg REST path
   prefix. Fetch it once for the existing warehouse and set `lakekeeper.warehouse` in `values.yaml`:

   ```bash
   TOKEN=$(curl -s -X POST \
     "https://login.microsoftonline.com/<tenant-id>/oauth2/v2.0/token" \
     -d grant_type=client_credentials \
     -d client_id=$OAUTH_CLIENT_ID \
     -d client_secret=$OAUTH_CLIENT_SECRET \
     -d 'scope=api://<app-id>/.default' | jq -r .access_token)

   curl -s -H "Authorization: Bearer $TOKEN" \
     "http://lakekeeper:8181/catalog/v1/config?warehouse=test" | jq -r .overrides.prefix
   ```

2. **OAuth secret.** The Job reads client credentials from a k8s Secret referenced by
   `lakekeeper.oauthSecret.*` (a service principal with catalog access). Create it, e.g.:

   ```bash
   kubectl create secret generic oauth-credentials \
     --from-literal=client-id=<client-id> \
     --from-literal=client-secret=<client-secret>
   ```

## Populate the dataset

`read-update` runs against an existing dataset, so populate the warehouse once first
(`createCatalog` is disabled — the warehouse must already exist):

```bash
helm install lakekeeper-bench-create ./ \
  --set reportFolder=lakekeeper-init \
  --set simulation=create-dataset \
  --set scenarios=null
```

## Batch mode (multiple scenarios)

```bash
helm install lakekeeper-bench-batch ./ --set reportFolder=lakekeeper-replicas-1
```

Reports upload to Azure Blob under the given folder:
`reports/<reportFolder>/<scenario>-readupdatetreedataset-<timestamp>/index.html`

## Analyze results

```bash
az storage blob download-batch \
  --account-name <storage-account> \
  --source <container> \
  --pattern "reports/lakekeeper-replicas-1/*" \
  --destination ./reports

../parse-results.sh ./reports/lakekeeper-replicas-1 > results.csv
```

## View job

```bash
kubectl get jobs -l app.kubernetes.io/name=lakekeeper-benchmarks
kubectl logs job/lakekeeper-bench-batch-batch
```
