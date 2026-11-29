# Outbound transport inventory

This inventory is the v8 Agent D boundary audit. It records whether an
outbound path is covered by `AuthenticatedHttpTransport`; it does not migrate
callers. Dataset-derived content must remain blocked until its caller supplies
the server-derived `CanonicalResource` and one matching `PrivacyConsentRequest`.

| Area | Source paths | Status | Boundary decision |
| --- | --- | --- | --- |
| Unified protected transport | `apps/flutter_app/lib/core/auth/authenticated_http.dart` | Migrated | `getJson`, `postJson`, `requestJson`, and `sendProtected` perform the final session, workspace, canonical-resource, consent, expiry, and local-only checks before handing a request to `http.Client`. |
| Consent and payload guard | `apps/flutter_app/lib/core/security/outbound_privacy_guard.dart` | Migrated | One revocable model binds principal, workspace, canonical resource, dataset, operation, destination, revision, content description, and expiry. Metadata payload checks remain separate. |
| Dashboard uploads/cleaning | `features/dashboard/data_screen.dart`, `core/services/data_cleaning_service.dart`, `core/services/agentic_cleaning_service.dart`, `core/services/powerbi_detail_analysis_service.dart` | Blocked | Direct multipart/raw requests still need caller migration; no protected-header or dataset-content bypass is authorized by this branch. |
| Managed dataset and authorization UI | `features/auth/managed_dataset_access_workspace.dart`, `features/auth/authorization_management_screen.dart` | Blocked | These callers use direct clients or legacy header helpers and are intentionally untouched. |
| Auth/profile/organization management | `features/auth/*.dart` (management, onboarding, invitation, profile) | Exempt from content consent; review pending | Control-plane requests may use the control-plane transport boundary, but this branch does not migrate callers. They must not carry dataset-derived bodies. |
| Excel bridge and legacy auth helpers | `core/interop/excel_interop_web.dart`, `authHeaders`, `supabaseAuthHeaders`, `attachSupabaseAuth` | Blocked | Existing callers depend on legacy helpers; caller migration is explicitly out of scope. The helpers are not authorization and must not be treated as consent. |
| Anonymous/local services | `backend_heartbeat.dart`, `local_categorization_service.dart`, local-only service paths | Exempt | No authenticated protected header or dataset-derived outbound body is used by the audited path. |
| Diagnostics/telemetry | `diagnostic_telemetry_service.dart`, `system_diagnostics_service.dart` | Exempt only for metadata | Must remain metadata-only and sanitized; no workbook values, response bodies, tokens, or raw paths. |

## Required handoff contract

Before a protected request receives a body or stream, the transport must have
one current Bearer session, one authoritative active workspace, a canonical
resource parsed from a successful server response, and a matching unexpired
grant. Any refresh failure, expiry, revocation, principal/workspace/resource/
revision/destination mismatch, malformed resource, or local-only mode fails
closed before `http.Client.send`/body handoff.

The transport owns protected headers. Callers receive an immutable header view
only while constructing a request through `sendProtected`; raw protected-header
accessors and direct bypasses are not part of the v8 contract.
