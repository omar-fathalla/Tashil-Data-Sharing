# Flutter web Semantics test IDs

Stable identifiers for Playwright / Maestro / Patrol against the Flutter web
accessibility tree (`flt-semantics-identifier`, plus `aria-label` / Semantics
`label` where set).

Opt-in at startup on web via `SemanticsBinding.instance.ensureSemantics()` in
`tashil_web/lib/main.dart` when the initial URL has `?semantics=1` or
`?e2e=1` (Playwright uses `withAutomationSemantics()`). Forced semantics are
**not** enabled for normal production loads — the flt-semantics DOM glass pane
was swallowing native mouse clicks on sidebar Compare while on Pricing.
Screen readers still enable semantics through the engine a11y path.

## Naming scheme

Kebab-case tokens. Prefer a short **area prefix**, then the control role.

| Pattern | Meaning | Examples |
|---------|---------|----------|
| `login-*` | Tenant login form | `login-email`, `login-password`, `login-submit` |
| `logout` | Sign out | `logout` |
| `nav-*` | Shell navigation destinations | `nav-sell-out`, `nav-sell-in`, `nav-pricing`, `nav-compare` |
| `sellout-*` / `sellin-*` | Page-scoped upload / Targets controls | `sellout-upload-button`, `sellout-targets-add`, `sellin-uploaded-files` |
| `upload-choose-file` | Smart Upload dropzone “choose file” | `upload-choose-file` |
| `uploaded-files-list` | Uploaded-files table / list region | `uploaded-files-list` |
| `file-row-<archiveId>-<name>` | One archive row (unique by archive id) | `file-row-abc123-sales-jan.xlsx` |
| `file-delete-<archiveId>-<name>` | Per-row delete action | `file-delete-abc123-sales-jan.xlsx` |
| `delete-confirm` / `delete-cancel` | Delete confirmation dialog actions | `delete-confirm` |
| `snackbar-*` | Snackbar / toast feedback | `snackbar-error`, `snackbar-success`, `snackbar-message` |
| `oos-chat-send` / `oos-chat-input` | OOS data chat composer (`/{tenant}/ask-data`) | `oos-chat-send` |
| `oos-chat-save` / `oos-chat-saved-toggle` | Save an answer / open saved reports sheet (compact) | `oos-chat-save` |
| `compare-*` | Compare page (`/{tenant}/compare`) controls, KPIs and tabs | `compare-filter-branch`, `compare-kpi-index`, `compare-sku-<barcode>` |

### File / archive token sanitization

`<archiveId>` and `<name>` are lowercased with non `[a-z0-9._-]` runs replaced
by `-` (see `TestIds.fileToken`). Archive id is always included so two rows with
the same file name stay unique.

### Nav uniqueness rule

Each `nav-*` id is attached to **exactly one** interactive face per destination
(e.g. NavigationRail / Drawer `icon` only — never also `selectedIcon` / `label`).
Compact “More” sheet items for Sell-Out / Sell-In also carry `nav-sell-out` /
`nav-sell-in`.

## Identifier catalog

