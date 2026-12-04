# Tashil Data Sharing - Go Cloud Run Backend

High-throughput, low-latency multi-tenant backend service designed for Google Cloud Run, integrating Gemini 3.8 Flash AI ingestion, BigQuery streaming, and Firestore synchronization with strict Row-Level Security (RLS).

## Key Features
- **Gemini 3.8 Flash AI Agent**: Ingests unstructured/differing retail sales files (Carrefour, Fathalla, Gomla Market, Spinneys), performs column mapping, GTIN barcode normalization, store entity fuzzy resolution, and anomaly detection.
- **Near-Zero Cold Start**: Built with lightweight Go 1.22 compiled binaries (<25MB image size, boots in <50ms on Cloud Run).
- **Google BigQuery Integration**: Batch streaming of sell-out transaction facts with multi-tenant row partitioning.
- **Row-Level Security (RLS)**: Enforces tenant isolation (`tenant_id`) across all OLAP queries, mutations, and metadata lookups.
- **Full Fallback / Mock Engine**: Provides instant zero-setup local development experience while mirroring GCP production behavior.

## API Endpoints

| Method | Path | Description | Protected |
| :--- | :--- | :--- | :--- |
| `GET` | `/livez` | Container health probe (Cloud Run-safe) | No |
| `GET` | `/api/v1/health` | Same readiness probe via API prefix | No |
| `POST` | `/api/v1/ingest/upload` | Upload Excel/CSV file for AI ingestion | Yes (JWT) |
| `GET` | `/api/v1/analytics/executive-summary` | Bento Grid KPIs, chain shares, trend points | Yes (JWT) |
| `GET` | `/api/v1/analytics/records` | Paginated virtualized table records | Yes (JWT) |
| `GET` | `/api/v1/analytics/oos-monitor` | Out-of-Stock alert monitor | Yes (JWT) |
| `POST` | `/api/v1/analytics/oos-chat/ask` | Grounded Arabic BigQuery report chat (11 parameterized tools, server-side Western-digit number injection) | Yes (JWT) |
| `GET` | `/api/v1/analytics/oos-chat/tools` | Catalog of 11 allowlisted BigQuery tools & schema metadata | Yes (JWT) |
| `GET` | `/api/v1/analytics/oos-chat/quota` | Caller's per-user daily question cap status | Yes (JWT) |
| `GET` | `/api/v1/analytics/oos-chat/reports` | List private saved reports for authenticated user | Yes (JWT) |
| `POST` | `/api/v1/analytics/oos-chat/reports` | Save report (`snapshot` or `rerun` mode) | Yes (JWT) |
| `GET` | `/api/v1/analytics/oos-chat/reports/{id}` | Fetch saved report | Yes (JWT) |
| `PATCH` | `/api/v1/analytics/oos-chat/reports/{id}` | Rename, pin/unpin, or switch `snapshot`/`rerun` mode | Yes (JWT) |
| `DELETE` | `/api/v1/analytics/oos-chat/reports/{id}` | Delete saved report | Yes (JWT) |
| `POST` | `/api/v1/analytics/oos-chat/reports/{id}/rerun` | Re-execute saved report question on fresh BigQuery data | Yes (JWT) |
| `GET` | `/api/v1/stores` | Store catalog for tenant | Yes (JWT) |
| `GET` | `/api/v1/tenants` | List available enterprise tenants | Yes (JWT) |
| `GET` | `/api/v1/batches` | Recent ingestion batches | Yes (JWT) |

