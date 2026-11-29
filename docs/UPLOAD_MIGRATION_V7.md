# Protected upload/download migration v7

The v7 transport owns streamed request hand-off through
`AuthenticatedHttpTransport.sendProtectedStream`. It validates the current
session, authoritative workspace, server-derived canonical resource, exact
destination/method, and the principal/workspace/revision/content/expiry-bound
consent before opening the body stream. Multipart framing, progress, timeout,
and sink cleanup remain in the transport/helper boundary; callers do not add
authorization headers or use Dio/direct clients.

`FileUploadHandler.uploadLargeFile` now uses this API for its streamed
multipart upload. The managed-dataset UI upload and download callers are
intentionally fail-closed: their current duplicate-check/catalog responses do
not provide a canonical resource revision/content descriptor and exact
consent hand-off before bytes are sent. They must remain blocked until the
server lifecycle endpoint returns that contract. Caller dataset IDs and local
version hints are not acceptable substitutes.
