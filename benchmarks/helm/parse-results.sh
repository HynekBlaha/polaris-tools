#!/bin/bash
# Parse Gatling HTML reports and create CSV summary
# Usage: ./parse-results.sh <reports-dir>

REPORTS_DIR="${1:-.}"

echo "scenario,target_throughput,total_requests,ok_requests,ko_requests,ko_pct,actual_rps,min_ms,p25_ms,p50_ms,p75_ms,p99_ms,max_ms,mean_ms,stddev_ms"

for report_dir in "$REPORTS_DIR"/*/; do
  [ -d "$report_dir" ] || continue

  INDEX_FILE="$report_dir/index.html"
  CONF_FILE="$report_dir/application.conf"

  [ -f "$INDEX_FILE" ] || continue

  # Get scenario name from directory
  SCENARIO=$(basename "$report_dir" | sed 's/-readupdatetreedataset.*//')

  # Get target throughput from config
  TARGET_RPS=""
  if [ -f "$CONF_FILE" ]; then
    TARGET_RPS=$(grep "throughput" "$CONF_FILE" | head -1 | sed 's/.*= *//' | tr -d ' ')
  fi

  # Parse "All Requests" row from HTML table (ROOT row)
  # Columns: Total, OK, KO, %KO, Cnt/s, Min, 25th, 50th, 75th, 99th, Max, Mean, StdDev
  STATS=$(grep -A20 'id="ROOT"' "$INDEX_FILE" | grep -o 'col-[0-9]*">[0-9.]*<' | sed 's/col-[0-9]*">//;s/<$//' | tr '\n' ',')

  TOTAL=$(echo "$STATS" | cut -d, -f1)
  OK=$(echo "$STATS" | cut -d, -f2)
  KO=$(echo "$STATS" | cut -d, -f3)
  KO_PCT=$(echo "$STATS" | cut -d, -f4)
  ACTUAL_RPS=$(echo "$STATS" | cut -d, -f5)
  MIN=$(echo "$STATS" | cut -d, -f6)
  P25=$(echo "$STATS" | cut -d, -f7)
  P50=$(echo "$STATS" | cut -d, -f8)
  P75=$(echo "$STATS" | cut -d, -f9)
  P99=$(echo "$STATS" | cut -d, -f10)
  MAX=$(echo "$STATS" | cut -d, -f11)
  MEAN=$(echo "$STATS" | cut -d, -f12)
  STDDEV=$(echo "$STATS" | cut -d, -f13)

  echo "$SCENARIO,$TARGET_RPS,$TOTAL,$OK,$KO,$KO_PCT,$ACTUAL_RPS,$MIN,$P25,$P50,$P75,$P99,$MAX,$MEAN,$STDDEV"
done | sort -t, -k2 -n
