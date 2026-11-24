# InsightFlow — Delivery Phases

## Phase 0 — Foundation

- Establish repository structure, privacy boundaries, CI, deployment configuration, and documentation.
- Keep this phase stable before adding broad feature work.

## Phase 1 — Identity and access

- Sign-in, session handling, onboarding, employee invitation, and authoritative role resolution.
- Enforce fail-closed authorization and workspace scoping.

## Phase 2 — Workbook connection

- Excel bridge, workbook scan, sheet discovery, schema extraction, and local aliases.
- Verify handoff security and cancellation cleanup.

## Phase 3 — Core analysis

- Natural-language intent parsing, constrained query plans, validation, local execution, and result presentation.

## Phase 4 — Data preparation

- Missing values, duplicates, normalization, categorization, outlier workflows, and guarded range binning.

## Phase 5 — Detail Analysis

- Multi-table profiling, key and relationship candidates, fact/dimension suggestions, and star-schema visualization.

## Phase 6 — Management workspace

- Organization, workspace, dataset access, role management, auditability, and responsive management UI.

## Phase 7 — Production hardening

- Security review, migration verification, observability, performance checks, browser validation, CI green, and Render/GitHub Pages deployment.

## Phase discipline

Each phase needs a written acceptance checklist, focused tests, and a rollback path before the next phase is treated as complete.
