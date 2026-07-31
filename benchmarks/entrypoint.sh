#!/bin/bash
#
# Licensed to the Apache Software Foundation (ASF) under one
# or more contributor license agreements.  See the NOTICE file
# distributed with this work for additional information
# regarding copyright ownership.  The ASF licenses this file
# to you under the Apache License, Version 2.0 (the
# "License"); you may not use this file except in compliance
# with the License.  You may obtain a copy of the License at
#
#   http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing,
# software distributed under the License is distributed on an
# "AS IS" BASIS, WITHOUT WARRANTIES OR CONDITIONS OF ANY
# KIND, either express or implied.  See the License for the
# specific language governing permissions and limitations
# under the License.
#

set -e

# Azure Blob target for report upload. Override via env; defaults are illustrative only.
AZURE_STORAGE_ACCOUNT="${AZURE_STORAGE_ACCOUNT:?set AZURE_STORAGE_ACCOUNT}"
AZURE_STORAGE_CONTAINER="${AZURE_STORAGE_CONTAINER:-iceberg-benchmarks}"
# Public base URL where the container is served (e.g. blob endpoint or static-website host).
REPORT_BASE_URL="${REPORT_BASE_URL:-https://${AZURE_STORAGE_ACCOUNT}.blob.core.windows.net/${AZURE_STORAGE_CONTAINER}}"

SIMULATION=$1

case "$SIMULATION" in
  create-dataset)
    SIMULATION_CLASS="org.apache.polaris.benchmarks.simulations.CreateTreeDataset"
    ;;
  read-simulation)
    SIMULATION_CLASS="org.apache.polaris.benchmarks.simulations.ReadTreeDataset"
    ;;
  read-update-simulation)
    SIMULATION_CLASS="org.apache.polaris.benchmarks.simulations.ReadUpdateTreeDataset"
    ;;
  create-commits)
    SIMULATION_CLASS="org.apache.polaris.benchmarks.simulations.CreateCommits"
    ;;
  weighted-workload)
    SIMULATION_CLASS="org.apache.polaris.benchmarks.simulations.WeightedWorkloadOnTreeDataset"
    ;;
  *)
    echo "Unknown simulation: $SIMULATION"
    echo "Available: create-dataset, read-simulation, read-update-simulation, create-commits, weighted-workload"
    exit 1
    ;;
esac

echo "Running simulation: $SIMULATION_CLASS"
./gradlew gatlingRun --simulation "$SIMULATION_CLASS" -Dconfig.file="$APPLICATION_CONF_PATH" --no-daemon

# Upload report to Azure Blob using Azure CLI (uses managed identity)
echo "=== Starting report upload ==="
REPORT_DIR=$(ls -td build/reports/gatling/*/ 2>/dev/null | head -1)
echo "Report dir: $REPORT_DIR"
if [ -n "$REPORT_DIR" ]; then
  REPORT_NAME=$(basename "$REPORT_DIR")

  # Copy config to report dir for reference
  cp "$APPLICATION_CONF_PATH" "$REPORT_DIR/application.conf"
  echo "Simulation: $SIMULATION" > "$REPORT_DIR/benchmark-info.txt"
  echo "Timestamp: $(date -u +%Y-%m-%dT%H:%M:%SZ)" >> "$REPORT_DIR/benchmark-info.txt"

  echo "Uploading report: $REPORT_NAME"
  echo "Logging in with workload identity..."
  if [ -n "$AZURE_FEDERATED_TOKEN_FILE" ] && [ -n "$AZURE_CLIENT_ID" ] && [ -n "$AZURE_TENANT_ID" ]; then
    az login --service-principal \
      --username "$AZURE_CLIENT_ID" \
      --tenant "$AZURE_TENANT_ID" \
      --federated-token "$(cat $AZURE_FEDERATED_TOKEN_FILE)" \
      --allow-no-subscriptions 2>&1 || echo "az login failed with exit code $?"
  else
    echo "Missing workload identity env vars"
  fi
  echo "Uploading to blob storage..."
  az storage blob upload-batch \
    --account-name "$AZURE_STORAGE_ACCOUNT" \
    --destination "$AZURE_STORAGE_CONTAINER" \
    --destination-path "reports/${REPORT_NAME}" \
    --source "$REPORT_DIR" \
    --auth-mode login \
    --overwrite 2>&1 || echo "az storage upload failed with exit code $?"
  echo "Report available at: ${REPORT_BASE_URL}/reports/${REPORT_NAME}/index.html"
else
  echo "No report directory found"
fi
echo "=== Upload complete ==="
