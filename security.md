# InsightFlow Security

## Threat model

Protect workbook values, business identifiers, credentials, sessions, organization boundaries, dataset authorization, and production database integrity from malicious users, compromised clients, prompt-injected AI output, accidental logging, and misconfigured deployments.

## Authentication

Flutter authentication services and backend provider adapters establish and verify identity. Excel authentication uses the short-lived handoff routes in `excel_auth_handoff/routes.py`. Authentication failure must not fall through to anonymous privileged behavior.

## Authorization and isolation

Authorization is server-side and resource-scoped. Organization, workspace, role, dataset, working-copy, grant, and management operations are implemented under `firebase_authz/` and `dataset_storage/`. Database RLS and migration verification are defense-in-depth controls.

Schema-intelligence reads require workspace analysis access and original-read permission for the dataset named in the route. Linked datasets must also be visible before their relationship or foreign-key evidence can be returned. Migration 0046 removes client roles’ whole-table truncation privilege on the ten audited dataset and identity control tables.

## Privacy

The secure Excel path processes workbook data in the task pane. Local workbook and local file command and filter planning have no remote fallback. Treat a question as private because it can contain a pasted row, a name or a filter value. Do not send questions, headers, sheet names, samples, rows or results to a model, including a loopback model API. A denylist of JSON field names or a sample of cell values cannot enforce this policy.

The local planner uses a bounded set of operations and exact column filters. Unsupported requests may need rephrasing. Categorization and sentiment use in-process rules. Model feedback and training submissions are disabled in secure mode. Any future code or SQL planner must keep literals, column mappings and execution local, validate operations and never execute arbitrary model code. No external schema sharing is enabled.

The Excel writer requests one fresh server decision for each worksheet creation. Flutter prepares credentials and clears them after the operation. Only writers explicitly requesting `worksheet.create` can use that workspace context. A failed check or changed context blocks the write. Filters create a new sheet and never retry a denied request through a different writer.

Sign-in, sanitized diagnostics and worksheet permissions still require network access. Permissions can include a workspace ID, action and opaque resource ID. Dataset IDs require a Web Crypto digest. Cross-currency conversion fetches the same set of public USD quotes from the existing backend and calculates the cross rate locally. Managed datasets, explicit cloud uploads and Office file synchronization have separate data flows. Do not log raw workbook values, identifiers, tokens, cookies, credentials or response bodies.

## Secrets

Use environment variables or the deployment provider’s secret store. Repository configuration may document variable names, never secret values. Relevant names include `DATABASE_URL`, `SUPABASE_SECRET_KEY`, provider keys, and Flutter build defines.

## Validation and AI restrictions

Validate request schemas, identifiers, operators, data types, limits, and authorization before execution. AI output is untrusted: it may propose intent but cannot grant access, choose a user role, or execute arbitrary Python/shell code.

## Database security

Use ordered migrations, transactional application, advisory locking, migration history, RLS, restricted grants, and security integration tests. Do not edit production tables manually.

## Testing and response

Security coverage exists in `tests/`, Firebase emulator workflows, PostgreSQL workflows, `security-scan.yml`, and Flutter privacy/auth tests. For an incident: contain access, preserve relevant non-sensitive evidence, rotate affected secrets, assess scope, restore from a verified deployment, and document follow-up.

## Known risks

- External provider and secret configuration cannot be verified from repository source alone.
- Some route families and legacy paths coexist; every new endpoint needs explicit authz review.
- Advisory AI/schema inference can be misunderstood if UI scope and uncertainty are not shown.
- Dependency warnings and provider deprecations require ongoing maintenance.

## Google sign-in CAPTCHA

The Google redirect starts after server-side verification. For hCaptcha the verifier submits the expected site key with the proof and secret. Browser requests must have one exact HTTPS origin from the configured host list. Origin is a browser policy check and never replaces provider verification. [hCaptcha documents hostname as statistical metadata](https://docs.hcaptcha.com/#verify-the-user-response-server-side). Originless clients retain hostname validation. Turnstile requires both the configured hostname and the Google sign-in action. Verification grants no account, session or role. Server logs include only fixed rejection categories.
