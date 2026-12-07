# Competitor and market data: branch-level and legacy chain-level rows

TDS-10. Read together with `docs/TDS10_REINGEST_RUNBOOK.md` (the manual, separately approved re-ingest).

## The two stored shapes

| Shape | How a competitor product-month is stored | `competitor_scope` |
| --- | --- | --- |
| Legacy (every row written before TDS-10) | **One** row with the competitor's total across all branches, on the chain's best-selling branch. A second row holds the "unallocated" gap when the sheet total differs. | empty / NULL |
| Branch-level (rows written by the TDS-10 parser) | **One row per branch** that sold the product that month (zero cells dropped, negative cells kept as returns), plus one unallocated row for the gap (file total minus the branch sum). Every row carries one real branch, so the chain total is the sum of the rows. | `branch` |

Own-brand rows always worked per branch and carry no scope value.

The dedup key (`record_id` = `fact_<tenant>_<chain>_<store>_<supplier>_<barcode>_<date>`) and the Sell-Out read view (`SellOutReadSQL`, latest `replace_periods` batch per chain x month) are unchanged. Per-branch rows already have distinct keys because the store id is part of the key.

## The capability switch (per chain x month, derived from the stored rows)

Nothing is configured and no migration runs. A chain x month is **branch-level** when it holds at least one competitor row and **every** competitor row of that month has `competitor_scope = 'branch'`. A month with any legacy competitor row (a mix, for example a half-replayed month) is treated as legacy, so the old and the new rows of one month are never combined.

- The index is `domain.CompetitorScopeIndex`, built from the in-memory Sell-Out rows once per data version (`Client.CompetitorScopeIndex`, cached until uploads, syncs or the competitor replay change the data) and, for the Compare screen, inside `unitindex.Dataset`.
- A period (a date range or "all months") is branch-level only when every month of the period that holds competitor rows is branch-level (`CompetitorBranchLevelPeriod`).
- The Ask-data chat runs one aggregate probe (`COUNT(*)`, `COUNTIF(competitor_scope = 'branch')`) over the requested chain and period. A missing `competitor_scope` column (the table has not been touched by TDS-10 yet) counts as legacy.
- No startup DDL: the column is added by `ensureTable` the first time the new code writes Sell-Out rows. Read paths that reference the column are reached only when branch-level rows exist, so the column exists by then.

Before any re-ingest every month is legacy, so the merged code behaves exactly like the interim behaviour below.

## Behaviour per surface

| Surface | Legacy (or mixed) period | Branch-level period |
| --- | --- | --- |
| Sell-Out records page, export, BigQuery path | A branch filter with a full-market request returns the branch's own rows only. A named competitor returns no rows. Both carry `competitor_note_ar`. | A branch filter returns that branch's own rows and that branch's competitor rows (`competitor_scope = 'branch'`). A named competitor returns its rows of that branch. No note. |
| Compare (unit index) | Own sales are the branch's. Competitor references are chain peers, the volume share and per-branch competitor coverage are hidden. `scope.competitor_chain_only = true` with `competitor_note_ar`. `branch_only` is ignored. | A branch view uses the branch's own competitor peers (`ref_source = branch`). Below `LowCoverageN` peers it falls back to the chain peers (`chain_fallback`), unless `branch_only=true`. The branch volume share and competitor coverage are shown. `scope.competitor_branch_level = true`, no note. |
| Ask-data chat | `category_and_competitor_share` refuses a branch (`store` / `branch`) with `branch_competitor_data_unavailable`. | The tool answers for that branch with an exact store filter. The capability is set by the runner from the probe, never by the model. |
| Dashboard, Store Matrix, CPFR, Compare monthly | Unchanged: they read own rows or sums per barcode / supplier / month, so the extra competitor rows do not change them. | Same. |

Chain-level views (no branch selected) are the same in both shapes: sums over the rows are identical because the per-branch rows add up to the legacy chain row (the re-ingest checks this per chain x month before it writes anything).

## Why the chain total stays exact

The parser rounds the per-branch split in cents and puts the rounding residual on the largest branch. The processor validates a competitor product-month as a whole (the sum of its named branch rows), so a return in one branch does not drop that branch while the product-month total is valid. The anomaly detector collapses branch rows back to the product-month, so per-branch rows do not multiply anomaly counts. The unallocated gap row carries the difference between the file total and the branch sum.

## Re-ingest

The stored rows become branch-level only through the scoped competitor replay (`bqbackfill -kind=sell_out -scope=competitors`). It re-parses one archived workbook, compares chain x month revenue and units BEFORE and AFTER, and replaces only that archive's competitor rows in one atomic DELETE+INSERT. It keeps the archive's `batch_id`, `archive_id`, `source_file` and original `ingested_at`, so the read view's winning batch per chain x month cannot change. It is a dry run by default. Executing it needs an explicit `-dataset` and, for `tashil_analytics`, `-allow-prod`. Do not run it without Mohamed's go for production. Full steps: `docs/TDS10_REINGEST_RUNBOOK.md`.

## Memory

Cloud Run serves the Sell-Out rows from memory (4 GiB, `minScale = maxScale = 1`). After the re-ingest the served competitor rows grow from about 117k to about 470k. The loaders (BigQuery read and snapshot decode) intern the repeated string fields (store id and name, supplier, category, chain, tenant, scope, batch and file). Measured with `go test ./internal/service/bigquery -run xxx -bench SellOutFactsHeap -benchtime 1x` on 470k synthetic rows: about 640 B per row without interning and about 450 B with it, so roughly 210 MB for the competitor rows after interning. `ExportSnapshot` and `StagedUpload` hold transient copies of the row set, so watch the instance memory after the production re-ingest and the restart.
