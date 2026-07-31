# Polaris vs Lakekeeper Performance Benchmark Report

**Date:** 2026-07-23  
**Environment:** Azure Kubernetes, 1 replica (unless noted), PostgreSQL backend  
**Test tool:** Gatling 3.14.9  
**Workloads:** ReadUpdateTreeDataset (read-only, read-write)

---

## TL;DR

**Polaris wins on throughput and stability; Lakekeeper wins on low-load latency.**

- **Read-only:** Lakekeeper faster at low load (3-7ms vs 12-17ms p50), but Polaris scales ~1.5x higher before degradation
- **Read-write:** Polaris handles **4x more throughput** on D8ds_v5 (1004 vs 271 req/s) with lower error rates (Might be caused by heavy updates on several tables - doesn't reflect real usage)
- **Why the difference:** Architectural trade-off — Polaris stores metadata as blob in ADLS (cheap DB writes), Lakekeeper normalizes into ~13 PostgreSQL tables (expensive writes, but no ADLS dependency on reads)
- **Lakekeeper tuning:** OpenFGA costs ~16% throughput; adding replicas doesn't help (DB is the bottleneck)

**Bottom line:** Use Polaris for write-heavy or high-throughput workloads. Consider Lakekeeper for read-heavy, low-latency scenarios where ADLS independence and rich metadata queryability matter.

---

## Architectural Context

The performance difference stems from fundamentally different storage designs:

| Aspect | Polaris | Lakekeeper |
|--------|---------|------------|
| Metadata storage | Single blob (`metadata.json`) in ADLS | Normalized across ~13 PostgreSQL tables |
| DB row per table | 1 row in `entities` with `metadata-location` pointer | Multiple rows across snapshots, schemas, specs, sort orders, properties, logs, stats, encryption keys |
| Load operation | Few narrow SELECTs + ADLS GET | One wide query with ~13 LEFT JOINs + ARRAY_AGG |
| Commit operation | Single optimistic CAS UPDATE | 5-7 statements in transaction (write amplification) |
| ADLS dependency | Required for every load | None (metadata fully in DB) |
| Pool size | default 20 shared r+w | default 10r, 5w (might skew up some stats, but not those 500 on writes)

**Lakekeeper advantages:**
- Load doesn't touch object storage → lower, more stable latency
- Metadata queryable via SQL → server-side filtering (e.g., `?snapshots=refs`)
- Much nicer UI - richer context (snapshot history, schemas, partition specs, stats) without downloading/parsing `metadata.json`
- Supports MetadataChangeEvents to Kafka
- Metrics

**Lakekeeper disadvantages:**
- Higher DB load on commit (transaction overhead, N statements, write amplification)
- Larger storage footprint and more complex schema

**Summary:** Classic read/write trade-off. Polaris has cheap commits at the cost of ADLS round-trip on every load. Lakekeeper has expensive DB writes in exchange for fast, ADLS-independent loads and richer queryability. Both use optimistic CAS for concurrency (no locks).

---

## Executive Summary

| Metric | Lakekeeper | Polaris | Winner |
|--------|------------|---------|--------|
| Low-load latency | 3-7 ms | 12-17 ms | Lakekeeper |
| Read-only scalability | Degrades earlier | 1.5-2x higher ceiling | Polaris |
| Read-write stability | High error rates (34-63%) | Lower error rates (14-21%) | Polaris |
| Max throughput (D8ds_v5 r/w) | 271 req/s | 1004 req/s | Polaris (4x) |

---

## 1. Lakekeeper vs Polaris Comparison

### 1.1 READ-ONLY Workload

#### Summary Table

| DB Instance | Catalog | Max Stable req/s | p50 @ stable | Degradation Point | Max req/s | Error Rate @ max |
|-------------|---------|------------------|--------------|-------------------|-----------|------------------|
| D2ds_v5 | Lakekeeper | 180 | 7 ms | t300 (251 req/s) | 331 | 22% |
| D2ds_v5 | Polaris | 272 | 17 ms | t400 (343 req/s) | 334 | 26% |
| D4ds_v5 | Lakekeeper | 723 | 339 ms | t800 | 1172 | 33% |
| D4ds_v5 | Polaris | 818 | 46 ms | t1000 (926 req/s) | 1041 | 9% |
| D8ds_v5 | Lakekeeper | 1613 | 44 ms | t2000 (1660 req/s) | 2023 | 45% |
| D8ds_v5 | Polaris | - | - | - | - | - |

#### Detailed Metrics

##### D2ds_v5 (2 vCPU, 8 GB RAM)

| Catalog | Threads | req/s | p50 (ms) | p99 (ms) | % KO |
|---------|---------|-------|----------|----------|------|
| Lakekeeper | t100 | 90 | 4 | 423 | 0% |
| Lakekeeper | t200 | 180 | 7 | 231 | 0% |
| Lakekeeper | t300 | 251 | **3667** | 18579 | **3.4%** |
| Lakekeeper | t400 | 331 | 5012 | 22711 | 22% |
| Polaris | t100 | 90 | 9 | 28 | 0% |
| Polaris | t200 | 185 | 12 | 39 | 0% |
| Polaris | t300 | 272 | 17 | 155 | 0% |
| Polaris | t400 | 343 | 2590 | 8390 | 0% |
| Polaris | t500 | 327 | 15695 | 28508 | 0% |
| Polaris | t600 | 292 | 28869 | 60000 | 14% |

##### D4ds_v5 (4 vCPU, 16 GB RAM)

| Catalog | Threads | req/s | p50 (ms) | p99 (ms) | % KO |
|---------|---------|-------|----------|----------|------|
| Lakekeeper | t500 | 453 | 5 | 222 | 0% |
| Lakekeeper | t700 | 625 | 9 | 156 | 0% |
| Lakekeeper | t800 | 723 | 339 | 1375 | 0% |
| Lakekeeper | t900 | 757 | **3743** | 15363 | **1.1%** |
| Lakekeeper | t1000 | 844 | 4999 | 16998 | 8% |
| Polaris | t500 | 453 | 13 | 44 | 0% |
| Polaris | t700 | 636 | 15 | 74 | 0% |
| Polaris | t900 | 818 | 46 | 364 | 0% |
| Polaris | t1000 | 926 | **1260** | 3848 | 0% |
| Polaris | t1200 | 897 | 8438 | 14474 | 0% |
| Polaris | t1400 | 1052 | 6414 | 16978 | 10% |

##### D8ds_v5 (8 vCPU, 32 GB RAM)

| Catalog | Threads | req/s | p50 (ms) | p99 (ms) | % KO |
|---------|---------|-------|----------|----------|------|
| Lakekeeper | t1000 | 910 | 3 | 26 | 0% |
| Lakekeeper | t1500 | 1347 | 4 | 266 | 0% |
| Lakekeeper | t1800 | 1613 | 44 | 953 | 0% |
| Lakekeeper | t2000 | 1660 | **2618** | 9476 | 0% |
| Lakekeeper | t2100 | 1720 | 2914 | 11227 | **4.6%** |
| Lakekeeper | t2300 | 1987 | 5001 | 16203 | 41% |

---

### 1.2 READ-WRITE Workload

#### Summary Table

| DB Instance | Catalog | Max Stable req/s | p50 @ stable | Degradation Point | Max req/s | Error Rate @ max |
|-------------|---------|------------------|--------------|-------------------|-----------|------------------|
| D2ds_v5 | Lakekeeper | 90 | 22 ms | t200 | 230 | **55%** |
| D2ds_v5 | Polaris | 183 | 17 ms | t300 | 198 | 39% |
| D4ds_v5 | Lakekeeper | - | - | t500 (broken) | 795 | **63%** |
| D4ds_v5 | Polaris | ~500 | 3-17s | t500 | 665 | 52% |
| D8ds_v5 | Lakekeeper | 271 | 4 ms | t400 | 1404 | 63% |
| D8ds_v5 | Polaris | **1004** | 14 ms | t1200 | 1158 | 16% |

#### Detailed Metrics

##### D2ds_v5

| Catalog | Threads | req/s | p50 (ms) | p99 (ms) | % KO |
|---------|---------|-------|----------|----------|------|
| Lakekeeper | t100 | 90 | 22 | 2571 | 0% |
| Lakekeeper | t200 | 230 | 351 | 29394 | **55%** |
| Polaris | t100 | 91 | 13 | 129 | 0% |
| Polaris | t200 | 183 | 17 | 347 | 0% |
| Polaris | t300 | 190 | 11516 | 33383 | **21%** |
| Polaris | t400 | 198 | 21647 | 60001 | 39% |

##### D4ds_v5

| Catalog | Threads | req/s | p50 (ms) | p99 (ms) | % KO |
|---------|---------|-------|----------|----------|------|
| Lakekeeper | t500 | 795 | 17 | 15153 | **63%** |
| Lakekeeper | t600 | 490 | 388 | 21913 | 59% |
| Lakekeeper | t700 | 433 | 4770 | 32713 | 62% |
| Polaris | t500 | 459 | 3366 | 7484 | 21% |
| Polaris | t700 | 480 | 11939 | 23577 | 20% |
| Polaris | t900 | 505 | 16396 | 60000 | 28% |
| Polaris | t1200 | 601 | 13860 | 60001 | 42% |

##### D8ds_v5

| Catalog | Threads | req/s | p50 (ms) | p99 (ms) | % KO |
|---------|---------|-------|----------|----------|------|
| Lakekeeper | t300 | 271 | 4 | 548 | 0% |
| Lakekeeper | t400 | 246 | 23 | 27170 | **34%** |
| Lakekeeper | t600 | 738 | 6 | 15019 | 55% |
| Lakekeeper | t800 | 1404 | 549 | 16602 | 63% |
| Polaris | t500 | 454 | 12 | 54 | 0% |
| Polaris | t800 | 730 | 12 | 79 | 0% |
| Polaris | t1100 | 1004 | 14 | 193 | 0.3% |
| Polaris | t1200 | 1193 | **1931** | 3941 | **14%** |
| Polaris | t1500 | 1159 | 8483 | 15154 | 12% |

---

## 2. Lakekeeper Configuration Impact

Baseline: `lakekeeper-replicas-1-Standard_D8ds_v5`

### 2.1 OpenFGA Impact (Read-Only)

| Configuration | Max Stable req/s | p50 @ stable | Degradation Point | Max req/s | Error @ max |
|---------------|------------------|--------------|-------------------|-----------|-------------|
| **Without OpenFGA** | 1613 (t1800) | 44 ms | t1900 | 2023 | 45% |
| **With OpenFGA** | 1357 (t1500) | 74 ms | t1600 | 1485 | 11% |

**Impact:** OpenFGA reduces throughput by **~16%** and increases latency by **~2x**.

#### Detailed Comparison

| Threads | Without OpenFGA ||| With OpenFGA |||
|---------|---------|----------|------|---------|----------|------|
| | req/s | p50 (ms) | % KO | req/s | p50 (ms) | % KO |
| t1000 | 910 | 3 | 0% | 893 | 5 | 0% |
| t1300 | 1165 | 3 | 0% | 1180 | 9 | 0% |
| t1500 | 1347 | 4 | 0% | 1357 | 74 | 0% |
| t1700 | 1548 | 6 | 0% | 1417 | 2946 | 6% |
| t1800 | 1613 | 44 | 0% | 1485 | 5000 | 11% |

---

### 2.2 OpenFGA Impact (Read-Write)

| Configuration | Max Stable req/s | p50 @ stable | Degradation Point | Error @ degradation |
|---------------|------------------|--------------|-------------------|---------------------|
| **Without OpenFGA** | 271 (t300) | 4 ms | t400 | 34% |
| **With OpenFGA** | 273 (t300) | 6 ms | t400 | **43%** |

**Impact:** Minimal throughput difference, but **higher error rate** under load.

---

### 2.3 Connection Pool Size Impact (With OpenFGA)

| Configuration | t400 ||| t500 |||
|---------------|------|------|------|------|------|------|
| | req/s | p50 | % KO | req/s | p50 | % KO |
| **OpenFGA (default)** | 468 | 5 ms | **43%** | 541 | 5 ms | 48% |
| **OpenFGA + poolsize-20** | 364 | 6 ms | **0%** | 368 | 5700 ms | **92%** |

**Impact:** Larger pool helps at moderate load (0% vs 43% errors at t400), but **collapses catastrophically** at higher load (92% errors at t500).

---

### 2.4 Replica Count Impact (Read-Write)

| Configuration | t300 ||| t400 |||
|---------------|------|------|------|------|------|------|
| | req/s | p50 | % KO | req/s | p50 | % KO |
| **1 replica** | 271 | 4 ms | 0% | 246 | 23 ms | 34% |
| **2 replicas** | 270 | 5 ms | 0% | 221 | 224 ms | **36%** |

**Impact:** 2 replicas provide **no improvement** - nearly identical performance with slightly worse throughput. Bottleneck is elsewhere (likely database).

---

## 3. Key Findings

### 3.1 Lakekeeper vs Polaris

1. **Lakekeeper has lower latency at low load**
   - 3-7 ms vs 12-17 ms p50 at baseline
   - Better for low-throughput, latency-sensitive workloads

2. **Polaris scales better**
   - Maintains stable performance 1.5-2x longer before degradation
   - Lower error rates under pressure

3. **Read-write is problematic for Lakekeeper**
   - Fails earlier with higher error rates (34-63% vs 14-21%)
   - On D8ds_v5: Polaris achieves **4x higher throughput** (1004 vs 271 req/s)

4. **DB instance scaling**

   | Instance | Lakekeeper r/o | Polaris r/o | Lakekeeper r/w | Polaris r/w |
   |----------|----------------|-------------|----------------|-------------|
   | D2ds_v5 | 180 req/s | 272 req/s | 90 req/s | 183 req/s |
   | D4ds_v5 | 723 req/s | 818 req/s | broken | ~500 req/s |
   | D8ds_v5 | 1613 req/s | - | 271 req/s | 1004 req/s |

### 3.2 Lakekeeper Configuration

5. **OpenFGA reduces read-only throughput by ~16%** and doubles latency

6. **Adding replicas does not help** - bottleneck is elsewhere (database contention)

7. **Larger connection pool has marginal effect** - delays collapse but doesn't prevent it

---

## 4. Recommendations

1. **For read-heavy, low-latency workloads:** Consider Lakekeeper (3-7ms vs 12-17ms)

2. **For high-throughput or mixed workloads:** Use Polaris (better scaling, lower error rates)

3. **Lakekeeper read-write needs investigation:** Consistent high error rates suggest architectural issues

4. **OpenFGA adds overhead:** Factor in ~16% throughput reduction and 2x latency increase

5. **Scaling Lakekeeper horizontally (replicas) is ineffective:** Focus on database optimization instead

---

## Appendix: Test Configuration

- **Gatling Version:** 3.14.9
- **Test Duration:** ~1 minute per run
- **Metrics Collected:** Total requests, OK/KO counts, throughput (req/s), response time percentiles (min, p25, p50, p75, p99, max, mean, stddev)
- **DB Instances:**
  - Standard_D2ds_v5: 2 vCPU, 8 GB RAM
  - Standard_D4ds_v5: 4 vCPU, 16 GB RAM
  - Standard_D8ds_v5: 8 vCPU, 32 GB RAM