| ID | Element |
|----|---------|
| `login-email` | Login email field |
| `login-password` | Login password field |
| `login-submit` | Login button |
| `logout` | Logout control (rail / compact "More" sheet / profile) |
| `nav-sell-out` | Navigate to Sell-Out |
| `nav-sell-in` | Navigate to Sell-In |
| `nav-returns` | Navigate to المرتجعات (Returns) |
| `sellout-upload-button` | Sell-Out archive “upload / choose file” (Uploaded Files tab) |
| `sellout-targets-tab` | Sell-Out explorer **المستهدفات** tab |
| `sellout-targets-add` | Sell-Out Targets toolbar **إضافة مستهدف** (upload/template hidden) |
| `sellout-targets-export` | Sell-Out Targets toolbar **تصدير** |
| `sellout-target-detail-back` | Sell-Out target detail page **رجوع** |
| `sellin-upload-button` | Sell-In “upload / choose file” |
| `upload-choose-file` | Smart Upload portal choose-file button |
| `tashil-file-input` | Persistent hidden `<input type="file">` DOM id / `data-testid` (Playwright `setInputFiles`) |
| `upload-commit-confirm` / `upload-commit-cancel` | Sell-Out staged preview commit dialog |
| `sellout-uploaded-files` | Sell-Out “Uploaded Files (N)” tab |
| `sellin-uploaded-files` | Sell-In “Uploaded Files (N)” tab |
| `uploaded-files-list` | Uploaded files list / table |
| `file-row-<archiveId>-<name>` | Row for that archive (label includes file name) |
| `file-delete-<archiveId>-<name>` | Delete for that archive |
| `delete-cancel` | Cancel on delete confirm dialog |
| `delete-confirm` | Confirm delete |
| `snackbar-error` | Error snackbar |
| `snackbar-success` | Success snackbar |
| `snackbar-message` | Warning / info snackbar |
| `compare-refresh` / `compare-export` / `compare-clear-filters` | Compare header actions |
| `compare-filter-chain` / `compare-filter-branch` (search of the chain's branches) / `compare-filter-month` / `compare-filter-category` | Compare filter groups (chain chips, branch search, month chips, category chips) |
| `compare-filter-year-<year>` | Compare year segment |
| `compare-branch-only` | Compare «الفرع فقط» segment (shown once a branch is picked) |
| `compare-search` | Compare SKU search field |
| `compare-scope-banner` | Compare scope banner (chain · branch · month, «شامل الضريبة») |
| `compare-kpi-index` / `compare-kpi-coverage` / `compare-kpi-position` / `compare-kpi-leader` / `compare-kpi-share` | Compare KPI cards |
| `compare-tab-index` / `compare-tab-ladder` / `compare-tab-offers` / `compare-tab-quality` / `compare-tab-ai` | Compare sections |
| `compare-sku-<barcode>` | Expands / collapses one Adeco SKU's inline panel under its row |
| `compare-panel-<barcode>` | The inline SKU panel |
| `compare-panel-export` / `compare-panel-close` | Panel «تصدير» (CSV) and «إغلاق» |
| `compare-panel-head-to-head` / `compare-panel-coverage` | Panel head-to-head strip and coverage strip |
| `compare-brand-<brand>` | A brand roll-up row in the panel's competitor table (toggles its SKUs) |
| `compare-peer-menu-<barcode>` | The ⋮ button of a competitor row in the SKU panel; opens the actions menu |
| `compare-peer-<chart\|pin\|unpin\|exclude\|unexclude>-<barcode>` | Items of that menu: add to / remove from the price chart, pin, exclude a competitor (only in the DOM while the menu is open) |
| `compare-ai-run-batch` / `compare-ai-generate-all` / `compare-ai-stop` / `compare-ai-page-prev` / `compare-ai-page-next` | AI suggestion queue header and pager |
| `compare-ai-<approve\|reject>-<suggestion id>` / `compare-ai-approve-all-<own barcode>` | Approve / reject suggestions |
| `compare-override-<barcode>` / `compare-override-save` | Open / save the pack-size form |

## Interactive controls (required for Playwright)

Upload / delete / dialog actions must use `TestSemantics.button` (or
`Semantics(button: true, onTap: …, container: true, excludeSemantics: true)`).

Without an owned `onTap`, DataTable archive actions collapse into
`role="cell"` and Playwright clicks are intercepted by `flutter-view`.

## Playwright tip

```js
page.locator('[flt-semantics-identifier="login-email"]')
// Tenant path must be explicit (absolute `/` drops `/adeco`):
await page.goto('/adeco')

// Prefer natural locator.click (hit-tests the semantics node). Controls must
// own Semantics onTap / TestSemantics.button|textField so flutter-view does
// not intercept.

// Sell-Out file pick (prefer setInputFiles; do not rely on filechooser alone):
await page.locator('[flt-semantics-identifier="sellout-upload-button"]').click()
await expect(page.locator('#tashil-file-input')).toHaveAttribute('data-armed', 'true')
await page.locator('#tashil-file-input').setInputFiles('fixtures/sellout-qa-preview.xlsx')

// Delete: assert role=button, open dialog, cancel (non-destructive):
await page.locator('[flt-semantics-identifier^="file-delete-"]').first().click()
await page.locator('[flt-semantics-identifier="delete-cancel"]').click()
```

File-delete / file-row ids are `file-delete-<archiveId>-<slugified-name>` /
`file-row-<archiveId>-<slugified-name>` via `TestIds.fileToken` (archive id +
slugified filename).

Playwright smoke uses `deviceScaleFactor: 1`. Hit-test coverage at DPR 2 is
limited to `sellout-semantics-clickable.spec.ts`.

Constants live in `tashil_web/lib/core/testing/test_semantics.dart` (`TestIds`).

## E2E notes (live / automation)

### `file-delete` / `file-row` id shape

Dynamic ids are **`file-delete-<archiveId>-<slugified-filename>`** (and the same
pattern for `file-row-…`). Both segments run through `TestIds.fileToken`
(lowercase; non `[a-z0-9._-]` → `-`). Example:

`file-delete-arch_adeco_fathalla_1792255997606803322-2025-out.xlsx`

Do not look up by filename alone; always include the archive id.

### Nav / login hit targets vs `devicePixelRatio` (known, do not block)

On some Chrome sessions (Retina Mac / self-hosted `tashil-mac`), Flutter web
Semantics hit-boxes for `login-email`, `nav-sell-out`, `nav-sell-in`, etc. can
sit roughly **2×** away from the painted control (Playwright reports
`outside of the viewport` even when `deviceScaleFactor: 1` and
`--force-device-scale-factor=1` are set; `window.devicePixelRatio` may still
read `1` while `getBoundingClientRect().x` is ~`2 × viewportWidth`).

**CI approach (`e2e/`):**

- Assert `flt-semantics-identifier` presence/uniqueness as usual.
- Drive login typing/click via accessible **roles** (`textbox` Email/Password,
  `button` Login) — see `typeLoginEmail` / `typeLoginPassword` /
  `clickLoginSubmit` in `e2e/helpers/flutter.ts`.
- `clickSemantics` tries a natural locator click first, then role+name, then
  a DOM `focus`+`click` on the Semantics node (Flutter’s bridge still fires).

Tracking only for a deeper engine fix — not a merge blocker.
