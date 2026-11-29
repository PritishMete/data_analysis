# Authenticated transport contract

`AuthenticatedHttpTransport` is the opt-in final boundary for protected Flutter requests. It obtains a restored/refreshed Supabase `Session`, rejects missing, malformed, stale, or non-Bearer sessions, and resolves exactly one active workspace from authenticated `/v1/authz/me` data. Cached workspace values are hints only; the response is authoritative.

Dataset-derived or user-content requests use `getJson` or `postJson` with a `CanonicalResource` created only by `CanonicalResource.fromServerResponse` and an exact `PrivacyConsentRequest`. The consent operation, destination, scope, and descriptive fields must match and remain granted at the final hand-off. Revocation, scope mismatch, malformed/cross-workspace resources, missing context, failed authorization, and local-only mode fail before the client receives a body or stream. `fromServerJson` is shape parsing only and is never transport-authorized.

Use `getControlPlane` for legitimate authenticated control-plane calls that do not carry dataset-derived content. The backend remains authoritative for bearer validity, membership, ownership, grants, and revocation; client headers are hints, never authorization. `attachSupabaseAuth` and `supabaseAuthHeaders` apply the same current-session and expiry checks, so stale in-memory tokens cannot be attached.

Agent G must not migrate callers in this change. For a content request, first obtain the resource from a successful authenticated server response, construct consent for that exact destination and resource scope, and pass both to the transport. Never pass caller-supplied IDs as proof of authorization.
