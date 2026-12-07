# TDS-10 re-ingest runbook: per-branch competitor sell-out rows

Status: **written, NOT executed.** Mohamed approved the direction on 7 Dec 2026 (TDS-10). Do not run any step marked WRITE against production without his explicit go on the day. Everything marked READ is safe.
Project `tashil-data-sharing`, BigQuery `tashil_analytics` (prod) and `tashil_analytics_staging`, both in `europe-west1`. Archive bucket `gs://tashil-data-sharing-archive/archive/tenant-adeco/` (prod), `gs://tashil-data-sharing-archive-staging/...` (staging). Tenant `tenant-adeco`, chain `fathalla`.

## 0. Preconditions
1. The TDS-10 code PR is merged and deployed (it is backward compatible: on today's data nothing changes on screen). Confirm the live backend commit contains the `competitor_scope` column and `bqbackfill -kind=sell_out -scope=competitors`.
2. Mohamed has said "go" for production. Pick a quiet window and freeze uploads for the tenant (no sell-out upload, delete or commit while running).
3. `gcloud auth list` shows an account with BigQuery data editor on both datasets and Storage object viewer on the archive bucket.

## 1. Which files (verified READ 7 Dec 2026)
The read view serves one batch per chain x month. Today:

| Months | Archive id | File | Batch |
|---|---|---|---|
| 2025-01 .. 2025-04 | `arch_adeco_fathalla_1794700091020594784` | `2025 out.xlsx` (sheet `sale out2025`, MONTH column) | `batch_20261114234733_5b11d6a4` |
| 2026-01 .. 2026-11 | `arch_adeco_fathalla_1796571821938963964` | `40-Adco -2026.xlsx` (11 monthly sheets) | `batch_20261206154332_b6902808` |

Only these two are replayed. Do NOT replay the superseded files (`out26.xlsx` 1794675066095936748, `40-Adco -2026 (1).xlsx` 1795608285007306267, 1792255997606803322, the QA test file): a replay stamps a fresh `ingested_at`, which could make a superseded batch win. Before starting, re-run the Appendix A query (query below) and confirm the table above still holds. If a newer upload exists, stop and update this runbook.

(query in Appendix A)
Own-brand rows are NOT replayed (the tool replaces only `archive_id = X AND is_own_brand = false`), so product-master costs, the TDS-8 cost unification and own-brand totals are untouched.

## 2. BEFORE snapshot (READ)
Run the query in Appendix B (chain x year: sku_months, rows, avg stores per competitor SKU-month, revenue, units) and save the output with the date. Reference values on 7 Dec 2026 (named-branch competitor rows, served view):
- 2025 (Jan-Apr): 5,938 rows, 1.0 stores per SKU-month, revenue 140,742,660.06.
- 2026 (Jan-Nov): 18,409 rows (18,340 SKU-months), 1.09 stores per SKU-month, revenue 675,934,440.37; plus 1,671 unallocated rows, revenue 809,026.99.
- Per month competitor rows (Appendix A output, 7 Dec 2026): 2025-01 1,459; 02 1,495; 03 1,486; 04 1,501; 2026-01 1,626; 02 1,629; 03 1,625; 04 1,626; 05 1,688; 06 1,708; 07 1,734; 08 1,727; 09 1,718; 10 3,347 (includes unallocated rows); 11 1,652.
- Whole table `sell_out_facts`: 279,723 rows (all batches, including superseded).
Also record Compare and Sell-Out numbers for 3 branches (own-brand must not move) from the live site.

## 3. Backup (WRITE, create-only, safe)
```
bq cp -n tashil-data-sharing:tashil_analytics.sell_out_facts tashil-data-sharing:tashil_analytics.sell_out_facts_backup_<YYYYMMDD>_tds10
bq show tashil-data-sharing:tashil_analytics.sell_out_facts_backup_<YYYYMMDD>_tds10   # numRows must equal the source
```
(The repo already uses this naming: `sell_out_facts_backup_20261204`.) BigQuery time travel (7 days) is a second safety net: `SELECT ... FROM sell_out_facts FOR SYSTEM_TIME AS OF TIMESTAMP '<before>'`.

## 4. Staging dry run first (WRITE to staging only)
1. Copy prod to staging: `bq cp -n tashil_analytics.sell_out_facts tashil_analytics_staging.sell_out_facts` (staging has only the agg tables today).
2. Download the two source files READ-only to a local archive dir laid out like the server (`<dir>/archive/tenant-adeco/<archive id>_<file name>` plus its `entries/*.json` and `index.json` for the same ids):
   `gsutil cp "gs://tashil-data-sharing-archive/archive/tenant-adeco/arch_adeco_fathalla_1794700091020594784_2025 out.xlsx" .` and the same for the 2026 file and their entry json.
3. Dry run (no writes), for each archive:
   ```
   TASHIL_ARCHIVE_DIR=<dir> PROJECT_ID=tashil-data-sharing BIGQUERY_DATASET=tashil_analytics_staging USE_MOCK_SERVICES=true \
     go run ./cmd/bqbackfill -kind=sell_out -scope=competitors -tenant=tenant-adeco -archive-id=<archive id> -dataset=tashil_analytics_staging
   ```
   It must print BEFORE/AFTER per month and exit 0. Expected: AFTER rows about 83k (2025) and about 270k (2026) plus the unallocated rows; revenue and units per month identical to BEFORE (tolerance 0.005 EGP, 0 units); no duplicate `record_id`; duplicate-merge count about 5 to 11 per 2026 month. Any exit 1: stop and fix the code.
4. Execute on staging only: same command with `-execute` (`-dataset=tashil_analytics_staging` is required for `-execute`). Then run the checks in section 6 against `tashil_analytics_staging`. Optionally deploy a staging revision / run the backend locally with `BIGQUERY_DATASET=tashil_analytics_staging` and open Compare with a branch selected: the «الفرع فقط» option must appear and the chain-level banner must be hidden.

## 5. Production re-ingest (WRITE, only after Mohamed's go)
Order: 2025 file first, then 2026 file (each is one atomic DELETE+INSERT transaction; the old competitor rows of that archive are replaced in the same transaction, so readers never see a half state).
```
TASHIL_ARCHIVE_DIR=<dir> PROJECT_ID=tashil-data-sharing BIGQUERY_DATASET=tashil_analytics USE_MOCK_SERVICES=true \
  go run ./cmd/bqbackfill -kind=sell_out -scope=competitors -tenant=tenant-adeco -archive-id=<archive id> -dataset=tashil_analytics -allow-prod -execute
```
The tool bumps the shared Sell-Out data version so Cloud Run reloads memory within the poll interval. To force it right away, redeploy a revision (`maxScale=1`, so one instance) and watch the startup log line for the sell-out load; confirm the `_snapshot/state.json.gz` is rewritten (or is ignored after a version change). Do not upload or delete files in the app during the run.

## 6. Checks (READ), after staging and again after production
1. Chain invariant, per chain x month: `SUM(net_revenue)` and `SUM(quantity_sold)` of competitor rows (named + unallocated) equal the BEFORE snapshot. Expected named 2025 140,742,660.06, 2026 675,934,440.37 (the single colliding duplicate row seen in BEFORE, 18,410 sheet rows vs 18,409 stored, is merged, so a difference of that one row's revenue is acceptable only if it is listed explicitly).
2. Rows: competitor rows about 353k named (83k + 270k) plus unallocated; every row has `competitor_scope = 'branch'`; no NULL/empty store id; `COUNT(*) = COUNT(DISTINCT record_id)` over the served view.
3. Spread: average stores per competitor SKU-month about 14.0 (2025) and 14.6 (2026), was 1.0 / 1.09.
4. Independent cross-check vs the sheets (Python, same as the 7 Dec analysis): per month, per branch column, competitor sum of the sheet equals the BigQuery sum for 5 sampled branches; 100% of cells within 0.01.
5. Own-brand untouched: own rows count and revenue per month equal BEFORE (Fathalla own 2026 Jan-Nov 142,545,040; 2025 Jan-Apr 32,179,040.57 on 7 Dec).
6. Table view: the winning batch per chain x month is unchanged (the Appendix A query output identical, only competitor_rows differ).
7. Live app (read-only): Compare with one branch -> «الفرع فقط» present, banner hidden, competitor counts per branch plausible; Sell-Out with full market + a branch returns competitor rows for that branch only and its total across all branches equals the chain figure; Ask-data question about a branch competitor answers (no `branch_competitor_data_unavailable`); chain-level views unchanged; Upload archive totals unchanged.
8. Update Linear TDS-10, TDS-7 and the report doc with the AFTER figures; move TDS-10 to Testing then Done only after step 7.

## 7. Rollback
Trigger: any check in section 6 fails, or Mohamed asks. Everything before this step leaves the old data recoverable.
- Preferred (competitor rows of the replayed archive only):
  ```sql
  -- WRITE (prod). Replace the replayed archive's competitor rows with the backup copy in one statement sequence.
  BEGIN TRANSACTION;
  DELETE FROM `tashil-data-sharing.tashil_analytics.sell_out_facts`
   WHERE tenant_id='tenant-adeco' AND archive_id='<archive id>' AND NOT is_own_brand;
  INSERT INTO `tashil-data-sharing.tashil_analytics.sell_out_facts`
   SELECT * FROM `tashil-data-sharing.tashil_analytics.sell_out_facts_backup_<YYYYMMDD>_tds10`
   WHERE tenant_id='tenant-adeco' AND archive_id='<archive id>' AND NOT is_own_brand;
  COMMIT;
  ```
  (If the new `competitor_scope` column makes `SELECT *` mismatch, list the backup's columns explicitly.) Then bump the data version / redeploy a revision so memory reloads, and re-run section 6 steps 1, 5 and 6 to prove the numbers are back to BEFORE.
- Whole-table fallback (only if nothing else changed since the backup): `bq cp -f <backup table> tashil_analytics.sell_out_facts`.
- Code rollback: revert the TDS-10 PR. Legacy rows (empty `competitor_scope`) keep working with the #306 behaviour (chain-level banner, no «الفرع فقط»).
- After a rollback add a comment on TDS-10 with what failed.

## 8. Not in scope
Own-brand rows, product master, sell-in, Firestore, targets, TDS-8 cost unification (K x 0.81), TDS-9 target, plan files.


## Appendix A: winning batch per chain x month (READ)
```sql
-- READ-ONLY. Which batch/archive serves each chain x month, and how many competitor rows it holds.
WITH t AS (SELECT * FROM `tashil-data-sharing.tashil_analytics.sell_out_facts` WHERE tenant_id = 'tenant-adeco'),
win AS (SELECT IFNULL(chain_key, '') ck, IFNULL(period_month, '') pm,
 ARRAY_AGG(STRUCT(batch_id AS b, ingested_at AS ts) ORDER BY ingested_at DESC, batch_id DESC LIMIT 1)[OFFSET(0)] w
 FROM t WHERE IFNULL(write_mode, 'replace_periods') = 'replace_periods' GROUP BY 1, 2)
SELECT win.ck, win.pm, win.w.b AS batch_id, ANY_VALUE(t.archive_id) archive_id, ANY_VALUE(t.source_file) source_file,
       COUNTIF(NOT t.is_own_brand) competitor_rows, COUNTIF(t.is_own_brand) own_rows
FROM win JOIN t ON IFNULL(t.chain_key,'') = win.ck AND IFNULL(t.period_month,'') = win.pm AND t.batch_id = win.w.b
GROUP BY 1,2,3 ORDER BY 1,2
```

## Appendix B: BEFORE baseline (READ)
```sql
-- READ-ONLY. BEFORE baseline of the served competitor rows (tenant-adeco), per chain x year.
WITH t AS (SELECT * FROM `tashil-data-sharing.tashil_analytics.sell_out_facts` WHERE tenant_id = 'tenant-adeco'),
win AS (SELECT IFNULL(chain_key, '') ck, IFNULL(period_month, '') pm,
 ARRAY_AGG(STRUCT(batch_id AS b, ingested_at AS ts) ORDER BY ingested_at DESC, batch_id DESC LIMIT 1)[OFFSET(0)] w
 FROM t WHERE IFNULL(write_mode, 'replace_periods') = 'replace_periods' GROUP BY 1, 2),
v AS (SELECT t.* FROM t LEFT JOIN win ON IFNULL(t.chain_key, '') = win.ck AND IFNULL(t.period_month, '') = win.pm
 WHERE (IFNULL(t.write_mode, 'replace_periods') = 'replace_periods' AND t.batch_id = win.w.b)
 OR (IFNULL(t.write_mode, 'replace_periods') != 'replace_periods' AND (win.w.b IS NULL OR t.ingested_at > win.w.ts))
 QUALIFY ROW_NUMBER() OVER (PARTITION BY IFNULL(t.record_id, GENERATE_UUID()) ORDER BY t.ingested_at DESC, t.batch_id DESC) = 1),
c AS (SELECT chain_key, period_month, supplier, CAST(barcode AS STRING) bc, COUNT(DISTINCT store_id) stores, COUNT(*) n, SUM(net_revenue) rev, SUM(quantity_sold) qty
      FROM v WHERE NOT is_own_brand GROUP BY 1,2,3,4)
SELECT chain_key, SUBSTR(period_month,1,4) yr, COUNT(DISTINCT period_month) months, COUNT(*) sku_months, SUM(n) rows_, ROUND(AVG(stores),2) avg_stores_per_sku_month, ROUND(SUM(rev),2) rev, SUM(qty) qty
FROM c GROUP BY 1,2 ORDER BY 1,2
```

## Appendix C: implementation notes (added by the TDS-10 code PR)

These notes describe how the shipped tool behaves; they do not change any step above.

1. Flags. `-kind=sell_out -scope=competitors` needs `-archive-id`. `-tenant` defaults to `tenant-adeco`. Without `-execute` it is a dry run: it reads the BEFORE state from BigQuery (read-only), re-parses the archived file locally and prints the report; it writes nothing and stages nothing. `-execute` is refused unless `-dataset` is given explicitly, and refused for `tashil_analytics` unless `-allow-prod` is also given. The commands in sections 4 and 5 above therefore carry `-dataset=...` (the environment variable `BIGQUERY_DATASET` alone is not enough for `-execute`).
2. Dry-run exit code. The dry run exits 1 when any chain x month differs in revenue by more than 0.005 EGP or in units, when a `record_id` is duplicated, when a competitor row has an empty store id, when the archive's stored `replace_periods` rows (own-brand and competitor) do not carry exactly one batch id, when the stored competitor rows carry a different one, or when they are not `replace_periods`. Revenue is compared on the named-branch rows; the only difference allowed is the unallocated gap rows (see 7), which is printed as a `note:`. `-execute` runs the same checks first and refuses on any failure.
3. Scope of the write. One atomic DELETE+INSERT: `DELETE ... WHERE tenant_id = @tenant AND archive_id = @archive AND NOT is_own_brand AND supplier is not blank`, then INSERT of the re-parsed competitor rows. Own-brand rows of the archive are never read back, rewritten or deleted. The new rows keep the archive's `archive_id`, `source_file` and `write_mode=replace_periods`, and carry the batch id stored in BigQuery for the archive (see 7), not the one in the GCS metadata file.
4. `ingested_at`. The tool writes the new rows with the archive's ORIGINAL `ingested_at` (the latest one among its stored competitor rows), not a fresh timestamp, so the read view's winning batch per chain x month cannot change. Do not replay superseded archives anyway.
5. Mock services. The tool always uses mock Firestore and a mock agent (the file is parsed by the deterministic wide-matrix parser). It calls the same `noteSellOutWritten` hook as an upload, but with the mock Firestore that version bump stays local to the tool process. After a production `-execute` redeploy or restart the single Cloud Run revision (as already described in section 5) so memory reloads from BigQuery.
6. Memory. The served competitor rows grow from about 117k to about 470k. Cloud Run keeps all rows in memory (4 GiB, one instance); the dataset loaders intern the repeated string fields. Watch the instance memory after the production re-ingest and the restart.
7. Batch id (TDS-10 replay fixes). Every backend restart rewrites each archive's batch id in its GCS metadata file, while BigQuery keeps the original. The replay therefore reads the distinct `batch_id` of the archive's `replace_periods` rows in BigQuery (own-brand and competitor), requires exactly one, uses it in the safety check and on every written row, and keeps the original `ingested_at`. The report shows `batch=` (BigQuery) and prints a line when the metadata batch id differs; the metadata id is never written. More than one batch id, none, or competitor rows outside it fail the checks.
8. Branch columns vs the sheet total (`-competitor-total`). When a product's branch columns do not add up to the total column, `-competitor-total=sheet_total` (default) keeps the sheet total as the truth: the difference stays on the product's unallocated gap row, so the chain total of every product-month equals the sheet to the cent. `-competitor-total=branch_sum` keeps the branch columns instead and writes no gap rows. Either way, every such product (chain, month, supplier, barcode, branch sum, sheet total, gap) is listed in the report and logged as `[competitor-replay] ...`. Stored rows without gap rows are allowed to differ from the re-parse only by the booked gap.
9. The BEFORE query casts every aggregate to FLOAT64 (an INT64 `SUM(quantity_sold)` did not scan into the float field).
