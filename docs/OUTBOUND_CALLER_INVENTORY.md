# Outbound caller inventory (Agent G)

Start SHA: `62641340598bca75de90e254c0cac2f2a2abde7c`

This inventory covers maintained Flutter and Excel callers. Agent F's documented
`AuthenticatedHttpTransport` contract exists only on historical transport
branches; it is not present at the integration SHA. The caller migration is
therefore limited to APIs present at this SHA. No second transport was added.

## Inventory

| Caller group | File and function(s) | Current path | Status / coverage |
|---|---|---|---|
| Heartbeat / health | `lib/core/services/backend_heartbeat.dart`: `checkBackendHealth` | `package:http` GET, no auth or payload | **Justified public exception**; covered by `backend_heartbeat_test.dart`. |
| Diagnostics | `lib/core/services/system_diagnostics_service.dart`: `SystemDiagnosticsService` | injected `http.Client`, JSON GET/POST | Protected diagnostic path remains direct; no Agent F boundary API at this SHA. Covered by `system_diagnostics_service_test.dart`. |
| Conversation/chat | `lib/core/services/conversation_state_service.dart`: `ConversationStateService`; `lib/core/services/chat_reasoning_service.dart`: request methods | injected client / JSON requests | Protected callers remain direct; endpoint/origin migration from SHA 626 is retained. Covered by `conversation_state_service_test.dart` and source audit. |
| AI command / telemetry | `lib/core/services/ai_command_executor.dart`: command and telemetry posts; `lib/core/services/diagnostic_telemetry_service.dart`: telemetry sender; `lib/core/services/agentic_command_executor.dart`: command posts | JSON POST, injected/static client | Must not send workbook values without privacy validation. Existing redaction tests cover command payloads; transport migration is blocked by the absent shared API. |
| Cleaning | `lib/core/services/data_cleaning_service.dart`: multipart cleaning; `lib/core/services/agentic_cleaning_service.dart`: multipart agentic cleaning; `lib/features/data_cleaning/cleaning_screen.dart` callers | multipart upload | Protected payload callers remain direct; no supported boundary method for multipart at integration SHA. |
| Managed datasets | `lib/features/auth/managed_dataset_access_workspace.dart`: proposal/download/upload helpers | JSON GET/POST, multipart and `StreamedRequest` upload, injected upload client | Highest-risk direct paths. Must preserve consent and canonical dataset context; migration blocked pending Agent F multipart/stream API. |
| Power BI | `lib/core/services/powerbi_detail_analysis_service.dart`: detail-analysis and cleaning methods | multipart POST to `/powerbi/*` | Protected direct paths remain; endpoint paths and formats are preserved. Covered by `backend_source_audit_test.dart`. |
| Excel web interop | `lib/core/interop/excel_interop_web.dart`: analysis request; `lib/features/dashboard/data_screen.dart`: upload/cleaning/analysis multipart callers | JSON POST and multipart POST | Direct calls exist; some attach Supabase headers. Caller-derived sheet names must not become authorization evidence. Covered by Excel source tests and privacy guard tests. |
| Excel authorization helpers | `lib/core/auth/authenticated_http.dart`: `authorizeExcelOperation`, `authorizeWorkingCopyExcelMutation`, `requestWorkingCopy` | authz JSON POSTs and JS bridge handoff | Boundary-owned file intentionally unchanged. Callers must supply canonical workspace/resource context; fail-closed behavior is covered by existing authz contract tests. |
| Auth / registration | `lib/features/auth/company_registration_screen.dart`, `employee_profile_onboarding_screen.dart`, `employee_invitation_password_setup_screen.dart`, `authorization_management_screen.dart`, `account_management_screen.dart`, `management_shell.dart` | JSON GET/POST and multipart | Registration and auth errors remain observable; no error suppression added. Existing organization diagnostic and management contract tests cover these paths. |
| Local-only services | `local_llm_service.dart`, `local_categorization_service.dart`, `local_pipeline_service.dart`, `location_detection_service.dart` | local computation or public metadata lookup | No protected outbound data hand-off, or separately audited metadata path. No migration required. |
| Dio upload helper | `lib/core/services/file_upload_handler_fixed.dart`: `FileUploadHandlerFixed.upload` | Dio POST | Legacy/alternate upload path; remains direct and is explicitly tracked until boundary supports Dio or is removed. |

## Direct-path count at this SHA

The source scan found 23 maintained Dart files importing `package:http` and 40
direct request-construction matches (`http.get`, `http.post`, multipart, or
streamed requests), plus one Dio upload helper. The count intentionally excludes
tests and the boundary implementation; it includes local-only files that import
HTTP for their separately-audited metadata paths. There are 5 public or
non-sensitive exceptions: heartbeat, local categorization metadata, and local
processing helpers (the latter do not perform network I/O).

## Migration decision

No protected caller was changed to a guessed API. Agent F's historical contract
requires canonical workspace/resource context, restored Supabase auth, and
pre-network failure on missing context, with JSON and multipart methods. Those
methods are absent from the integration SHA. Migrating callers now would either
invent a second transport or edit `authenticated_http.dart`, both prohibited by
the task. The remaining direct paths are therefore explicit follow-up items,
not silently accepted bypasses.

Files intentionally not edited: `lib/core/auth/authenticated_http.dart`,
`lib/core/security/outbound_privacy_guard.dart`, backend routes/origins,
deployment, schemas, secrets, and PR branches.
