# OOS data chat: Cloud Run activation runbook

**Status: PREPARED, NOT APPLIED.** Nothing in this document has been run, and no PR changes Cloud Run or IAM.
Every command below needs the owner's explicit approval and is run by the owner (or by an agent after approval).

Until activation, `CHAT_BQ_ENABLED` is off in production. The web page at `/{tenant}/ask-data` then shows the calm
"الخدمة غير مفعّلة بعد" state (the chat routes answer 404/501/503, or 400 with an "unavailable" message) and
nothing else on the page is affected. The page is called "اسأل بياناتك"; the old URL `/{tenant}/oos` still
opens it and is rewritten to `/{tenant}/ask-data`.

## What gets activated

| Piece | Value |
| --- | --- |
| Project | `tashil-data-sharing` (`564362209163`) |
| Region / service | `europe-west1` / `tashil-backend` |
| Runtime service account | `tashil-backend-sa@tashil-data-sharing.iam.gserviceaccount.com` (confirm in step 1) |
| Read-only chat service account | `tashil-chat-ro@tashil-data-sharing.iam.gserviceaccount.com` (no keys) |
| BigQuery dataset | `tashil_analytics` (`europe-west1`), dataset `READER` + project `roles/bigquery.jobUser` already granted to the chat SA |
| Chat model | `CHAT_GEMINI_MODEL=gemini-3.8-flash`, fallback `CHAT_GEMINI_FALLBACK_MODEL=gemini-3.5-flash` |
| Instances | keep `--min-instances=1 --max-instances=1` (the in-memory auth cache is not multi-instance safe, see `DEPLOY.md`) |

Mode: **in-process keyless impersonation**. The backend runs as its normal runtime SA and impersonates
`tashil-chat-ro@...` for BigQuery only, so chat queries can never use the backend's wider permissions.

