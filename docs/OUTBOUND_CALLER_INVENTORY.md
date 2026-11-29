# Outbound caller inventory (Agent G)

Starting integration SHA: `ff720df28d6f617003457fab2ecd6e1c9c240d6b`
Resolved local v4 SHA: `d941dfc3a4bc70e1d62065a7d17f192725e21839`
Fallback/base SHA: `62641340598bca75de90e254c0cac2f2a2abde7c`

This inventory covers maintained Flutter and Excel callers. Agent F's
`AuthenticatedHttpTransport` is present at the starting integration SHA. Its
content API requires a server-derived resource and exact consent; its control
plane API currently exposes GET only. No second transport is added here.

## Exact maintained caller paths (23)

The count excludes `lib/core/auth/authenticated_http.dart` (the boundary),
tests, generated files, and local-only files without protected hand-offs:

1. `lib/core/interop/excel_interop_web.dart` — Excel-local / auth helper
2. `lib/core/services/agentic_cleaning_service.dart` — protected multipart; blocked
3. `lib/core/services/agentic_command_executor.dart` — mixed local/protected; blocked
4. `lib/core/services/ai_command_executor.dart` — privacy-filtered JSON; exception
5. `lib/core/services/backend_heartbeat.dart` — public health; exception
6. `lib/core/services/chat_reasoning_service.dart` — privacy-safe JSON; exception
7. `lib/core/services/conversation_state_service.dart` — protected JSON; blocked
8. `lib/core/services/data_cleaning_service.dart` — protected multipart; blocked
9. `lib/core/services/diagnostic_telemetry_service.dart` — filtered telemetry; exception
10. `lib/core/services/local_categorization_service.dart` — local-only; exception
11. `lib/core/services/local_llm_service.dart` — local-only; exception
12. `lib/core/services/location_detection_service.dart` — metadata; exception
13. `lib/core/services/powerbi_detail_analysis_service.dart` — protected multipart; blocked
14. `lib/core/services/system_diagnostics_service.dart` — injected diagnostics; exception
15. `lib/features/auth/account_management_screen.dart` — control plane; blocked
16. `lib/features/auth/authorization_management_screen.dart` — authz/control plane; GET migrated, mutations blocked
17. `lib/features/auth/company_registration_screen.dart` — control plane; blocked
18. `lib/features/auth/employee_invitation_password_setup_screen.dart` — control plane; blocked
19. `lib/features/auth/employee_profile_onboarding_screen.dart` — control plane; blocked
20. `lib/features/auth/managed_dataset_access_workspace.dart` — protected JSON/multipart/stream; blocked
21. `lib/features/auth/management_shell.dart` — control plane; mixed GET/POST, blocked
22. `lib/features/auth/organization_onboarding_screen.dart` — control plane; blocked
23. `lib/features/dashboard/data_screen.dart` — protected orchestration; blocked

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
| Auth / registration | registration, onboarding, invitation, authorization, account, and management screens | Authorization management GET migrated to `getControlPlane`; POST/PUT/DELETE/multipart auth actions remain direct because the documented transport has no corresponding operation. No error suppression added. |
| Local-only services | local LLM, categorization, pipeline, and metadata lookup helpers | No protected workbook hand-off; no migration required. |
| Dio upload helper | `file_upload_handler_fixed.dart` | One legacy Dio helper remains explicitly tracked. |

## Direct-path count at this SHA

The reconciled baseline contains 23 maintained caller files, 40 direct
`package:http` request matches, and one Dio helper (`file_upload_handler_fixed.dart`).
The 40 count is the audit baseline, not a claim that every direct call is
protected: public health, local-only, filtered telemetry, auth/control-plane,
and protected content calls are classified separately above.

## Migration decision

Agent F's focused privacy-boundary test passes 3/3 on
`ff720df28d6f617003457fab2ecd6e1c9c240d6b`. No caller was migrated through a
guessed API: protected content callers need a server-derived resource plus
consent, while the present boundary has no multipart/streaming method and no
POST control-plane method. Caller-derived IDs remain explicitly rejected by
the zero-handoff test.

## v5 result

- Migrated: 1 protected control-plane caller (authorization management GET).
- Remaining: 22 maintained caller files; 39 of the historical 40 direct
  `package:http` matches remain outside the transport boundary, plus the one
  tracked Dio helper. These are content calls, unsupported verbs/multipart
  uploads, local/public exceptions, or boundary-owned helpers.
- Exceptions: heartbeat/public health, local categorization/location/metadata,
  and Excel-local interop paths remain outside the protected content boundary.
- Bypasses: 0 new bypasses. Existing direct protected calls are explicitly
  documented exceptions pending a multipart/PUT/DELETE/control-plane API;
  caller-derived workspace/resource values were not promoted to transport
  authority.

Focused verification: `flutter test test/privacy_caller_migration_test.dart
test/authenticated_transport_privacy_boundary_test.dart` — 5/5 passed.

Files intentionally not edited: `lib/core/auth/authenticated_http.dart`,
`lib/core/security/outbound_privacy_guard.dart`, backend routes/origins,
deployment, schemas, secrets, and databases.
