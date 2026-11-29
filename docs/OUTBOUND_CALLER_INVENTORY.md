# Outbound caller inventory (Agent B v6)

Starting SHA: `5d4c3236fa929aba7702bf42b27af53ee8d5fcc5`
Branch: `codex/oracle-json-caller-migration-v6`

Migrated ordinary protected JSON control-plane callers:

- `apps/flutter_app/lib/features/auth/account_management_screen.dart` — account cleanup POST via `sendControlPlane`.
- `apps/flutter_app/lib/features/auth/company_registration_screen.dart` — organization registration POST via `sendControlPlane`.

Excluded by ownership and contract:

- `authorization_management_screen.dart` — authz-management caller already migrated in v5.
- `managed_dataset_access_workspace.dart` — protected content JSON requires a server-derived resource and exact consent; multipart/stream paths are assigned elsewhere.
- `authenticated_http.dart` and `outbound_privacy_guard.dart` — Agent D transport/consent boundary files.
- Dio, multipart, streamed, deployment, workflow, database, config, and secret paths — out of scope.
