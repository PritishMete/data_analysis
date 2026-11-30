# Managed resource metadata handoff (v10)

Every successful authorized managed-dataset response is the server-owned
transport contract. It contains exactly one canonical `dataset_id`, the
authenticated `workspace_id` and `owner_principal_id`, the published
`revision`/`current_version`, `content_sha256`, `schema_sha256`, and lifecycle
`status`, plus the existing storage/version metadata.

The server derives these fields from the authorized dataset and its current
ready version. The client may display or cache them, but may not supply,
replace, or use local upload state as authority for them. Detail, profile,
privileged catalogue, and copy-only catalogue responses all use this same
summary; copy-only responses additionally carry `access_mode: "copy_only"`.

Only an authorized active workspace/principal may receive the summary. Deleted,
deleting, inactive, failed, processing, or stale revisions are not eligible
for content transport or consent. Storage and consent handoff must re-check
the server resource, workspace, principal, revision, content hash, and status;
missing or mismatched metadata fails closed. No schema, configuration, origin,
production, or remote database changes are part of this contract.
