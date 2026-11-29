# InsightFlow outbound-request inventory

This inventory covers the maintained Flutter application under
`apps/flutter_app/lib`. It includes direct `package:http` calls, injected HTTP
clients, Dio, multipart requests, streamed uploads, the web interop request,
diagnostics, and the service calls reached from `DataScreen`.

## Enforcement contract

- `INSIGHTFLOW_SECURE_LOCAL_ONLY` defaults to `true`. In that mode any path
  without a local equivalent returns a local-only result or a privacy denial
  before creating or handing a request to a transport. It never silently
  falls back to remote processing.
- A deployment that sets the flag to `false` still fails closed. The caller
  must grant a `PrivacyConsentRequest` whose operation, exact destination URI
  (including query parameters), dataset/data-scope revision, data
  description, operation description, and sensitive-content description all
  match the request. The guard is the last operation before `send`, `post`,
  `get`, or the Dio hand-off.
- `DataScreen` scopes consent to the managed dataset/version/working-copy or
  to a revisioned workbook/uploaded-file scope. Loading, clearing, or locally
  transforming a file increments the revision, so consent does not silently
  carry over to a different dataset.
- Telemetry consent is a separate `PrivacyOperation.telemetry` grant. It is
  not inferred from a dataset-processing grant, authentication, or a prior
  operation. Denial, missing consent, and revocation stop queued telemetry
  before session creation, claim, or event transmission.

## Dataset and analytical processing

| Call site | Destination | Data classification | Consent gate and local behavior |
| --- | --- | --- | --- |
| `features/dashboard/data_screen.dart` direct query and sentiment paths | `/smart_query`, `/sentiment_analysis` | Uploaded-file bytes/CSV rows, workbook rows, schemas, selected values, filters, query text, and derived query results. Managed requests may contain dataset identity instead of a copied file, while uploaded-file requests are multipart. | Exact `remoteFileUpload` request immediately before `http.Request`/`http.MultipartRequest.send`. Local query/sentiment engines are preferred; secure-local unsupported requests stop without remote fallback. |
| `DataScreen.analyzeData` and report methods | `/analyze`, `/analyze-report`, `/analyze-report-focused` | CSV/multipart bytes built from actual worksheet or uploaded-file rows, headers/schema, selected analysis options, and derived analytical content. | Exact `remoteFileUpload` consent immediately before each streamed multipart send. Secure-local mode uses local analysis where available and otherwise returns a privacy denial. |
| `DataScreen._runCleaningSteps` | `/clean_data` | Multipart CSV/worksheet rows, schema, cleaning operations, and derived cleaned data. | Exact `datasetCleaning` consent immediately before `request.send`; secure-local mode does not use this path. |
| `DataScreen` business-context analysis | `/analysis_business_context` | Selected analysis/profile context, filter/query selections, schemas, and derived report/profile content. | Exact `chatPlanning` consent immediately before the JSON post; no workbook fallback is sent without consent. |
| `DataScreen._loadManagedDatasetProfile` | `/v1/managed-datasets/{id}/profile` or working-copy profile | Remote managed-dataset identity and profile response used for analysis; the request itself has no workbook body, but the response is derived dataset metadata. | Exact scoped `remoteFileUpload` consent before the GET in the data-processing screen. Authenticated control-plane reads outside `DataScreen` are listed as an exception below. |
| `DataScreen` agentic command/filter/name paths | `/agentic_command`, `/agentic_filter_plan`, `/agentic_filter_intent`, `/parse_command`, `/agentic_sheet_name` | Natural-language query, sheet/column schema, typed filter values, selected operation context, and derived planner metadata; no workbook rows are allowed in metadata-only payloads. | Exact `chatPlanning` consent per route, plus metadata-payload validation. Local deterministic planners and sheet-name generation remain available; secure-local unsupported requests stop. |
| `DataScreen` agentic categorization | `/agentic_categorize` | Actual worksheet rows, headers, selected categorization config, and derived categorized data. | Exact `remoteFileUpload` consent immediately before JSON post. Secure-local categorization is deterministic/local and uses no remote fallback. |
| `DataScreen` location enrichment | `/location/enrich` | Worksheet rows and location fields, schemas, and derived location suggestions. | Exact `locationEnrichment` consent immediately before JSON post. Secure-local mode returns a blocked result. |
| `core/interop/excel_interop_web.dart` | `/api/clean/dynamic_backtrack` | Serialized transformation options including worksheet rows/derived dataset content used by the backtrack operation. | Exact `remoteFileUpload` consent immediately before the web HTTP post; secure-local mode returns without posting. |
| `core/services/data_cleaning_service.dart` | `/clean_data` | Raw file bytes, filename, cleaning configuration, and backend-derived cleaned/export data. | `datasetCleaning` gate is after multipart body assembly and before `client.send`; a missing/revoked grant is caught as a failed local result. |
| `core/services/agentic_cleaning_service.dart` | `/agentic_clean_preview` and `/agentic_clean_data` | Preview: cleaning instruction and available column names. Full cleaning: raw file bytes, filename, query, output sheet name, and derived cleaned data. | `datasetCleaning` gate immediately before JSON or multipart transport. Secure-local mode returns a disabled result for both. |
| `core/services/powerbi_detail_analysis_service.dart` and `features/pipelines/widgets/source_router.dart` | `/powerbi/detail-analysis`, `/powerbi/customer-clean`, `/powerbi/product-clean`, `/powerbi/order-clean`, `/powerbi/date-dimension`, `/powerbi/business-analysis`, `/powerbi/dashboard` | Selected Power BI export file bytes/names, schemas, filters, queries, and derived profile/dashboard content. | `powerBiDetailAnalysis` gate after all multipart parts/fields are assembled and before `client.send`. The source router prompts for the exact endpoint and file scope; secure-local mode blocks before request construction. |
| `core/services/file_upload_handler_fixed.dart` | `/upload` | Streamed file bytes, filename, and multipart metadata. | `remoteFileUpload` gate immediately before Dio `post`; secure-local mode returns a blocked result before file upload. |

