# InsightFlow — Engineering Rules

## Must do

- Preserve privacy-first behavior: raw workbook values, identifiers, filenames, and sheet names stay local by default.
- Convert natural-language requests into validated structured plans.
- Validate operation, columns, types, limits, permissions, and resource scope before execution.
- Fail closed when identity, authorization, configuration, or validation is missing.
- Keep migrations versioned and safe to run through the migration runner.
- Add focused tests for new behavior and run the relevant CI checks before deployment.
- Keep frontend and backend contracts explicit and backward-compatible where possible.

## Must avoid

- Never execute arbitrary model-generated Python or shell commands against user data.
- Never log tokens, OAuth codes, cookies, passwords, credentials, authorization headers, or raw workbook values.
- Never infer a role, permission, organization, or dataset scope from an unverified client claim.
- Never silently broaden access to make a test or request pass.
- Never modify production data or migrations manually as a deployment shortcut.
- Never commit secrets, local virtual environments, build output, or personal configuration.

## Error handling

- Return safe, actionable errors without leaking sensitive data.
- Distinguish authentication, authorization, validation, dependency, and execution failures.
- Preserve correlation IDs in diagnostics, but keep diagnostics privacy-safe.
- Optional UI panels may fail independently; mandatory identity and policy checks may not.

## AI boundaries

- AI may help interpret intent and suggest operations.
- AI output is untrusted input and must pass schema and policy validation.
- AI must not decide authorization, invent facts, or directly mutate protected data.
- When confidence or required context is insufficient, ask for clarification or return a safe limitation.
