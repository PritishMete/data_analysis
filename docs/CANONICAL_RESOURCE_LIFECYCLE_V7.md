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