## Chat, commands, and local enrichment

| Call site | Destination | Data classification | Consent gate and local behavior |
| --- | --- | --- | --- |
| `core/services/chat_reasoning_service.dart` | `/v1/chat/plan` | Query text, abstract file-role labels, capabilities, and previous route context; no file bytes. | Exact `chatPlanning` gate immediately before injected client POST. Secure-local mode returns `null`. |
| `core/services/ai_command_executor.dart` | `/parse_command` | Natural-language command and available column/sheet metadata; metadata-only validation is applied. | Exact `chatPlanning` gate immediately before POST; secure-local mode uses deterministic local command handling. |
| `core/services/ai_command_executor.dart` correction path | `/add_training` | User command, wrong/correct intent, slots, and possibly typed values/schema names. | Separate exact `commandFeedback` gate immediately before POST; secure-local mode returns `false` and does not fall back remotely. |
| `core/services/agentic_command_executor.dart` | `/agentic_command`, `/agentic_filter_plan`, `/agentic_filter_intent`, `/agentic_sheet_name` | Query/schema/operation metadata as described above. | Exact `chatPlanning` gate immediately before each client POST; transport injection tests cover each path. Local deterministic fallbacks remain available. |
| `core/services/agentic_command_executor.dart` categorization path | `/agentic_categorize` | Actual rows and categorization configuration. | Exact `remoteFileUpload` gate immediately before POST. Secure-local branch is local-only. |
| `core/services/local_categorization_service.dart` | `/currency/rates?base=...&target=...` | Currency codes only; no workbook rows, amounts, filenames, or schemas. | Exact `currencyRates` gate immediately before the injected/client GET. Same-currency conversions are local; secure-local cross-currency conversion fails locally rather than fetching a rate. |
| `core/services/conversation_state_service.dart` | `/v1/assistant/meta`, `/v1/conversation/suggestions`, `/v1/conversation/summary/{id}`, `/v1/conversation/state/{id}`, `/v1/conversation/state/update`, `/v1/conversation/session`, `/v1/conversation/session/{id}`, `/v1/conversation/session/{id}/events` | Bounded conversation/report context: queries, selected entities, filters, schemas, history, and derived report metadata; no raw workbook upload. | Exact `conversationState` gate before every non-loopback request. In secure-local mode public/remote origins are blocked; an explicitly configured loopback origin is a local-process exception. |