## Environment Variables
- `PORT`: HTTP port (default: `8080`)
- `PROJECT_ID`: Google Cloud Project ID
- `SMTP_HOST` / `SMTP_PORT` / `SMTP_USER` / `SMTP_PASS` / `MAIL_FROM`: Outgoing email for password-reset links (STARTTLS on 587 by default, implicit TLS on 465). `SMTP_PASS` should come from a Secret Manager secret. When any of them is missing the server logs that a reset was requested (no recipient, link or token) and sends nothing. `PUBLIC_BASE_URL` (default `https://www.data.sw-point.com`) is the base of the emailed link.
- `BIGQUERY_DATASET`: Dataset name (default: `tashil_analytics`)
- `GEMINI_API_KEY`: API key for Gemini 3.8 Flash
- `GEMINI_MODEL`: Model name (default: `gemini-3.8-flash`)
- `OOS_CHAT_PROVIDER`: Model provider for the OOS data-chat: `anthropic` (default) or `gemini`. Gemini is also used automatically when `ANTHROPIC_API_KEY` is empty or the monthly Anthropic budget is spent.
- `OOS_CHAT_MODEL`: Chat model (default for `anthropic`: `claude-sonnet-5-5`; with `OOS_CHAT_PROVIDER=gemini` it overrides `CHAT_GEMINI_MODEL`)
- `ANTHROPIC_API_KEY`: Anthropic API key (Secret Manager secret of the same name, mounted by the deploy workflow)
- `OOS_CHAT_FALLBACK_MODEL`: Optional second Claude model tried on 429/5xx/529/404
- `OOS_CHAT_MAX_OUTPUT_TOKENS`: `max_tokens` on the tool-planning Anthropic call (default: `1500`)
- `OOS_CHAT_FINAL_MAX_OUTPUT_TOKENS`: `max_tokens` on calls that can carry the final report; a truncated reply is salvaged up to its last complete element (default: `4096`)
- `OOS_CHAT_MAX_INPUT_TOKENS_PER_QUESTION`: After a question's calls consume this many input tokens, the next call must produce the final report (default: `100000`)
- `OOS_CHAT_MONTHLY_BUDGET_USD`: Estimated Anthropic spend ceiling per UTC month; when reached, questions are routed to Gemini (default: `180`)
- `OOS_CHAT_PRICE_INPUT_USD_PER_MTOK` / `OOS_CHAT_PRICE_OUTPUT_USD_PER_MTOK`: Prices used for the budget estimate (defaults: `2` / `10`, Claude Sonnet 5.5 base rates)
- `OOS_CHAT_MONTHLY_CREDIT_USD`: Provider credit shown on the Super Admin AI-usage page (default: `200`; display only)
- `CHAT_GEMINI_MODEL`: Gemini model for OOS BigQuery data-chat (default: `gemini-3.8-flash`)
- `CHAT_GEMINI_FALLBACK_MODEL`: Optional fallback Gemini model on 404/429/5xx (e.g., `gemini-3.5-flash`)
- `CHAT_DAILY_QUESTION_CAP`: Per-user daily question cap in UTC (default: `50`)
- `CHAT_BQ_ENABLED`: Enable dedicated read-only BigQuery client for chat tools (`true`/`false`)
- `CHAT_BQ_PROJECT_ID`: GCP project for chat BigQuery jobs (default: `tashil-data-sharing`)
- `CHAT_BQ_DATASET`: BigQuery dataset for chat tools (default: `tashil_analytics`)
- `CHAT_BQ_LOCATION`: BigQuery dataset location (default: `europe-west1`)
- `CHAT_SERVICE_ACCOUNT`: Provisioned keyless read-only SA (`tashil-chat-ro@tashil-data-sharing.iam.gserviceaccount.com`)
- `CHAT_BQ_IMPERSONATE_SA`: Optional keyless SA impersonation target (`tashil-chat-ro@tashil-data-sharing.iam.gserviceaccount.com`, see `docs/DEPLOY.md` for owner-approved deploy switch)
- `CHAT_BQ_MAX_BYTES_PER_QUERY`: BigQuery dry-run + `MaxBytesBilled` cap per tool query (default: `536870912` / 512 MiB)
- `CHAT_BQ_QUERY_TIMEOUT_SEC`: Per-query timeout in seconds (default: `15`)
- `JWT_SECRET`: Secret key for HMAC-SHA256 signature verification
- `USE_MOCK_SERVICES`: Force mock services for local execution (`true`/`false`)
