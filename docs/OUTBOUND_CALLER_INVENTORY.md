# Outbound caller inventory (Agent G)

Start SHA: `62641340598bca75de90e254c0cac2f2a2abde7c`

This inventory covers maintained Flutter and Excel callers. Agent F's
`AuthenticatedHttpTransport` contract is validated on its focused branch but is
not present at this integration SHA. No second transport is added here.

| Caller group | Files / paths | Status |
|---|---|---|
| Heartbeat / health | `lib/core/services/backend_heartbeat.dart` | Justified public exception; focused heartbeat coverage exists. |
| Diagnostics | `system_diagnostics_service.dart` | Direct injected HTTP; retain until boundary API is integrated. |
| Conversation / chat | `conversation_state_service.dart`, `chat_reasoning_service.dart` | Direct JSON callers retained; endpoint formats preserved. |
| AI command / telemetry | `ai_command_executor.dart`, `agentic_command_executor.dart`, `diagnostic_telemetry_service.dart` | Direct JSON callers retained; privacy/redaction tests remain authoritative. |
| Cleaning | `data_cleaning_service.dart`, `agentic_cleaning_service.dart`, cleaning UI callers | Multipart callers retained; no multipart boundary API at base. |
| Managed datasets | `managed_dataset_access_workspace.dart` | Highest-risk JSON, multipart, and streamed upload paths; migration blocked pending exact boundary API. |
| Power BI | `powerbi_detail_analysis_service.dart` | Multipart callers retained; formats and endpoints preserved. |
| Excel interop/auth | `excel_interop_web.dart`, `data_screen.dart`, `authenticated_http.dart` authz helpers | Excel-local operations stay local; boundary-owned auth helpers unchanged. |
| Auth / registration | registration, onboarding, invitation, authorization, account, and management screens | Direct auth/control-plane paths retained; no error suppression added. |
| Local-only services | local LLM, categorization, pipeline, and metadata lookup helpers | No protected workbook hand-off; no migration required. |
| Dio upload helper | `file_upload_handler_fixed.dart` | One legacy Dio helper remains explicitly tracked. |

## Direct-path count at this SHA

Prior source reconciliation found 23 maintained Dart caller files, 40 direct
`package:http` request matches, and one Dio helper. This includes separately
audited public/local metadata paths and excludes tests and boundary code.

## Migration decision

Agent F's focused privacy-boundary test passes 3/3 on
`ff720df28d6f617003457fab2ecd6e1c9c240d6b`. The exact API is not in this
integration SHA, so protected callers are not migrated against a guessed
signature. Migrating them requires integrating that exact API first; doing so
here would either duplicate the transport or edit boundary-owned files.

Files intentionally not edited: `lib/core/auth/authenticated_http.dart`,
`lib/core/security/outbound_privacy_guard.dart`, backend routes/origins,
deployment, schemas, secrets, and databases.
