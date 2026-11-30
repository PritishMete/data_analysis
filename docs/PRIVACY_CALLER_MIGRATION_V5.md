# Privacy caller migration v5

Starting SHA: `029d570a2db7357485601776f1d1e077c15b1a17`

## Migrated

`apps/flutter_app/lib/features/auth/authorization_management_screen.dart`
now uses the documented final transport for its authenticated control-plane
GET and POST requests:

- `getControlPlane` for `/v1/authz/management`
- `sendControlPlane` for `/v1/authz/*` POST operations

The caller preserves response decoding, status handling, request paths, and
JSON bodies. No protected-header accessor or F-owned file was changed.

## Remaining blockers and exceptions

- Protected JSON callers remain blocked until each operation obtains a
  `CanonicalResource` from a successful server response and creates matching
  exact consent. Caller-supplied IDs are not authorization context.
- Multipart and streamed callers remain blocked on the same server-derived
  resource/consent prerequisite; `sendProtected` supports the mechanics once
  those values exist.
- Local-only, public health, metadata, and privacy-filtered telemetry paths are
  documented exceptions and were not rerouted.
- The Dio upload helper remains unmigrated because no authorized server-derived
  resource/consent hand-off exists for it.
