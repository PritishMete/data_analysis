# query_history/routes.py
from fastapi import APIRouter, Depends, HTTPException, Request
from sqlalchemy.orm import Session

from core.db import get_db
from datasets.repository import DatasetRepository
from datasets.routes import get_dataset_repository

from .repository import QueryHistoryRepository
from .schemas import FeedbackUpdate, QueryHistoryCreate, QueryHistoryOut
from .service import QueryHistoryService

query_history_router = APIRouter(prefix="/v2/query-history", tags=["query-history"])


def _verified_scope(request: Request) -> tuple[str, str]:
    """Return the authenticated principal and workspace from middleware state.

    Identity and workspace are deliberately not accepted from query strings or
    request bodies. The auth middleware must verify the bearer token and set
    these values before a memory request can reach this router.
    """
    claims = getattr(request.state, "verified_claims", None)
    requested_workspace = str(getattr(request.state, "workspace_id", "") or "").strip()
    if not isinstance(claims, dict) or not requested_workspace:
        raise HTTPException(status_code=401, detail="Authenticated workspace context is required.")
    from firebase_authz.supabase_provider import authorization_context

    context = authorization_context(claims, requested_workspace)
    if not context.get("workspace_authorized"):
        raise HTTPException(status_code=403, detail="Authenticated workspace access is required.")
    principal_id = str(context.get("principal_id") or "").strip()
    workspace_id = str(context.get("workspace_id") or "").strip()
    if not principal_id or not workspace_id or workspace_id != requested_workspace:
        raise HTTPException(status_code=403, detail="Authenticated workspace access is required.")
    request.state.user_id = principal_id
    request.state.verified_workspace_id = workspace_id
    return principal_id, workspace_id


def get_query_history_repository(db: Session = Depends(get_db)) -> QueryHistoryRepository:
    return QueryHistoryRepository(db)


def get_query_history_service(
    repo: QueryHistoryRepository = Depends(get_query_history_repository),
    dataset_repo: DatasetRepository = Depends(get_dataset_repository),
) -> QueryHistoryService:
    # dataset_repo is used ONLY to auto-resolve schema_hash from dataset_id
    # (see QueryHistoryService._resolve_schema_hash) — a read-only reuse of
    # the Dataset Registry's existing repository, nothing about it modified.
    return QueryHistoryService(repo, dataset_repo)


@query_history_router.post("", response_model=QueryHistoryOut)
async def log_query(
    payload: QueryHistoryCreate,
    request: Request,
    service: QueryHistoryService = Depends(get_query_history_service),
):
    """Manual/explicit logging endpoint. For AUTOMATIC logging wrapped around
    an actual execution (with timing + exception-safe success detection
    built in), use QueryHistoryService.track(...) in-process instead — see
    the class docstring on QueryExecutionTracker in service.py, and
    INTEGRATION.md for where to drop it into query_router.py/command_agent.py.
    """
    principal_id, workspace_id = _verified_scope(request)
    return service.log_execution(
        user_query=payload.user_query,
        intent=payload.intent,
        generated_sql=payload.generated_sql,
        python_pipeline=payload.python_pipeline,
        visualization=payload.visualization,
        execution_time_ms=payload.execution_time_ms,
        rows_returned=payload.rows_returned,
        dataset_id=payload.dataset_id,
        organization_id=workspace_id,
        principal_id=principal_id,
        success=payload.success,
        error_message=payload.error_message,
        planner_version=payload.planner_version,
    )


@query_history_router.get("", response_model=list[QueryHistoryOut])
async def list_query_history(
    dataset_id: str | None = None,
    success: bool | None = None,
    planner_version: str | None = None,
    limit: int = 50,
    request: Request = None,
    service: QueryHistoryService = Depends(get_query_history_service),
):
    _principal_id, workspace_id = _verified_scope(request)
    return service.get_history(
        organization_id=workspace_id,
        dataset_id=dataset_id,
        success=success,
        planner_version=planner_version,
        limit=limit,
    )


@query_history_router.get("/training-export", response_model=list[QueryHistoryOut])
async def export_training_examples(
    schema_hash: str | None = None,
    only_successful: bool = True,
    limit: int = 5000,
    request: Request = None,
    service: QueryHistoryService = Depends(get_query_history_service),
):
    """Bulk export shaped for a future ML training job — see
    QueryHistoryRepository.list_for_training. Optionally scoped to one
    schema_hash (i.e. "give me every example seen against datasets shaped
    like this one"), which is exactly the grouping key a model generalizing
    across datasets would want to train on.
    """
    _principal_id, workspace_id = _verified_scope(request)
    return service.get_training_examples(schema_hash=schema_hash, organization_id=workspace_id, only_successful=only_successful, limit=limit)


@query_history_router.patch("/{entry_id}/feedback", response_model=QueryHistoryOut)
async def submit_feedback(
    entry_id: int,
    payload: FeedbackUpdate,
    request: Request,
    service: QueryHistoryService = Depends(get_query_history_service),
):
    _principal_id, workspace_id = _verified_scope(request)
    entry = service.record_feedback(entry_id, payload.feedback_score, organization_id=workspace_id)
    if entry is None:
        raise HTTPException(status_code=404, detail=f"Query history entry #{entry_id} not found.")
    return entry
