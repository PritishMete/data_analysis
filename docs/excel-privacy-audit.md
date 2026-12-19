# Excel secure-local processing and audit

The compact **Secure local mode** indicator appears only when the authorized
Excel task pane recognizes the workbook host, the guarded worksheet writer,
the local worksheet reader and query engine, an authorized workspace identifier,
and a valid HTTPS backend origin. Missing or mismatched components keep both
the scan control and scan handler blocked. **View privacy details** opens the modal checklist. The indicator describes runtime controls and does not assert a completed network audit.

## Request inventory

| Phase | Application request or operation | Workbook provenance |
| --- | --- | --- |
| Startup | Task-pane HTML, build assets, Flutter runtime/fonts and Microsoft Office.js. Optional sign-in SDKs are loaded when needed. | No workbook fields |
| Startup and background | Best-effort `GET /health` warmup and frontend heartbeat `GET /ping` where enabled. | Fixed paths, no workbook fields |
| Sign-in and authorization | Supabase identity/session validation and refresh, optional provider/captcha requests, Excel handoff POSTs under `/v1/excel-auth/handoff/` (create, claim, complete, cancel), and backend `GET /v1/authz/me` plus pending invitations when required. Existing sanitized authentication diagnostics can use `POST /v1/admin/events` or anonymous diagnostics. | Account/session, scoped authorization and allowlisted operational metadata only. Audit captures do not inspect credential fields or auth bodies. |
| Scan | Office.js reads the persisted selection or named worksheet. In-page profiling computes missing values, duplicates, key choices and the report. Large ranges may load the static `GET /excel_scan_worker.js` resource. Worker messages contain local in-memory rows and are not HTTP requests. | Report data and rows stay within Excel/task-pane processing |
| Immediately after scan | The writer issues a fresh `POST /v1/authz/check` with the authenticated workspace reference and fixed `worksheet.create` action. The outbound guard rejects other fields and redirects. The authorized Office.js writer creates or updates the separate report, then opens chat. | The request contains no workbook, sheet, row, column, filename or query. Office.js receives the report for the workbook write. |
| Chat and follow-up | Supported analytical operations execute the local planner and engine. Unsupported workbook operations do not fall back to remote AI. Explicit worksheet creation uses fresh authorization. Explicit Excel mutation workflows may register a protected original, check its resource permissions or request a working copy via `/v1/authz/datasets/register`, `/v1/authz/check` and `/v1/authz/working-copies` with opaque IDs. Optional currency conversion reads fixed USD quotes via `GET /currency/rates`. | Identifiers are scoped or derived through the existing digest. Public quote targets are fixed independently of the worksheet and query. |

This is an inventory of repository-owned edges. Office host synchronization,
resource loads outside the JavaScript wrappers, redirects, and background
requests in other contexts require an independent capture. Managed dataset and
explicit cloud upload workflows are separate from this Excel scan.

## Synthetic audit

1. Run `node apps/flutter_app/test/excel_privacy_audit_test.js` for the
   automated contract. It exercises the local profiling and query code, the
   real authorization request builder and synthetic leak rejection.
2. In Mac Excel, use a blank synthetic workbook. Name the worksheet
   `AuditWorksheetS5N3` and select exactly A1:A3 containing
   `AuditHeaderZ9K6`, `AuditCellB8R2`, and `AuditSyntheticValueQ4P1` in order.
   Open Pipelines and choose Active Selection.
3. Open **View privacy details**, then press and hold the **Excel scan privacy**
   dialog title to run the developer audit. That gesture remains inactive
   unless the authenticated secure-local runtime validates the exact
   synthetic worksheet and cells. The observer loads on demand. It wraps
   task-pane fetch, XHR and beacons while the regular scan, authorized report
   write and fixed synthetic query run, then removes its wrappers.
4. Read the **Synthetic privacy audit** dialog. A pass requires both local
   operations to complete and an inspected worksheet authorization request.
   Reports contain allowlisted endpoint, request type, and detection/coverage
   flags only. No credentials, payloads or worksheet contents are recorded.
   This in-pane audit does not cover native Office transport, static resource
   loads, or background traffic in another context. Those paths require
   independent capture if they are in scope.

The source workbook is preserved. This change does not change authentication,
authorization decisions, or the approval needed for a merge or deployment.

## Mac evaluation suite

Run `node apps/flutter_app/test/excel_mac_evaluation_test.js` for the offline
synthetic evaluation. It reports expected and actual outcomes, accuracy,
coverage, confidence, per-case response time, failure reasons, and P50/P95
latency. The suite covers filters, mixed AND/OR logic, grouping, averages,
quality checks, duplicate and key analysis, link-ID extraction, ambiguity, and
a 5,000-row local dataset. The synthetic privacy audit contract remains in
`excel_privacy_audit_test.js`.

The local aggregation engine also supports explicit `median <measure> by
<dimension>` and `mode <measure> by <dimension>` requests. These calculations
run in the task pane and return `local_secure: true` with a statistic
verification diagnostic. Unsupported or ambiguous requests continue to return
an explicit review error.

## Scan timing

During an Excel scan the task pane displays `Scanning… <seconds> s`. When the
scan completes, the pane keeps `Scan duration: <seconds> s` visible in AI Chat.
The same duration is written as `Scan Duration` in the generated
`Quality_Report`. The value is measured locally in the task pane and is never
included in an outbound request.

## Windows Excel audit

The same developer-only synthetic audit can be run in Windows Excel with the
exact fixture worksheet and markers above. Each captured request contains only
the endpoint, HTTP method, request type, timestamp, host platform and Boolean
detection flags. Credential and token headers are detected by header name only,
with their values excluded from inspection and storage. Normal users never
install the observer.
