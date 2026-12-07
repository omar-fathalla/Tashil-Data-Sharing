# Competitor and market data is chain-level only

## What is wrong in the stored data

The wide-matrix parser (`backend-go/internal/service/gemini/wide_matrix_parser.go`, the competitor
branch near lines 1461-1509 and 1611-1657) writes **one row per competitor product-month**. That row
carries the competitor's total across all branches (`namedRev`, `namedQty`), and it is stored on the
single best-selling branch (`topBranch`). A second row holds the "unallocated" gap when the sheet
total differs.

Consequences:

- Chain totals of competitor sales, market share and full-market numbers are correct.
- Any per-branch competitor, market-share or full-market number is wrong: a branch looks like it sold
  the whole chain's competitor volume, and every other branch looks like it sold none.

## Interim behaviour (no re-ingest, no data change)

Nothing in the stored rows or in the parser changed. The read paths treat competitor data as
chain-level and never present it as branch-level. The Arabic note is
`بيانات المنافسين متاحة على مستوى السلسلة فقط` (`domain.CompetitorChainOnlyNoteAR`).

| Surface | With a branch filter active |
| --- | --- |
| Sell-Out records page, export, BigQuery path | A full-market request returns own rows only. A request for a named competitor returns no rows. Both carry `competitor_note_ar`. |
| Compare (unit index) | Own sales are the branch's. Competitor references are always chain peers, the volume share is hidden, per-branch competitor coverage is removed. The scope carries `competitor_chain_only` and `competitor_note_ar`, and the page shows a banner. The old branch-only mode is gone. |
| Ask-data chat | The `category_and_competitor_share` tool refuses a branch (`store` / `branch`) with `branch_competitor_data_unavailable`. The model must tell the user that branch-level competitor data is not available and offer the chain-level answer. |
| Dashboard, Store Matrix, CPFR | No branch-level competitor or market-share view exists, so nothing is shown at branch level. |

## Proper fix (a separate change, needs a re-ingest)

1. Parser: emit one competitor row **per branch** per product-month from the per-branch observations
   (`activeObs`) instead of collapsing them onto `topBranch`. Keep the unallocated row as is. Own-brand
   rows already work this way.
2. Re-ingest every wide-matrix workbook after the parser change (replace-periods write mode), so the
   stored competitor rows are per branch. Existing row IDs are keyed by store, so the old single rows
   must be replaced, not added to.
3. Read paths: once the data is per branch, remove `guardBranchCompetitors`
   (`handlers/analytics_handler.go`), `Engine.competitorScope` (`unitindex`), and the
   `ErrBranchCompetitorUnavailable` refusal in `arabicqa/tools.go`, then restore branch-level
   competitor references with a low-coverage fallback to the chain.
4. Verify: for each chain and month, the sum over branches of the competitor rows must equal the
   chain competitor total from before the change.

Until step 2 is done, per-branch competitor numbers must not be shown.
