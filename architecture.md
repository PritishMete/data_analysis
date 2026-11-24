# InsightFlow — Architecture

## System shape

```text
Flutter / Flutter Web / Excel task pane
                │
                ▼
     Auth, workspace, and handoff APIs
                │
                ▼
        Python + FastAPI backend
          │                 │
          ▼                 ▼
   Local analysis path   Supabase/PostgreSQL
   schema → plan →       identity, authz,
   validate → execute    migrations, handoff state
```

## Frontend

- `apps/flutter_app/`: Flutter and Dart application.
- `apps/flutter_app/lib/core/`: authentication, interop, shared infrastructure.
- `apps/flutter_app/lib/features/`: analysis, dashboard, management, onboarding, and auth experiences.
- `apps/flutter_app/web/`: browser and Excel-host integration assets.
- Flutter Web is published through the GitHub Pages workflow.

## Backend

- `main.py` and `app.py`: application entry points and API wiring.
- `query_routes/`, `ai_routes.py`, and agent modules: controlled analysis workflows.
- `dataset_storage/`, `data_workspace/`, and `core/`: data lifecycle and execution services.
- `firebase_authz/` and `excel_auth_handoff/`: identity, authorization, and Excel handoff boundaries.
- `migrations/`: versioned PostgreSQL migrations.

## Data flow rules

Raw workbook values remain in the local execution path by default. Natural-language intent becomes a constrained plan; validation happens before execution; execution uses predefined operations rather than arbitrary generated code.

## Deployment

- Render web service: Python/FastAPI backend from `main`, health check `/health`.
- GitHub Pages: Flutter Web static output.
- Supabase/PostgreSQL: production identity, authorization, and persistence dependencies.

## Boundary rule

Authentication proves identity. Authorization decides access. Analysis execution must not bypass either boundary.
