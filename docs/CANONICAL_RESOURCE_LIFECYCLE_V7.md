# Canonical managed-dataset resource contract

This contract is local to the managed-dataset API and requires no schema or
deployment change.

- `POST /v1/managed-datasets` creates the dataset. The server generates the
  UUID and returns it as `dataset.dataset_id`; clients must not invent or send
  a creation ID.
- `POST /v1/managed-datasets/{dataset_id}/versions` uploads a new version;
  `GET` profile/rows/download and `DELETE` use that same server-issued ID.
- `replace_dataset_id` and optional duplicate-check `dataset_id` are accepted
  only as references to an existing canonical UUID. They are normalized and
  then re-resolved against the authenticated workspace and resource ACL.
- Every request resolves the bearer principal and selected workspace from the
  authoritative authorization context. A workspace header is only a selector;
  it cannot transfer ownership or access.
- Registration is one-time and binds the persisted processing dataset to the
  authenticated uploader/principal and workspace. Existing authorization rows,
  cross-workspace datasets, invalid IDs, and unauthorized principals fail
  closed.
- Duplicate content is idempotent within an organization; it never creates a
  second canonical resource. Delete is authorized against the resource and
  branch scope, tombstones the dataset, revokes related working-copy access,
  and removes analytical rows.

## v8 lifecycle response contract

Successful create, replacement, and version responses are server-derived:

- `dataset_id` is a canonical UUID; `status` is `processing`, `ready`,
  `failed`, or `deleted`.
- `revision` and `current_version` are the server-published version ID.
- `version` is the monotonically increasing server version number.
- `content_sha256` and `schema_sha256` are computed from the uploaded content
  and inferred schema. Client-supplied hashes are never persisted or echoed as
  authoritative metadata.
- `workspace_id` and `owner_principal_id` identify the authenticated,
  authorized context used for the operation.

For a version/replacement upload, `expected_version_id` is an optional
compare-and-swap assertion. A mismatch returns `409` with conflict code
`stale_revision`; it never overwrites a newer server revision. Invalid UUIDs
return `400`, cross-workspace or unauthorized access returns `401`/`403`,
missing or deleted resources return `404`, and duplicate content returns `409`.
Deletion sets the dataset and all versions to `deleted`, clears the current
revision and analytical rows, and revokes resource authorization; the UUID
remains a tombstone and cannot be reused.
