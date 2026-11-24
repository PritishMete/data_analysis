# InsightFlow — Working Memory

> Update this file after meaningful implementation, deployment, or architectural decisions. Keep entries factual and short.

## Current state

- Repository: `PritishMete/data_analysis`.
- Main has been rolled back to the Excel sign-in UI follow-up line and later received a test-isolation fix.
- Latest known committed change: PostgreSQL integration fixture isolation and optional Excel handoff test skipping when no test database URL is supplied.
- Backend is deployed on Render from `main` in the `data-analyzer-backend` workspace.
- Flutter Web is built and published through GitHub Actions/GitHub Pages; a Render static-site service also exists for the prebuilt web output.

## Stable decisions

- Workbook values remain local by default.
- Query execution is constrained and validated; arbitrary AI-generated code is not an execution path.
- Authentication and authorization are separate boundaries.
- Production migrations are versioned and run through the migration runner.
- CI must be green before a Render deployment.

## Known caveats

- Some integration tests require an explicitly configured disposable PostgreSQL URL.
- Render deployment configuration has manual deployment enabled for the backend.
- Inferred schema relationships require business validation.

## Update protocol

When changing the system, record:

1. Date and commit.
2. What changed and why.
3. Tests and deployment result.
4. New risks, follow-ups, or decisions.
