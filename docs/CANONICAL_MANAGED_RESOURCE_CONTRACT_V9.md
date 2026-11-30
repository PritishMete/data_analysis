# Canonical managed resource contract (v9)

This is a server-owned, additive response contract. It requires no schema,
configuration, deployment, or storage-provider change.

## Successful creation/version response

`POST /v1/managed-datasets` and
`POST /v1/managed-datasets/{dataset_id}/versions` return:

```json
{
  "success": true,
  "dataset": {
    "dataset_id": "<server UUID>",
    "workspace_id": "<authorized workspace>",
    "owner_principal_id": "<authenticated principal>",
    "revision": "<server version id>",
    "current_version": "<same revision>",
    "status": "ready",
    "content_sha256": "<server hash>",
    "schema_sha256": "<server hash>"
  }
}
```

`dataset_id`, `revision/current_version`, hashes, status, workspace, and owner
are authoritative server output. Clients do not invent, overwrite, or merge
these fields from local upload state. The same identity and revision must be
passed through storage and consent handoff.

The client transport parser accepts only server-derived `ready`, `active`, or
`published` resources with a canonical identity, revision, and content hash.
`processing`, `failed`, `deleted`, inactive, malformed, cross-workspace, or
stale resources are not eligible for content transport or consent handoff.
The server remains authoritative and must re-check authorization and revision
at each storage operation; client metadata is not a security boundary.
