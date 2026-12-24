# Production deploy

Pushing to `main` runs `.github/workflows/deploy.yml`:

1. `go vet` + `go test ./...` (backend-go) and `flutter analyze` + `flutter test` (tashil_web).
2. Backend: `gcloud run deploy tashil-backend --source backend-go` (europe-west1) from the clean
   checkout. Deploy pins `--cpu=2 --memory=4Gi` and `--min-instances=1 --max-instances=1`
   until shared storage lands (#37), plus `--cpu-throttling` (request-based billing: CPU is
   allocated and billed only while a request is in flight, instead of CPU always on). The
   instance stays warm (`min-instances=1`, no cold start). To keep background async uploads
   and commits running under request-based billing, `GET /api/v1/jobs/{id}` long-polls for up
   to 15s while the job is still `running` (below the web client's 20s per-poll timeout), so a
   request stays in flight and the CPU stays allocated while the job works. Other settings
   (startup boost, gen2, archive volume, env vars and secrets incl.
   `BIGQUERY_SINK_ENABLED=true`) are kept. The
   commit SHA is written to `backend-go/data/build_commit.txt`, so `/api/v1/version` reports it.
   **Skip rule:** on `push` to `main`, Cloud Run deploy is skipped only when `backend-go/` and
   `.github/workflows/deploy.yml` are unchanged versus the **live** `/api/v1/version` `git_commit`
   (not `github.event.before`). That way a failed backend deploy followed by a web-only push still
   redeploys the backend. Empty, unreachable, or **malformed** live version JSON fail-safe to
   redeploy (`deploy=true`); they must not abort the job. `workflow_dispatch` always redeploys.
3. Web: `scripts/flutter_build_web.sh <n>` (pwa-strategy=none, kill-switch SW, version.json) and `firebase deploy --only hosting`.

### Web caching (firebase.json)

- `public, max-age=31536000, immutable`: `/main.*.dart.js`. `scripts/flutter_web_postprocess.py`
  copies the dart2js bundle to `main.<sha256[:16]>.dart.js` and rewrites `mainJsPath` in
  `flutter_bootstrap.js`'s `buildConfig` to it (the build fails if that entry is missing). A new
  build gets a new name, so returning users never re-download the ~1.2 MB (Brotli) bundle unless
  it changed, and a deploy can never serve a stale one (TDS-38).
- `public, max-age=0, must-revalidate, s-maxage=600`: `/`, `index.html`, `flutter_bootstrap.js`,
  `version.json`, `flutter_service_worker.js` and the un-hashed `main.dart.js` (kept as a fallback).
  The browser revalidates on every load; `public` + `s-maxage` let the Firebase CDN store them so it
  can answer `If-None-Match` / `If-Modified-Since` with `304`. **Do not use `no-cache` or `private`
  here:** Firebase Hosting does not cache those at the edge and then returns `200` with the full
  body for every conditional request (that was TDS-38). Every deploy purges the Hosting CDN, so the
  `s-maxage` never serves an old release.
- `no-cache`: everything else by default (SPA deep links such as `/dashboard`, the asset manifests,
  `MaterialIcons-Regular.otf` which is tree-shaken per build under the same name). The catch-all
  `**` also covers `/api/**`, so never make it `public`.
- `public, max-age=86400`: `canvaskit/**`, other fonts under `assets/`, `icons/**`, favicons,
  `apple-touch-icon.png`, `email/**`. These are not content-hashed, so no `immutable`. If a Flutter
  upgrade changes the engine, set `canvaskit/**` to `no-cache` for that deploy (main.dart.js and
  canvaskit.wasm must come from the same engine).
- Header rules are applied in order and later matches win: keep `/main.*.dart.js` last.
- `index.html` no longer unregisters service workers or clears Cache Storage on every load. It does
  that once, only when an old worker is still registered, and reloads once if `version.json`
  `app_version` differs from the version stamped into the page. The build must therefore stay
  `--pwa-strategy=none` (use `scripts/flutter_build_web.sh`, as deploy.yml does).
- Check after a deploy (expect `304` and an empty body on the second request of each pair):

  ```bash
  U=https://data.sw-point.com
  B=$(curl -s --compressed $U/flutter_bootstrap.js | grep -o '"mainJsPath":"[^"]*"' | cut -d'"' -f4)
  curl -sI -H 'Accept-Encoding: br' "$U/$B" | grep -i cache-control   # immutable
  for p in / /index.html /flutter_bootstrap.js; do
    E=$(curl -sI -H 'Accept-Encoding: br' "$U$p" | grep -i '^etag' | cut -d' ' -f2- | tr -d '\r')
    curl -s -o /dev/null -w "$p %{http_code} %{size_download}\n" -H 'Accept-Encoding: br' -H "If-None-Match: $E" "$U$p"
  done
  ```

  The first request after a deploy may be a CDN `MISS` (`200`); repeat it to see the `304`.

### Canonical host & same-origin `/api/**` (TDS-33)

- Hosted web builds route all API calls to the page's own origin (`https://www.data.sw-point.com/api/**`),
  which `firebase.json` rewrites to the `tashil-backend` Cloud Run service in `europe-west1`. Local dev
  (`localhost` / `127.0.0.1`) and native builds keep `cloudBackendUrl`, and `--dart-define=BACKEND_URL=...`
  always overrides.
- Canonical host is `https://www.data.sw-point.com` (matching `DefaultPublicBaseURL` in the backend).
  `tashil_web/web/tashil_boot.js` immediately redirects `data.sw-point.com` -> `www.data.sw-point.com`
  (preserving path, query, and hash) before Flutter boots.
- **Edge HTTP 301 redirect (Firebase Console, one-time infra step):** Firebase Hosting `firebase.json`
  cannot match hostnames in `redirects`. To issue an edge HTTP `301` before HTML is served, configure
  **Firebase Console → Hosting → Custom domains → `data.sw-point.com` → Redirect to `www.data.sw-point.com`**.

Docs-only changes (`**.md`, `docs/**`) do not deploy. Runs are serialized (`deploy-production`
concurrency group, never cancelled mid-deploy). It can also be started by hand (workflow_dispatch).

## Startup probe (zero-downtime rollouts)

The backend loads its data for ~3 minutes after it starts listening. `GET /readyz` returns
`503 {"status":"loading"}` until that load has finished (then the same auth check as `/livez`),
and the Cloud Run **startup probe** points at it, so a new revision only receives traffic once it
is warm; the previous revision keeps serving until then (max-instances is per revision).
`/livez` stays the cheap liveness endpoint (always 200 once auth users are loaded).

Service-level pin (Cloud Run keeps it on later `gcloud run deploy --source` runs, like the
startup-cpu-boost / always-on settings):

```
--startup-probe=httpGet.path=/readyz,httpGet.port=8080,initialDelaySeconds=180,periodSeconds=10,timeoutSeconds=5,failureThreshold=24
```

Cloud Run caps `failureThreshold × periodSeconds` at 240s and `initialDelaySeconds` at 240s, so
this allows 180s + 240s = 7 minutes (load ~3 min) and detects readiness within 10s after the
first check. If a load ever takes longer, the new revision fails and traffic stays on the old one.
The log line `Startup data load finished in …; /readyz now passes.` marks the moment. The flag is
not in `deploy.yml` (workflow edits need separate approval); add it next to `--cpu/--memory`
if the workflow is updated.

## Auth durability (single-instance stopgap)

Login users are hydrated from Firestore `tenant_users` at startup (seed only when the collection
is empty). Password / Active updates **persist to Firestore before** they become visible to
`GetUserByEmail` on that instance. Login also calls `EnsureAuthUsersFresh` so a peer (or a
restarted) instance converges within a few seconds.

**Until Cloud Run stays at one instance**, treat auth as single-writer/single-reader in practice.
Raising `max-instances` without a durable watch/versioned auth path will leave other instances
accepting stale passwords/Active until refresh/restart. Keep `--min-instances=1 --max-instances=1`
when integrating deploy.yml changes (#30 skip logic, #39 pin, #26 memory). The CI pin guard is
`scripts/check_cloud_run_one_instance.sh` (see `ci.yml`).

## Web version number

CI does not commit back to `main` (that would trigger another deploy). The sidebar version is
`deploy_version.txt` (last manual value, 22) + `github.run_number` of this workflow, so it only
goes up. `scripts/deploy_web.sh` still works for manual deploys, but it bumps
`deploy_version.txt` by 1, so a later CI number may repeat a manual one. Prefer CI.

## Auth

Workload Identity Federation, no service-account keys:

- Pool `github`, provider `github` (issuer `token.actions.githubusercontent.com`), condition
  `repository == omar-fathalla/Tashil-Data-Sharing && ref == refs/heads/main`.
- Service account `tashil-gh-deployer@tashil-data-sharing.iam.gserviceaccount.com`:
  run.admin, cloudbuild.builds.editor, artifactregistry.writer, firebasehosting.admin,
  serviceusage.serviceUsageConsumer, logging.viewer (build log streaming); storage.admin only on
  `gs://run-sources-tashil-data-sharing-europe-west1`; serviceAccountUser on `tashil-backend-sa`
  and the Cloud Build service account `564362209163-compute@developer.gserviceaccount.com`.

## Password-reset email (owner setup, not done by CI)

`POST /api/v1/auth/forgot-password` emails a 30-minute single-use link via SMTP. Until the five
settings below exist on the `tashil-backend` service the endpoint still answers its generic 200
and only logs `email delivery is not configured`; nothing is sent, no token is minted.

| Setting | Notes |
|---|---|
| `SMTP_HOST`, `SMTP_PORT` | provider relay, e.g. 587 (STARTTLS) or 465 (implicit TLS) |
| `SMTP_USER`, `SMTP_PASS` | provider credentials; keep `SMTP_PASS` in Secret Manager |
| `MAIL_FROM` | e.g. `Tashil <no-reply@sw-point.com>`; the domain needs SPF and DKIM at the provider |
| `PUBLIC_BASE_URL` | optional, defaults to `https://www.data.sw-point.com` |

```bash
gcloud run services update tashil-backend --region europe-west1 \
  --update-env-vars SMTP_HOST=...,SMTP_PORT=587,SMTP_USER=...,MAIL_FROM='Tashil <no-reply@sw-point.com>' \
  --update-secrets SMTP_PASS=SMTP_PASS:latest
```

The runtime service account needs `roles/secretmanager.secretAccessor` on that secret. The deploy
workflow keeps existing env vars and secrets, so this survives later deploys. The email's logo
images are served from `/email/*.png` on the web host (`tashil_web/web/email/`, regenerate with
`go run scripts/gen_email_assets.go`).

## OOS / BigQuery Data-Chat Read-Only Service Account (Owner-Approved Deploy Follow-Up)

A dedicated keyless read-only service account is provisioned in project `tashil-data-sharing` (`564362209163`):

- **Service account**: `tashil-chat-ro@tashil-data-sharing.iam.gserviceaccount.com` (no service-account keys)
- **BigQuery dataset**: `tashil_analytics` in `europe-west1`
- **Granted permissions**:
  - Dataset `READER` on `tashil-data-sharing:tashil_analytics`
  - Project `roles/bigquery.jobUser` on `tashil-data-sharing`
  - Secret Manager `roles/secretmanager.secretAccessor` on `GEMINI_API_KEY` and `ANTHROPIC_API_KEY` (runtime SA `tashil-backend-sa`)

Cloud Run configuration and IAM bindings are intentionally **not** modified automatically in PRs.
The exact, prepared-but-not-applied command sequence (preflight, IAM grant, env vars, verification, rollback) is in [`OOS_CHAT_ACTIVATION.md`](OOS_CHAT_ACTIVATION.md).
To activate `tashil-chat-ro@tashil-data-sharing.iam.gserviceaccount.com` for `/api/v1/analytics/oos-chat/*` at deploy time (requires owner approval):

1. **In-process keyless impersonation on `tashil-backend` (recommended while `maxScale=1` holds)**:
   - Grant `tashil-backend`'s runtime service account (`tashil-backend-sa@tashil-data-sharing.iam.gserviceaccount.com`) `roles/iam.serviceAccountTokenCreator` on `tashil-chat-ro@tashil-data-sharing.iam.gserviceaccount.com`.
   - Set Cloud Run env vars on `tashil-backend` (keeping `--min-instances=1 --max-instances=1`):
     - `CHAT_BQ_ENABLED=true`
     - `CHAT_BQ_LOCATION=europe-west1`
     - `CHAT_BQ_IMPERSONATE_SA=tashil-chat-ro@tashil-data-sharing.iam.gserviceaccount.com`
     - `CHAT_GEMINI_MODEL=gemini-3.8-flash` (and optional `CHAT_GEMINI_FALLBACK_MODEL=gemini-3.5-flash` if the endpoint rejects `gemini-3.8-flash`)
2. **Alternative (dedicated read-only chat service)**:
   - Run a separate read-only chat Cloud Run service directly with `--service-account=tashil-chat-ro@tashil-data-sharing.iam.gserviceaccount.com` (plus Firestore user access on `oos_chat_workspaces` / `oos_chat_question_logs` if saved reports and quotas are served from that service) and leave `CHAT_BQ_IMPERSONATE_SA` empty so ADC uses `tashil-chat-ro@tashil-data-sharing.iam.gserviceaccount.com` directly.

