# InsightFlow — Product Requirements Document

## Product

InsightFlow is a privacy-first Excel analytics assistant. It lets business users inspect workbook data, ask questions in natural language, validate the requested operation, and receive an understandable result without requiring raw workbook data to leave the local execution path.

## Target users

- Business users who work primarily in Excel.
- Analysts who need faster exploration and repeatable transformations.
- Managers who need trustworthy summaries, charts, and reports.
- Administrators who manage authenticated organizational workspaces.

## Core workflow

1. Open or upload workbook data.
2. Scan sheets and infer schema and semantic roles.
3. Ask a natural-language question.
4. Convert intent into a constrained structured plan.
5. Validate permissions, fields, operators, and data types.
6. Execute approved operations locally.
7. Present a result, explanation, visualization, or workbook output.

## Initial capabilities

- Filtering, sorting, grouping, aggregation, search, and statistics.
- Data cleaning, categorization, normalization, and guarded binning.
- Multi-sheet profiling, relationship discovery, and star-schema candidates.
- Charts, reports, and result writing.
- Excel authentication and controlled workbook handoff.
- Organizational identity, roles, workspaces, and dataset authorization.

## Non-goals

- Arbitrary AI-generated Python execution against user data.
- Treating inferred relationships as authoritative business truth.
- Sending raw workbook values to a remote model by default.

## Success criteria

- Users can get a useful answer without knowing pandas or SQL.
- Every operation is inspectable and validated before execution.
- Sensitive workbook content stays local by default.
- Authorization failures fail closed and do not expose data.
- Backend health, CI, and deployment checks remain green.