Env var names come from `backend-go/internal/config/config.go`:
`CHAT_BQ_ENABLED`, `CHAT_BQ_LOCATION`, `CHAT_BQ_IMPERSONATE_SA`, `CHAT_GEMINI_MODEL`, `CHAT_GEMINI_FALLBACK_MODEL`.
Optional tuning (defaults shown): `CHAT_DAILY_QUESTION_CAP=50`, `CHAT_BQ_MAX_BYTES_PER_QUERY=536870912`,
`CHAT_BQ_QUERY_TIMEOUT_SEC=15`, `CHAT_BQ_PROJECT_ID` / `CHAT_BQ_DATASET` (default to the backend's own project/dataset).

## Commands

```bash
PROJECT=tashil-data-sharing
REGION=europe-west1
SERVICE=tashil-backend
CHAT_SA=tashil-chat-ro@tashil-data-sharing.iam.gserviceaccount.com
```

### 1. Preflight (read-only)

```bash
# The runtime service account of the service
RUNTIME_SA=$(gcloud run services describe "$SERVICE" --project "$PROJECT" --region "$REGION" \
  --format='value(spec.template.spec.serviceAccountName)')
echo "$RUNTIME_SA"   # expected: tashil-backend-sa@tashil-data-sharing.iam.gserviceaccount.com

# Current scaling pin (expect autoscaling.knative.dev/minScale=1 and maxScale=1)
gcloud run services describe "$SERVICE" --project "$PROJECT" --region "$REGION" \
  --format='value(spec.template.metadata.annotations)'

# Current env (CHAT_* should be absent or CHAT_BQ_ENABLED=false)
gcloud run services describe "$SERVICE" --project "$PROJECT" --region "$REGION" \
  --format='yaml(spec.template.spec.containers[0].env)'

# The chat SA exists and has no user-managed keys
gcloud iam service-accounts describe "$CHAT_SA" --project "$PROJECT"
gcloud iam service-accounts keys list --iam-account "$CHAT_SA" --project "$PROJECT" --managed-by=user
```

The `GEMINI_API_KEY` secret is already used by the existing Arabic Q&A, so the runtime SA should already read it.
Confirm it is mounted before enabling: `gcloud run services describe ... --format='yaml(spec.template.spec.containers[0].env)'`
must list `GEMINI_API_KEY` from Secret Manager.

### 1b. Model provider: Anthropic Claude (default) with Gemini fallback

The chat uses the Anthropic Messages API with tool use (same 11 fixed tools, SQL validator, tenant scoping, read-only).
`.github/workflows/deploy.yml` mounts `ANTHROPIC_API_KEY` (Secret Manager) next to `GEMINI_API_KEY`
(`--update-secrets` only adds or updates the listed secrets; others are kept).

| Env var | Default | Purpose |
| --- | --- | --- |
| `OOS_CHAT_PROVIDER` | `anthropic` | `anthropic` or `gemini` (rollback switch: set `gemini`, no redeploy of code needed) |
| `OOS_CHAT_MODEL` | `claude-sonnet-5-5` | Claude model ID (shown in the UI footer) |
| `OOS_CHAT_MAX_OUTPUT_TOKENS` | `1500` | `max_tokens` on the first, tool-planning call of a question |
| `OOS_CHAT_FINAL_MAX_OUTPUT_TOKENS` | `4096` | `max_tokens` on every call that can carry the final JSON report (after tool results, forced final turn, repair turn). A reply cut off here is salvaged up to its last complete element instead of discarded |
| `OOS_CHAT_MAX_INPUT_TOKENS_PER_QUESTION` | `100000` | after this many input tokens the next call is forced to be the final report |
| `OOS_CHAT_MONTHLY_BUDGET_USD` | `180` | estimated monthly ceiling; reaching it routes questions to Gemini |
| `OOS_CHAT_PRICE_INPUT_USD_PER_MTOK` / `OOS_CHAT_PRICE_OUTPUT_USD_PER_MTOK` | `2` / `10` | USD per million tokens for the estimate; defaults are Claude Sonnet 5.5 base rates (docs.anthropic.com pricing, checked 2026-12-02), set both when `OOS_CHAT_MODEL` is another model |
| `OOS_CHAT_MONTHLY_CREDIT_USD` | `200` | the provider credit shown (and its remainder) on the Super Admin AI-usage page; display only |

Spend controls, in order: 50 questions/day/user, at most 3 tool rounds and 6 tool calls and one repair turn per question
(so at most 5 model calls), `max_tokens`, the per-question input-token ceiling, and the monthly ledger
(Firestore `oos_chat_ai_usage/<YYYY-MM>`, estimated from reported token usage, fails closed if unreadable).
Set a spend limit in the Anthropic console as the authoritative backstop; the ledger is an estimate.

Log lines (Cloud Run): `[oos-chat-ai-call] provider=anthropic model=... in=... out=... stop=...` per model call,
`[oos-chat-question] ... provider=... ai_calls=N in=... out=... cost_usd=...` per question,
`[oos-chat-ai-budget] ...` for ledger totals and budget routing, `[oos-chat-ai-truncated]` / `[oos-chat-salvage]` when a report hit the output cap and was salvaged, `[oos-chat-ai-retry]` when an Anthropic failure was retried on Gemini.

### 2. Allow the runtime SA to impersonate the chat SA (IAM change, owner approval)

```bash
gcloud iam service-accounts add-iam-policy-binding "$CHAT_SA" \
  --project "$PROJECT" \
  --member "serviceAccount:${RUNTIME_SA}" \
  --role roles/iam.serviceAccountTokenCreator
```

Scope is one service account only (the binding sits on the chat SA, not the project).

### 3. Turn the chat on (Cloud Run change, owner approval)

```bash
gcloud run services update "$SERVICE" \
  --project "$PROJECT" --region "$REGION" \
  --min-instances=1 --max-instances=1 \
  --update-env-vars "CHAT_BQ_ENABLED=true,CHAT_BQ_LOCATION=europe-west1,CHAT_BQ_IMPERSONATE_SA=${CHAT_SA},CHAT_GEMINI_MODEL=gemini-3.8-flash,CHAT_GEMINI_FALLBACK_MODEL=gemini-3.5-flash"
```

`--update-env-vars` only adds or changes these keys; all other env vars and secrets are kept. This creates a new
revision. It becomes ready after the ~3 minute data load (startup probe on `/readyz`); the previous revision keeps
serving until then. Later `gcloud run deploy --source` runs from CI keep these settings.

### 4. Verify

```bash
URL=$(gcloud run services describe "$SERVICE" --project "$PROJECT" --region "$REGION" --format='value(status.url)')
curl -fsS "$URL/readyz"

# With a real tenant user token (do not paste tokens into shared logs):
curl -fsS -H "Authorization: Bearer $TOKEN" -H "X-Tenant-ID: adeco" "$URL/api/v1/analytics/oos-chat/quota"
# expect 200 {"quota":{"limit":50,"used":...,"remaining":...}}
```

Then open `/adeco/ask-data` in the web app: the "الخدمة غير مفعّلة بعد" state should be gone, the quota chip should show
`المتبقي اليوم: N من 50`, and one real question should return a report. Check Cloud Run logs for
`oos-chat` errors (permission denied on impersonation means step 2 has not propagated yet; wait a minute and retry).
A healthy question logs `[oos-chat-question] ... status=ok tools=<tool names> bytes=<n>`. Every failed BigQuery tool
call logs `[oos-chat-tool-error] tool=... bigquery=true err=...` with the real BigQuery error; when no tool call
succeeds the question logs `status=data_unavailable` and the API returns 502 `data_source_unavailable` (the UI shows a
retryable error, not "insufficient data").

### 5. Roll back (any time)

```bash
# Fast: switch the chat off again (UI returns to the disabled state; the rest of the app is unaffected)
gcloud run services update "$SERVICE" --project "$PROJECT" --region "$REGION" \
  --min-instances=1 --max-instances=1 \
  --update-env-vars "CHAT_BQ_ENABLED=false"

# Full: also drop the impersonation grant
gcloud iam service-accounts remove-iam-policy-binding "$CHAT_SA" \
  --project "$PROJECT" \
  --member "serviceAccount:${RUNTIME_SA}" \
  --role roles/iam.serviceAccountTokenCreator
```

## Alternative: dedicated chat service

If the chat should be isolated from `tashil-backend`, deploy a second read-only service with
`--service-account="$CHAT_SA"` and leave `CHAT_BQ_IMPERSONATE_SA` empty. That service also needs Firestore access for
`oos_chat_workspaces` and `oos_chat_question_logs`, and its own pin of `--min-instances=1 --max-instances=1`.
The web app calls the same `/api/v1/analytics/oos-chat/*` paths, so a routing change would be needed. Not recommended
while a single instance is pinned.

## Front-end behaviour reference (for QA)

- Disabled backend: calm "الخدمة غير مفعّلة بعد" state with a "تحقق مرة أخرى" button.
- Quota: chip in the header, warning at 5 or fewer, error and blocked composer at 0 (also on a 429 `daily_quota_exceeded`).
- Report statuses: `ok`, `insufficient_data` (amber banner), `refused` (explanation banner). Only `ok` can be saved.
- Data source failure (502 `data_source_unavailable`): inline error on the question with a retry button.
- Saved reports are private per user (enforced by the backend). Snapshot keeps the figures; re-run asks again on fresh data
  and uses one question of the daily quota.
- Layout: side panel from 840dp, bottom sheet below. Arabic RTL by default; the card has its own English toggle.