## Managed dataset and authorization surfaces

`features/auth/managed_dataset_access_workspace.dart` and
`features/auth/authorization_management_screen.dart` also contain many
authenticated control-plane calls. The dataset-bearing operations are gated as
follows:

- managed dataset proposal/create or replacement multipart upload: exact
  `remoteFileUpload` consent after the multipart body is assembled and before
  `request.send`;
- duplicate-check preflight: exact `remoteFileUpload` consent for the
  destination and dataset scope before the authenticated JSON request; the
  body is limited to the file hash/size/name and conflict metadata, but is
  still treated as dataset upload authorization;
- streamed managed-dataset upload: exact `remoteFileUpload` consent after the
  actual stream/file parts are configured and immediately before the stream is
  handed to `uploadClient.send`;
- authorization-management file upload: exact scoped `remoteFileUpload`
  consent immediately before the multipart `send`.

Other calls in these screens (`/v1/authz/*`, catalog/proposals/grants,
managed-dataset listing/version/row/download/working-copy endpoints, and
organization/role management) are authenticated authorization/control-plane
operations. They were audited but are not workbook-processing consent gates:
they carry identity, authorization, dataset IDs, hashes, bounded metadata, or
explicitly requested downloads, not an unconsented workbook upload. The
existing authenticated transport and auth headers were intentionally left
unchanged per the workstream boundary.

## Diagnostics and other non-dataset network traffic

- `core/services/diagnostic_telemetry_service.dart` uses three exact
  destinations: `/v1/diagnostics/sessions`, `/v1/diagnostics/sessions/claim`,
  and `/v1/diagnostics/events`. The payload is limited to allowlisted labels,
  status codes, correlation IDs, and scalar metadata. Workbook values,
  filenames, schemas, request/response bodies, tokens, cookies, and stack
  traces are excluded. Each endpoint has a separate telemetry consent key;
  queueing and every flush re-check consent. Default state is no consent, so
  no telemetry request is sent until an explicit telemetry grant exists.
- `core/services/local_llm_service.dart` can send values to a local LLM only
  when the parsed URI host is `localhost`, `127.0.0.1`, or `::1`. Non-loopback
  hosts are rejected even when supplied through configuration. This is a
  local-process exception, not remote authorization.
- `core/services/backend_heartbeat.dart` sends only a `/ping` request with no
  user, workbook, auth, or dataset content. It is best-effort availability
  traffic and is intentionally independent of consent/auth state.
- `core/services/system_diagnostics_service.dart` sends the served build ID
  as a query parameter to `/v1/system/diagnostics` and receives deployment
  health metadata. It does not send workbook content; this is a build-health
  exception, not a dataset-processing authorization.
- No maintained Flutter `WebSocket` transport was found in the audit. No
  request uses a raw Render origin; public API origins are composed from the
  shared backend-origin configuration.

## Review checklist and residual risks

- Direct multipart and non-multipart transports are covered by
  `test/outbound_transport_prevention_test.dart`, run with both the default
  secure-local flag and `INSIGHTFLOW_SECURE_LOCAL_ONLY=false`. The recording
  clients assert zero transport hand-offs when consent is absent.
- Consent is process-local and revocable; a granted request does not authorize
  another dataset revision, operation, or destination. UI denial returns before
  the service call, and service-level guards remain as a defense in depth.
- Authenticated control-plane exceptions intentionally remain under the
  existing auth implementation. A future change that includes workbook rows,
  file bytes, or derived dataset content in those requests must move that call
  into the scoped consent inventory rather than relying on authentication.
- The heartbeat and build-diagnostics exceptions should remain payload-minimal;
  adding user content to either endpoint would be a security regression and
  requires a new consent category.
