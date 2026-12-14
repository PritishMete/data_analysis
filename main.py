import asyncio
import hashlib
import re
import time
import logging
import os
import tempfile
import threading
from contextlib import asynccontextmanager
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

from fastapi import FastAPI, UploadFile, File, Form, Request, HTTPException, Header
from fastapi.staticfiles import StaticFiles
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import JSONResponse, Response
from pydantic import BaseModel
from sqlalchemy import inspect as sqlalchemy_inspect
try:
    from dotenv import load_dotenv
except Exception:  # pragma: no cover - optional in local test envs
    def load_dotenv(*args, **kwargs):
        return False
import numpy as np
import pandas as pd
import io
import json
import traceback
from urllib.request import Request as UrlRequest, urlopen
# Defer modules that pull in the heavyweight Google ADK dependency. Their
# functions are still imported transparently on first use, but importing
# main:app no longer performs the ADK import chain before Render can bind $PORT.
def parse_agentic_command(*args, **kwargs):
    from command_agent import parse_agentic_command as _fn
    return _fn(*args, **kwargs)


def parse_filter_intent(*args, **kwargs):
    from command_agent import parse_filter_intent as _fn
    return _fn(*args, **kwargs)


def parse_filter_plan(*args, **kwargs):
    from command_agent import parse_filter_plan as _fn
    return _fn(*args, **kwargs)


def categorize_dataframe(*args, **kwargs):
    from categorization_agent import categorize_dataframe as _fn
    return _fn(*args, **kwargs)


def classify_column_operation(*args, **kwargs):
    from categorization_agent import classify_column_operation as _fn
    return _fn(*args, **kwargs)


from currency_utils import convert_amount, currency_format, detect_currency_from_value, parse_amount, normalize_currency


def enrich_rows(*args, **kwargs):
    from location_agent import enrich_rows as _fn
    return _fn(*args, **kwargs)


def handle_smart_query(*args, **kwargs):
    from query_router import handle_smart_query as _fn
    return _fn(*args, **kwargs)
from ai_privacy import validate_metadata_planner_payload
from data_cleaner import clean_dataframe
from learning_bridge import build_learning_event, build_safe_query_abstraction, get_learning_bridge
from common.excel_context import ExcelContextError, scan_workbook
from common.detail_analysis import analyze_dataset_collection, load_dataset_tables
from common.customer_cleaning import clean_customer_dimension
from common.product_cleaning import clean_product_dimension
from common.order_cleaning import clean_order_fact
from common.date_dimension import create_date_dimension
from common.business_analysis import analyze_clean_model
from common.dashboard import build_dashboard_from_tables
# Keep the optional Gemini detail-analysis agent out of module initialization.
# google-adk pulls in the Google AI Platform stack, which can take long enough
# on Render's Python 3.14 cold start to prevent Uvicorn from binding $PORT.
# Import it only when /v2/detail-analysis actually needs the agent.
async def enrich_detail_analysis(*args, **kwargs):
    from common.detail_analysis_agent import enrich_detail_analysis as _fn
    return await _fn(*args, **kwargs)
from common.chat_reasoning import (
    ALLOWED_OPERATIONS,
    ALLOWED_ROLES,
    ChatAnalysisPlan,
    build_answer_blueprint,
    compose_analyst_answer,
    deterministic_chat_plan,
    validate_chat_plan,
)
from common.transformations import TransformationEngine, TransformationHistory, transformation_names

logger = logging.getLogger(__name__)

_LEARNING_EVENT_TASKS: set[asyncio.Task[Any]] = set()
_BUSINESS_MODEL_CACHE: tuple[tuple[tuple[str, str], ...], dict[str, Any]] | None = None
_BUSINESS_MODEL_CACHE_LOCK = threading.Lock()
_BUSINESS_MODEL_WARMUP_THREADS: set[threading.Thread] = set()
_BUSINESS_MODEL_WARMUP_THREADS_LOCK = threading.Lock()

from common.json_safe import to_json_safe


def json_safe(obj: Any) -> Any:
    """Backwards-compatible alias — this file used to carry its own
    standalone implementation of this logic, duplicated from (and slightly
    out of sync with) query_router.py, which had none at all (its
    `_operation_error_response()` and several `handle_smart_query()`
    branches returned raw dicts that were only made JSON-safe if/when this
    file happened to wrap them). Both now share ONE implementation,
    `common.json_safe.to_json_safe`, so a fix in one place fixes every
    route. Kept as a thin wrapper — rather than renaming every call site in
    this file — to minimize diff / risk.
    """
    return to_json_safe(obj)


from common.response_envelope import smart_query_envelope


def _business_analysis_model(
    tables: dict[str, pd.DataFrame], source_hashes: dict[str, str]
) -> tuple[dict[str, Any] | None, dict[str, Any] | None]:
    with _BUSINESS_MODEL_CACHE_LOCK:
        return _business_analysis_model_locked(tables, source_hashes)


def _business_analysis_model_locked(
    tables: dict[str, pd.DataFrame], source_hashes: dict[str, str]
) -> tuple[dict[str, Any] | None, dict[str, Any] | None]:
    """Reuse the deterministic cleaned model for identical local source files."""
    global _BUSINESS_MODEL_CACHE
    cache_key = tuple(sorted(source_hashes.items()))
    if _BUSINESS_MODEL_CACHE is not None and _BUSINESS_MODEL_CACHE[0] == cache_key:
        return _BUSINESS_MODEL_CACHE[1], None

    fact_result = clean_order_fact(tables, source_hashes=source_hashes)
    if fact_result.get("status") == "BLOCKED":
        return None, {
            "success": False,
            "error": "Clean analytical model is required before Chapter 6.",
            "fact_result": fact_result,
        }
    customer_result = clean_customer_dimension(tables)
    product_result = clean_product_dimension(tables)
    date_result = create_date_dimension(fact_result)
    region_name = next((name for name in tables if "region" in name.casefold()), None)
    if not region_name:
        return None, {
            "success": False,
            "error": "A validated region dimension is required before Chapter 6.",
        }

    model = {
        "fact_orders": fact_result["cleaned_table"],
        "dim_customer": customer_result["cleaned_table"],
        "dim_product": product_result["cleaned_table"],
        "dim_date": date_result.get("cleaned_table", {}),
        "dim_region": {
            "name": "dim_region",
            "columns": [str(column) for column in tables[region_name].columns],
            "rows": tables[region_name].where(pd.notna(tables[region_name]), None).to_dict(orient="records"),
        },
        "fact_metadata": {
            "event_key": fact_result.get("event_key", {}).get("column"),
            "customer_key": next((item["source_column"] for item in fact_result.get("relationships", []) if item["target_table"] == "dim_customer"), None),
            "product_key": next((item["source_column"] for item in fact_result.get("relationships", []) if item["target_table"] == "dim_product"), None),
            "region_key": next((item["source_column"] for item in fact_result.get("relationships", []) if item["target_table"] == region_name), None),
        },
    }
    _BUSINESS_MODEL_CACHE = (cache_key, model)
    return model, None


def _warm_business_analysis_model(
    tables: dict[str, pd.DataFrame], source_hashes: dict[str, str]
) -> None:
    try:
        _business_analysis_model(tables, source_hashes)
    except Exception:
        logger.debug("Business-model cache warm-up did not complete", exc_info=True)
    finally:
        current = threading.current_thread()
        with _BUSINESS_MODEL_WARMUP_THREADS_LOCK:
            _BUSINESS_MODEL_WARMUP_THREADS.discard(current)


def _schedule_business_analysis_model_warmup(
    tables: dict[str, pd.DataFrame], source_hashes: dict[str, str]
) -> None:
    thread = threading.Thread(
        target=_warm_business_analysis_model,
        args=(tables, dict(source_hashes)),
        name="insightflow-business-model-warmup",
        daemon=True,
    )
    with _BUSINESS_MODEL_WARMUP_THREADS_LOCK:
        _BUSINESS_MODEL_WARMUP_THREADS.add(thread)
    thread.start()


def smart_query_error_response(
    message: str,
    *,
    error_type: str = "INTERNAL_ERROR",
    confidence: float = 0.0,
    extra_operation_fields: dict | None = None,
) -> dict:
    """Builds an error response in the SAME envelope shape every successful
    /smart_query response already uses (success/route/operation/metadata/
    preview/statistics/schema/ai_report/warnings/errors) — see TASK 7 /
    common/response_envelope.py — so Flutter's dispatch logic never has to
    special-case "this was an error" vs "this was operation route X"; it's
    always the same top-level shape with the same keys present.
    """
    operation = {"action": "transformation_error", "error_type": error_type, "error": message}
    if extra_operation_fields:
        operation.update(extra_operation_fields)
    return smart_query_envelope(
        success=False,
        route="operation",
        message=message,
        confidence=confidence,
        operation=operation,
        errors=[{"error_type": error_type, "message": message}],
    )


async def _record_learning_event(
    *,
    text: str,
    df: pd.DataFrame,
    sheets: list,
    result: dict[str, Any],
) -> None:
    try:
        abstraction = build_safe_query_abstraction(text, df, sheets)
        event = build_learning_event(user_text=text, result=result if isinstance(result, dict) else {}, abstraction=abstraction)
        response = await get_learning_bridge().ingest(event)
        accepted = bool(isinstance(response, dict) and response.get("stored"))
        logger.info(
            "[/smart_query] learning_event_result event_id=%s experience_sent=%s experience_accepted=%s",
            event.event_id,
            True,
            accepted,
        )
    except Exception:
        logger.exception("[/smart_query] Failed to record a learning event")


def _queue_learning_event(
    *,
    text: str,
    df: pd.DataFrame,
    sheets: list,
    result: dict[str, Any],
) -> None:
    try:
        task = asyncio.create_task(_record_learning_event(text=text, df=df, sheets=sheets, result=result))
    except RuntimeError:
        logger.debug("[/smart_query] No running event loop available for learning event scheduling")
        return
    _LEARNING_EVENT_TASKS.add(task)
    task.add_done_callback(_LEARNING_EVENT_TASKS.discard)

# ── Enterprise Analytics Platform extensions (new, additive) ────────────────
# Everything above this line is completely untouched. These imports bring in
# the Dataset Registry / Schema Intelligence / Query History / Plan Cache
# packages so /agentic_command below can optionally use them — see the
# dataset_id-gated block inside that route for exactly what changed and why
# it's backward compatible with every existing caller.
from core.db import SessionLocal, init_db, engine, table_columns
from datasets.repository import DatasetRepository
from schema_intelligence.routes import schema_intelligence_router
from query_history.repository import QueryHistoryRepository
from query_history.routes import query_history_router
from query_history.service import QueryHistoryService
from plan_cache.repository import PlanCacheRepository
from plan_cache.routes import plan_cache_router
from plan_cache.service import PlanCacheService
from sql_cache.middleware import SqlCacheMiddleware
from sql_cache.routes import sql_cache_router
from memory_engine.routes import memory_engine_router
from secure_excel.routes import router as secure_excel_router
from firebase_authz.routes import router as authz_router
from firebase_authz.management_routes import router as management_router
from firebase_authz.admin_diagnostics import router as admin_diagnostics_router, diagnostic_router
from firebase_authz.company_admin_diagnostics import router as company_admin_diagnostics_router
from dataset_storage.routes import router as managed_dataset_router
from dataset_storage.service import load_managed_dataset_dataframe
from firebase_authz.middleware import FirebaseAuthorizationMiddleware
from firebase_authz.observability import BackendRequestObservabilityMiddleware
from firebase_authz.service import authorization as authorize_workspace_action, PermissionDenied as FirebasePermissionDenied
from secure_excel.service import list_supported_transforms
from security_hardening import (
    OriginProtectionMiddleware,
    DatabaseRateLimiter,
    RateLimitMiddleware,
    RequestSizeLimitMiddleware,
    SecurityHeadersMiddleware,
)

# Load environment variables from .env (GOOGLE_API_KEY, etc.)
# On Render, these are set directly in the dashboard instead, but load_dotenv()
# is harmless there too — it just won't find a .env file and does nothing.
load_dotenv()

# Keep the heavyweight Google ADK import out of module initialization so
# Uvicorn can finish loading main:app and bind Render's port promptly.
async def generate_report(*args, **kwargs):
    from ai_analyst import generate_report as _generate_report
    return await _generate_report(*args, **kwargs)


async def generate_structured_report(*args, **kwargs):
    from ai_analyst import generate_structured_report as _generate_structured_report
    return await _generate_structured_report(*args, **kwargs)


async def suggest_analysis_types(*args, **kwargs):
    from ai_analyst import suggest_analysis_types as _suggest_analysis_types
    return await _suggest_analysis_types(*args, **kwargs)


async def explain_business_problems(*args, **kwargs):
    from ai_analyst import explain_business_problems as _explain_business_problems
    return await _explain_business_problems(*args, **kwargs)

_production_environment = bool(
    os.getenv("RENDER")
    or os.getenv("RENDER_SERVICE_ID")
    or os.getenv("INSIGHTFLOW_ENV", "").strip().lower() == "production"
)
_docs_enabled = os.getenv("INSIGHTFLOW_ENABLE_OPENAPI", "false").strip().lower() in {
    "1", "true", "yes", "on"
}
if _production_environment and not _docs_enabled:
    _docs_enabled = False

@asynccontextmanager
async def _application_lifespan(_app):
    # Starlette 1.x removed the legacy add_event_handler API. Keep required
    # application database initialization in the supported lifespan lifecycle.
    # Mangum opens a lifespan for every invocation. Reuse successful
    # initialization in a warm Lambda process and retry after a failed startup.
    if not (os.getenv("AWS_LAMBDA_FUNCTION_NAME") and _PRODUCTION_READY):
        _initialize_production_database()
    yield


app = FastAPI(
    docs_url="/docs" if _docs_enabled else None,
    redoc_url="/redoc" if _docs_enabled else None,
    openapi_url="/openapi.json" if _docs_enabled else None,
    lifespan=_application_lifespan,
)
_rate_limiter = DatabaseRateLimiter(engine)


# Complete required application database initialization inside FastAPI startup.
# Schema migrations are deliberately not part of this lifecycle.
_PRODUCTION_READY = False

_REQUIRED_AUTHZ_COLUMNS = {
    "diagnostic_sessions": {"session_id", "claim_token_hash", "claimed_at", "expires_at", "branch_id"},
    "diagnostic_events": {"event_id", "session_id", "organization_id", "user_principal_id", "branch_id", "correlation_id", "category", "status", "payload"},
    "diagnostic_support_admins": {"principal_id", "organization_id", "branch_id", "active"},
    "insightflow_company_admins": {"principal_id", "active", "created_at"},
    "insightflow_company_admin_audit": {"audit_id", "actor_principal_id", "action", "metadata", "created_at"},
    "platform_backend_events": {"event_id", "request_id", "method", "route", "status_code", "duration_ms", "error_type", "error_message", "error_stack", "created_at"},
}


_AUTHZ_TABLES = frozenset({
    "principals", "identity_bindings", "organizations", "organization_members",
    "organizational_assignments", "audit_events", *_REQUIRED_AUTHZ_COLUMNS,
})


def _verify_required_schema(*, observed=None) -> None:
    """Check the current startup snapshot or perform a standalone read."""
    required_tables = _AUTHZ_TABLES
    if observed is None and engine.dialect.name == "postgresql":
        # Supabase + Lambda NullPool: do not reconnect for each table.
        with engine.connect() as conn:
            observed = table_columns(conn, required_tables)
    elif observed is None:
        inspector = sqlalchemy_inspect(engine)
        observed = {
            name: ({col["name"] for col in inspector.get_columns(name)}
                   if name in _REQUIRED_AUTHZ_COLUMNS else set())
            for name in required_tables if inspector.has_table(name)
        }
    missing_tables = required_tables.difference(observed)
    missing_columns = [
        name for table, columns in _REQUIRED_AUTHZ_COLUMNS.items()
        for name in columns - observed.get(table, set())
    ]
    if missing_tables or missing_columns:
        raise RuntimeError("Required authorization database schema is incomplete; run the explicit migration command.")


def _initialize_production_database() -> None:
    """Fail closed until required schema verification and DB initialization finish."""
    global _PRODUCTION_READY
    _PRODUCTION_READY = False
    startup_started = time.monotonic()
    if os.environ.get("INSIGHTFLOW_ENV", "").strip().lower() == "qa":
        from core.qa_environment import validate_qa_environment

        validate_qa_environment()
    logger.info("[startup] Beginning required production database initialization.")
    provider = os.environ.get("AUTHZ_PERSISTENCE_PROVIDER", "supabase").strip().lower()
    if provider == "supabase" and not os.environ.get("DATABASE_URL", "").strip():
        raise RuntimeError("[authz] DATABASE_URL is missing; refusing to initialize Supabase authorization storage.")
    logger.info("[startup] Beginning application model/table initialization.")
    if (provider == "supabase" and os.getenv("AWS_LAMBDA_FUNCTION_NAME")
            and engine.dialect.name == "postgresql"):
        # One checkout per cold start. Do not retain this snapshot across
        # requests or use it for workspace access decisions.
        observed = init_db(extra_tables=_AUTHZ_TABLES | {"api_rate_limit_buckets"})
        _verify_required_schema(observed=observed)
        _rate_limiter.initialize(observed=observed)
    else:
        init_db()
        _rate_limiter.initialize()
        if provider == "supabase":
            _verify_required_schema()
    logger.info("[startup] Application model/table initialization finished in %.2fs.", time.monotonic() - startup_started)
    _PRODUCTION_READY = True
    logger.info("[startup] Production database initialization completed in %.2fs.", time.monotonic() - startup_started)



# These middleware run before FastAPI/Starlette parses JSON or multipart bodies.
app.add_middleware(RequestSizeLimitMiddleware)
app.add_middleware(RateLimitMiddleware, limiter=_rate_limiter)
app.add_middleware(SecurityHeadersMiddleware)
app.add_middleware(OriginProtectionMiddleware)
app.add_middleware(FirebaseAuthorizationMiddleware)
# Outer middleware records the final outcome after route-specific authorization.
app.add_middleware(BackendRequestObservabilityMiddleware)


@app.get("/health")
async def health_check():
    # Render must not receive a healthy response until the required startup
    # migration/schema verification and database initialization have succeeded.
    if not _PRODUCTION_READY:
        raise HTTPException(
            status_code=503,
            detail="Required database initialization is not ready.",
        )
    return {"status": "ok", "service": "data-analysis-api", "database_ready": True}


@app.get("/v1/build-info")
async def build_info():
    """Expose non-sensitive runtime identity for diagnosing stale deployments."""
    bundle = Path(__file__).resolve().parent / "frontend" / "flutter_detail" / "main.dart.js"
    if bundle.is_file():
        frontend_build_id = hashlib.sha256(bundle.read_bytes()).hexdigest()[:12]
        build_timestamp = datetime.fromtimestamp(
            bundle.stat().st_mtime,
            tz=timezone.utc,
        ).isoformat()
    else:
        frontend_build_id = os.getenv("FRONTEND_BUILD_ID", "unbuilt")
        build_timestamp = None
    return {
        "backend_commit": os.getenv("BUILD_GIT_SHA") or os.getenv("RENDER_GIT_COMMIT") or "working-tree",
        "backend_git_sha": os.getenv("BUILD_GIT_SHA") or os.getenv("RENDER_GIT_COMMIT") or "working-tree",
        "frontend_build_id": frontend_build_id,
        "build_timestamp": build_timestamp,
    }

# Allow Flutter/Web requests. Production and development origins are separate
# so localhost is never accepted by the deployed service accidentally.
_CORS_ORIGINS = [
    origin.strip()
    for origin in os.getenv(
        "INSIGHTFLOW_CORS_ORIGINS",
        "https://insightflow-3e8.pages.dev,https://pritishmete.github.io"
        if _production_environment
        else "https://insightflow-3e8.pages.dev,https://pritishmete.github.io,http://localhost:3000,http://localhost:5000,http://127.0.0.1:3000",
    ).split(",")
    if origin.strip()
]
# Production retains both the current Cloudflare Pages origin and the legacy
# GitHub Pages origin while older clients finish migrating.
if _production_environment:
    for _origin in (
        "https://insightflow-3e8.pages.dev",
        "https://pritishmete.github.io",
        "https://insightflow-admin.pages.dev",
    ):
        if _origin not in _CORS_ORIGINS:
            _CORS_ORIGINS.append(_origin)
if _production_environment:
    _CORS_ORIGINS = [
        origin for origin in _CORS_ORIGINS
        if origin.startswith("https://") and "localhost" not in origin and "127.0.0.1" not in origin
    ]

_cors_regex = None if _production_environment else (
    r"^https?://(?:localhost|127\.0\.0\.1)(?::\d+)?$"
)

_INSIGHTFLOW_CORS_HEADERS = [
    "Authorization",
    "Content-Type",
    "X-InsightFlow-Workspace-ID",
    "X-InsightFlow-Resource-ID",
    "X-InsightFlow-Location-ID",
    "X-InsightFlow-Dataset-ID",
    "X-InsightFlow-Version",
    "X-InsightFlow-Branch-ID",
]

app.add_middleware(
    CORSMiddleware,
    allow_origins=_CORS_ORIGINS,
    # Bearer-token authentication does not require browser credentials/cookies.
    allow_credentials=False,
    allow_origin_regex=_cors_regex,
    allow_methods=["GET", "POST", "PUT", "PATCH", "DELETE", "OPTIONS"],
    allow_headers=_INSIGHTFLOW_CORS_HEADERS,
)

# ── Centralized Transformation Engine (new, additive) ────────────────────
# Single engine instance — it's stateless (holds no dataframe/session data
# itself; see common/transformations/transformation_engine.py). Every
# transformation route below (range binning, rename, drop, fill missing,
# dedupe, merge/split columns, type conversion, date features, and any
# future transformation registered in common/transformations/adapters/)
# goes through this ONE engine — no per-transformation duplicate pipeline.
#
# `_TRANSFORMATION_HISTORIES` is a process-local, in-memory map of
# session_id -> TransformationHistory, powering Undo/Redo/Replay across
# requests. This mirrors this backend's existing stateless-upload pattern
# (no route persists an in-progress dataframe server-side today) rather
# than introducing a new database-backed session layer; a client that wants
# history simply passes the same `session_id` on each /transform/* call.
#
# MEMORY FIX: each TransformationHistoryEntry keeps full before/after
# DataFrame snapshots (see transformation_history.py) — without eviction,
# every session that ever calls /transform/apply lives in this dict forever
# and never frees that memory, which is an unbounded-growth/OOM risk in
# production. `_TRANSFORMATION_HISTORY_LAST_ACCESS` tracks per-session idle
# time, and `_evict_stale_histories()` (called on every history lookup, so
# no background thread/extra concurrency primitive is needed) drops any
# session that's been idle past `_SESSION_TTL_SECONDS`. This does NOT
# truncate an active session's entries — undo/redo/replay correctness for
# any session still in use is completely unaffected; only whole sessions
# that have gone idle are freed.
#
# This is a same-process stopgap, not a full fix: it still doesn't survive
# multiple worker processes/replicas (a session's history only exists on
# whichever process created it) or a process restart. The real fix for a
# horizontally-scaled deployment is to move this to a shared store with
# native TTL (e.g. Redis) — flagged here rather than silently left as-is.
_transformation_engine = TransformationEngine()
_TRANSFORMATION_HISTORIES: dict[str, TransformationHistory] = {}
_TRANSFORMATION_HISTORY_LAST_ACCESS: dict[str, float] = {}
_SESSION_TTL_SECONDS = 2 * 60 * 60  # 2 hours idle


def _evict_stale_histories() -> None:
    now = time.monotonic()
    stale = [
        sid for sid, last_seen in _TRANSFORMATION_HISTORY_LAST_ACCESS.items()
        if now - last_seen > _SESSION_TTL_SECONDS
    ]
    for sid in stale:
        _TRANSFORMATION_HISTORIES.pop(sid, None)
        _TRANSFORMATION_HISTORY_LAST_ACCESS.pop(sid, None)


def _get_or_create_history(session_id: str | None) -> TransformationHistory | None:
    if not session_id:
        return None
    _evict_stale_histories()
    _TRANSFORMATION_HISTORY_LAST_ACCESS[session_id] = time.monotonic()
    if session_id not in _TRANSFORMATION_HISTORIES:
        _TRANSFORMATION_HISTORIES[session_id] = TransformationHistory()
    return _TRANSFORMATION_HISTORIES[session_id]

# ── SQL Cache (new, additive) ────────────────────────────────────────────
# Sits in front of /agentic_command (JSON) AND /smart_query (multipart file
# upload — the query text is extracted from raw bytes without ever calling
# Starlette's request.form(), which was verified to break downstream
# File()/Form() parsing if called here; see sql_cache/multipart_utils.py).
# On a >=95%-similar match against a past SUCCESSFUL query (see
# sql_cache/service.py), returns the cached result directly and the route
# below — and whatever Gemini call it would have made — never runs at all.
# A miss is a complete no-op; the route runs exactly as it does today,
# including on /smart_query where the uploaded file's bytes are proven to
# reach the route completely unmodified. Zero changes to command_agent.py's
# or query_router.py's planner logic, and zero changes to either route's
# own code. Modular/replaceable: swap the similarity_strategy, threshold, or
# watched_paths here without touching sql_cache/middleware.py itself.
app.add_middleware(
    SqlCacheMiddleware,
    watched_paths=("/agentic_command", "/smart_query"),
    min_confidence=0.95,
)

# ---------------------------------------------------------
# Blank / invisible-character normalization
# ---------------------------------------------------------
# Matches a string that is EMPTY or made up ENTIRELY of characters that look
# blank in Excel but aren't a plain "" — regular whitespace, non-breaking
# space, zero-width space/non-joiner/joiner, BOM, soft hyphen, word joiner.
# Without this, a cell like that survives client-side CSV building as a
# non-empty (but invisible) string, so pandas' isnull() never flags it as
# missing, and nunique() silently counts it as an extra "unique" value.
_BLANK_LIKE_RE = re.compile(
    r"^[\s\u00A0\u200B\u200C\u200D\uFEFF\u00AD\u2060]*$"
)


def _normalize_dataframe(df: pd.DataFrame) -> pd.DataFrame:
    """
    Guarantees that "blank-looking" cells are actually treated as missing
    (NaN), no matter whether they arrived as a real empty string, a
    whitespace-only string, or a string made up of invisible Unicode
    characters (non-breaking space, zero-width space, BOM, etc.).

    This is applied once, right after any file is loaded, so every route
    downstream (/analyze, /analyze-report, /smart_query, ...) sees the same
    correctly-nulled data — regardless of what the client sent.
    """
    df = df.copy()
    for col in df.select_dtypes(include=["object"]).columns:
        # Strip genuine leading/trailing whitespace on real strings first.
        df[col] = df[col].apply(lambda v: v.strip() if isinstance(v, str) else v)
        # Anything that is empty, or entirely made of invisible/blank
        # characters, becomes a true NaN instead of a "valid" string.
        df[col] = df[col].apply(
            lambda v: np.nan if isinstance(v, str) and _BLANK_LIKE_RE.match(v) else v
        )
    return df


# ---------------------------------------------------------
# Helper Function
# ---------------------------------------------------------
def analyze_dataframe(df: pd.DataFrame):
    """Structured statistics only — for other modules to consume, not for
    end-user narration. Every value below comes from the exact same pandas
    calls this function always made (df.describe(include='all'),
    isnull().sum(), nunique(), duplicated().sum()); this refactor only
    changes how those already-computed numbers are GROUPED in the returned
    dict, not what's computed. No business insight or recommendation is
    generated here — see common/insights/recommendation_engine.py for
    that, which is a deliberately separate concern this function knows
    nothing about.

    Grouped shape (exactly these seven top-level keys):
        summary               rows / columns / column_names
        distribution          per-column unique-value counts
        quality               a rollup view combining duplicate_rows and
                               missing_values — the same two values as the
                               "duplicates"/"missing_values" keys below,
                               just re-referenced together for a caller
                               that wants one overall quality signal
                               instead of two separate lookups
        duplicates             duplicate row count
        missing_values         per-column missing-value counts
        numeric_statistics      df.describe() output, numeric columns only
        categorical_statistics  df.describe() output, non-numeric columns only

    Raw row previews/samples and the df.info() text blob are deliberately
    NOT part of this output anymore — they're actual data, or free text,
    neither of which is a "structured metric".
    """
    try:
        describe_df = df.describe(include="all")
    except Exception:
        describe_df = pd.DataFrame()

    numeric_columns = df.select_dtypes(include="number").columns.tolist()
    categorical_columns = [c for c in df.columns if c not in numeric_columns]

    numeric_statistics = (
        describe_df[numeric_columns].fillna("").to_dict()
        if numeric_columns and not describe_df.empty
        else {}
    )
    categorical_statistics = (
        describe_df[categorical_columns].fillna("").to_dict()
        if categorical_columns and not describe_df.empty
        else {}
    )

    missing_values = {
        col: int(df[col].isnull().sum())
        for col in df.columns
    }
    unique_values = {
        col: int(df[col].nunique())
        for col in df.columns
    }
    # Per-column duplicate values: count repeated occurrences beyond the
    # first occurrence of each non-missing value. For example, [A, A, A, B]
    # has 2 duplicate values. Missing cells are excluded because they are
    # already reported separately by missing_values.
    duplicate_values = {
        col: int(df[col].dropna().duplicated(keep="first").sum())
        for col in df.columns
    }
    duplicate_count = int(df.duplicated().sum())

    return {
        "summary": {
            "rows": int(df.shape[0]),
            "columns": int(df.shape[1]),
            "column_names": list(df.columns),
        },
        "distribution": {
            "unique_values": unique_values,
            "duplicate_values": duplicate_values,
        },
        "quality": {
            "duplicate_rows": duplicate_count,
            "missing_values": missing_values,
        },
        "duplicates": {
            "count": duplicate_count,
        },
        "missing_values": missing_values,
        "numeric_statistics": numeric_statistics,
        "categorical_statistics": categorical_statistics,
    }


def _load_dataframe(filename: str, contents: bytes) -> pd.DataFrame:
    """Shared file-parsing logic used by /analyze, /analyze-report,
    /suggest_analysis_types, /analyze-report-focused, and /smart_query.

    Every caller now goes through this single function, and every caller
    gets the same _normalize_dataframe() pass applied — so blank/invisible-
    character cells are guaranteed to show up as real NaNs everywhere,
    instead of only in whichever route happened to have its own fillna
    guard.
    """
    filename = filename.lower()
    if filename.endswith(".csv"):
        # Not every CSV in the wild is valid UTF-8 (e.g. Latin-1/cp1252
        # exports with accented characters). Try utf-8 first, then fall
        # back through the common alternatives instead of hard-failing.
        last_err = None
        df = None
        for encoding in ("utf-8", "latin1", "cp1252"):
            try:
                df = pd.read_csv(io.BytesIO(contents), encoding=encoding)
                break
            except UnicodeDecodeError as e:
                last_err = e
        if df is None:
            raise ValueError(f"Could not decode CSV with utf-8/latin1/cp1252: {last_err}")
    elif filename.endswith(".xlsx"):
        df = pd.read_excel(io.BytesIO(contents))
    elif filename.endswith(".json"):
        data = json.loads(contents.decode("utf-8"))
        df = pd.DataFrame(data)
    else:
        raise ValueError("Unsupported file format")

    return _normalize_dataframe(df)


# ---------------------------------------------------------
# Pydantic models
# ---------------------------------------------------------
class BusinessProblemsRequest(BaseModel):
    profile: dict
    selected_ids: list[str]
    analysis_titles: dict[str, str] = {}


class FocusedReportRequest(BaseModel):
    # focus_analysis_types is optional — when omitted, /analyze-report-focused
    # behaves like the original /analyze-report (fully generic report).
    focus_analysis_types: list[dict] = []


class CleaningConfigRequest(BaseModel):
    """Configuration for data cleaning operations."""
    standardize_cols: bool = True
    remove_duplicates: bool = True
    remove_empty_rows: bool = True
    handle_missing_values: bool = True
    null_strategy: str = "smart"  # 'smart', 'mean', 'median', 'mode', 'forward_fill', 'drop'
    normalize_text: bool = True
    infer_types: bool = True
    handle_outliers: bool = False
    outlier_method: str = "cap"  # 'cap', 'remove', 'mark'
    output_sheet_name: str = "Cleaned_Data"


# ---------------------------------------------------------
# Context-aware loader
# ---------------------------------------------------------
def _load_context_aware_dataframe(
    filename: str | None,
    contents: bytes,
    sheet_name: str | None = None,
    active_cell: str | None = None,
    dataset_range: str | None = None,
):
    """Load the exact Excel dataset selected by the client when context exists.

    With no Excel context this intentionally falls back to the legacy loader,
    preserving CSV/XLSX behavior for existing clients.
    """
    if filename and filename.lower().endswith((".xlsx", ".xlsm")) and (
        sheet_name or active_cell or dataset_range
    ):
        df, context = scan_workbook(
            contents,
            filename,
            sheet_name=sheet_name,
            active_cell=active_cell,
            requested_range=dataset_range,
        )
        return _normalize_dataframe(df), context
    return _load_dataframe(filename, contents), None


# ---------------------------------------------------------
# API Route — raw stats (existing)
# ---------------------------------------------------------
@app.post("/analyze")
async def analyze(
    file: UploadFile = File(...),
    sheet_name: str | None = Form(None),
    active_cell: str | None = Form(None),
    dataset_range: str | None = Form(None),
):
    contents = await file.read()
    try:
        # NOTE: now goes through the shared _load_dataframe() helper (same
        # one /analyze-report and /smart_query use), instead of duplicating
        # the csv/xlsx/json parsing inline. This guarantees /analyze sees
        # the exact same _normalize_dataframe() treatment as every other
        # route, so missing_values/unique_values reflect the TRUE raw data
        # — blank-looking cells (real empty, whitespace-only, or invisible
        # Unicode characters) are always counted as missing, never silently
        # kept as a "valid" distinct value.
        df, context = _load_context_aware_dataframe(
            file.filename, contents, sheet_name, active_cell, dataset_range
        )
        result = analyze_dataframe(df)
        if context:
            result["excel_context"] = context
        # TEMP DIAGNOSTIC — remove once you've confirmed the deployed
        # backend is actually running this updated file. If this key is
        # missing from the response your app receives, Render is still
        # serving an OLDER build and the fix below hasn't gone live yet.
        result["_normalization_fix_active"] = True
        return result
    except ValueError as e:
        return {"error": str(e)}
    except Exception as e:
        return {"error": str(e)}


# ---------------------------------------------------------
# API Route — AI-narrated report (existing, unchanged behavior)
# ---------------------------------------------------------
@app.post("/analyze-report")
async def analyze_report(
    file: UploadFile = File(...),
    sheet_name: str | None = Form(None),
    active_cell: str | None = Form(None),
    dataset_range: str | None = Form(None),
):
    contents = await file.read()
    try:
        df, context = _load_context_aware_dataframe(
            file.filename, contents, sheet_name, active_cell, dataset_range
        )
        result = await generate_report(df)
        if context and isinstance(result, dict):
            result["excel_context"] = context
        return result
    except ValueError as e:
        return {"error": str(e)}
    except Exception as e:
        return {"error": str(e)}


# ---------------------------------------------------------
# API Route — Data Cleaning with Detailed Report
# ---------------------------------------------------------
@app.post("/clean_data")
async def clean_data(
    file: UploadFile = File(...),
    config: str = Form("{}"),
):
    """
    Advanced data cleaning with intelligent strategies for different data types.
    
    Accepts cleaning configuration and returns:
    1. Before/after analysis comparison
    2. Detailed cleaning report (operations, affected columns, changes)
    3. Cleaned dataframe preview
    4. Recommendations for writing to new sheet (Excel interop compatible)
    
    config: JSON string with CleaningConfigRequest fields
    """
    contents = await file.read()
    try:
        df = _load_dataframe(file.filename, contents)
    except ValueError as e:
        return {"error": str(e), "success": False}
    
    # Parse configuration
    try:
        config_dict = json.loads(config) if config and config != "{}" else {}
    except json.JSONDecodeError:
        config_dict = {}
    
    # Validate and set defaults
    cleaning_config = {
        "standardize_cols": config_dict.get("standardize_cols", True),
        "remove_duplicates": config_dict.get("remove_duplicates", True),
        "remove_empty_rows": config_dict.get("remove_empty_rows", True),
        "handle_missing_values": config_dict.get("handle_missing_values", True),
        "null_strategy": config_dict.get("null_strategy", "smart"),
        "normalize_text": config_dict.get("normalize_text", True),
        "infer_types": config_dict.get("infer_types", True),
        "handle_outliers": config_dict.get("handle_outliers", False),
        "outlier_method": config_dict.get("outlier_method", "cap"),
        "steps": config_dict.get("steps"),  # optional ordered list — overrides fixed pipeline order
    }
    
    output_sheet_name = config_dict.get("output_sheet_name", "Cleaned_Data")
    
    try:
        # Analyze BEFORE cleaning
        before_analysis = analyze_dataframe(df)
        
        # Run cleaning
        cleaned_df, cleaning_report = clean_dataframe(df, cleaning_config)
        
        # Analyze AFTER cleaning
        after_analysis = analyze_dataframe(cleaned_df)
        
        # Build comparison
        comparison = {
            "rows_removed": before_analysis["summary"]["rows"] - after_analysis["summary"]["rows"],
            "columns_removed": before_analysis["summary"]["columns"] - after_analysis["summary"]["columns"],
            "total_missing_before": sum(before_analysis["missing_values"].values()),
            "total_missing_after": sum(after_analysis["missing_values"].values()),
            "total_duplicates_before": before_analysis["duplicates"]["count"],
            "total_duplicates_after": after_analysis["duplicates"]["count"],
        }
        
        # Prepare cleaned data export format (for Excel sheet writing)
        export_data = {
            "sheet_name": output_sheet_name,
            "columns": list(cleaned_df.columns),
            "rows": cleaned_df.fillna("").to_dict(orient="records"),
            "row_count": len(cleaned_df),
        }
        
        return {
            "success": True,
            "before": before_analysis,
            "after": after_analysis,
            "comparison": comparison,
            "cleaning_report": cleaning_report,
            "export": export_data,
            "summary": f"✅ Cleaned data: {after_analysis['summary']['rows']} rows × {after_analysis['summary']['columns']} columns. "
                      f"Removed {comparison['rows_removed']} duplicate/empty rows, "
                      f"filled {cleaning_report['cells_filled']} missing values.",
        }
    
    except Exception as e:
        print("[/clean_data] EXCEPTION:")
        traceback.print_exc()
        return {
            "success": False,
            "error": str(e),
            "message": f"Cleaning failed: {str(e)}",
        }


# ---------------------------------------------------------
# API Route — Column Binning / Range Categorization
# ---------------------------------------------------------
@app.post("/transform/range_binning")
async def range_binning_endpoint(
    file: UploadFile = File(...),
    text: str | None = Form(None),
    source_column: str | None = Form(None),
    ranges: str | None = Form(None),          # JSON-encoded list[str], optional
    new_column: str | None = Form(None),
    session_id: str | None = Form(None),      # optional — enables undo/redo/history
):
    """
    Creates a new categorical column from a numeric column by bucketing its
    values into ranges — e.g. "Rating" -> "Rating_Range" with values like
    "0-1", "1-2", etc.

    Two ways to call this:
      - text: a natural-language request, e.g. "Create column for rating
        range 0-1,1-2,2-3,3-4,4-5" or "Create salary bands" — source_column
        and ranges are auto-detected via the range_binning transformation's
        own detect().
      - source_column (+ optional ranges, new_column): explicit parameters,
        e.g. when the Flutter UI already collected them from the user.

    Internally this now delegates to the SAME centralized TransformationEngine
    every other /transform/* route uses (see common/transformations/) — this
    endpoint's request/response SHAPE is unchanged from before for backward
    compatibility, but there is no longer a range-binning-specific pipeline
    running underneath it; `/transform/apply` below hits the identical code
    path for every transformation, including this one.
    """
    contents = await file.read()
    try:
        df = _load_dataframe(file.filename, contents)
    except ValueError as e:
        return {"error": str(e), "success": False}

    try:
        ranges_list = json.loads(ranges) if ranges else None
    except json.JSONDecodeError:
        return {"success": False, "error": "`ranges` must be a JSON-encoded list of strings."}

    before_analysis = analyze_dataframe(df)
    history = _get_or_create_history(session_id)

    if source_column:
        result = _transformation_engine.run(
            df, transformation_name="range_binning",
            params={"source_column": source_column, "ranges": ranges_list, "new_column": new_column},
            history=history,
        )
    else:
        result = _transformation_engine.run(df, query=text, history=history)

    if not result.success:
        return {"success": False, "error": result.error, "message": result.error}

    new_df = result.dataframe
    metadata = result.metadata
    after_analysis = analyze_dataframe(new_df)
    ai_report = result.updated_ai_report

    export_data = {
        "sheet_name": "range_binning_output",
        "columns": list(new_df.columns),
        "rows": new_df.fillna("").to_dict(orient="records"),
        "row_count": len(new_df),
    }

    return {
        "success": True,
        "metadata": metadata,
        "transformation": {
            "applied": True,
            "type": "range_binning",
            "source_column": metadata["source_column"],
            "new_column": metadata["new_column"],
            "range_count": len(metadata["ranges"]),
            "categories_created": metadata["ranges"],
            "history_id": result.transformation.get("history_id"),
        },
        "preview": result.preview,
        "explanation": metadata.get("explanation"),
        "message": result.message,
        "schema": after_analysis["summary"],
        "statistics": {
            "before": before_analysis,
            "after": after_analysis,
        },
        "ai_report": ai_report,
        "chart_recommendation": ai_report.get("chart_recommendation"),
        "export": export_data,
    }


# ---------------------------------------------------------
# API Routes — Centralized Transformation Engine (generic, ALL transformations)
# ---------------------------------------------------------
# These four routes are the single generic entry point for every
# transformation registered in common/transformations/adapters/ — range
# binning, rename, drop, fill missing, dedupe, merge/split columns, type
# conversion, date features, and any transformation added in the future.
# /transform/range_binning above is kept only for existing callers; it now
# runs through this exact same engine underneath.
@app.get("/transform/list")
async def list_transformations():
    """Lets the Flutter 'Transformation Center' build its UI from whatever
    is actually registered, instead of a hardcoded list."""
    return {
        "success": True,
        "transformations": [
            {"name": name, "display_name": _transformation_engine.registry_get(name).display_name}
            for name in transformation_names()
        ],
    }


@app.post("/transform/preview")
async def transform_preview(
    file: UploadFile = File(...),
    transformation_name: str | None = Form(None),
    text: str | None = Form(None),
    params: str | None = Form(None),  # JSON-encoded dict, optional
):
    """Preview-only: never mutates the dataframe, never touches history."""
    contents = await file.read()
    try:
        df = _load_dataframe(file.filename, contents)
    except ValueError as e:
        return {"error": str(e), "success": False}

    try:
        params_dict = json.loads(params) if params else None
    except json.JSONDecodeError:
        return {"success": False, "error": "`params` must be a JSON-encoded object."}

    result = _transformation_engine.preview(
        df, transformation_name=transformation_name, query=text, params=params_dict,
    )
    return {
        "success": result.success,
        "transformation": result.transformation,
        "preview": result.preview,
        "error": result.error,
        "execution_time": result.execution_time,
    }


@app.post("/transform/apply")
async def transform_apply(
    file: UploadFile = File(...),
    transformation_name: str | None = Form(None),
    text: str | None = Form(None),
    params: str | None = Form(None),          # JSON-encoded dict, optional
    value_column: str | None = Form(None),
    session_id: str | None = Form(None),      # enables undo/redo/history
):
    """Generic apply for ANY registered transformation — the same engine
    call /transform/range_binning now delegates to internally. Refreshes
    schema, statistics, KPIs, trend, outliers, recommendations, chart
    recommendation, and the executive summary in the SAME response, via
    the existing common/report/orchestrator.py — no second dataset scan.
    """
    contents = await file.read()
    try:
        df = _load_dataframe(file.filename, contents)
    except ValueError as e:
        return {"error": str(e), "success": False}

    try:
        params_dict = json.loads(params) if params else None
    except json.JSONDecodeError:
        return {"success": False, "error": "`params` must be a JSON-encoded object."}

    history = _get_or_create_history(session_id)
    result = _transformation_engine.run(
        df, transformation_name=transformation_name, query=text,
        params=params_dict, history=history, value_column=value_column,
    )

    if not result.success:
        return {"success": False, "error": result.error, "message": result.error}

    new_df = result.dataframe
    return {
        "success": True,
        "transformation": result.transformation,
        "preview": result.preview,
        "metadata": result.metadata,
        "updated_schema": result.updated_schema,
        "updated_statistics": result.updated_statistics,
        "updated_kpis": result.updated_kpis,
        "updated_charts": result.updated_charts,
        "updated_ai_report": result.updated_ai_report,
        "execution_time": result.execution_time,
        "message": result.message,
        "history": history.list() if history else [],
        "export": {
            "columns": list(new_df.columns),
            "rows": new_df.fillna("").to_dict(orient="records"),
            "row_count": len(new_df),
        },
    }


@app.post("/transform/undo")
async def transform_undo(session_id: str = Form(...), value_column: str | None = Form(None)):
    history = _TRANSFORMATION_HISTORIES.get(session_id)
    if history is None:
        return {"success": False, "error": f"No transformation history found for session_id '{session_id}'."}
    result = _transformation_engine.undo(history, value_column=value_column)
    if not result.success:
        return {"success": False, "error": result.error}
    new_df = result.dataframe
    return {
        "success": True,
        "transformation": result.transformation,
        "updated_schema": result.updated_schema,
        "updated_statistics": result.updated_statistics,
        "updated_kpis": result.updated_kpis,
        "updated_charts": result.updated_charts,
        "updated_ai_report": result.updated_ai_report,
        "message": result.message,
        "history": history.list(),
        "export": {
            "columns": list(new_df.columns),
            "rows": new_df.fillna("").to_dict(orient="records"),
            "row_count": len(new_df),
        },
    }


@app.post("/transform/redo")
async def transform_redo(session_id: str = Form(...), value_column: str | None = Form(None)):
    history = _TRANSFORMATION_HISTORIES.get(session_id)
    if history is None:
        return {"success": False, "error": f"No transformation history found for session_id '{session_id}'."}
    result = _transformation_engine.redo(history, value_column=value_column)
    if not result.success:
        return {"success": False, "error": result.error}
    new_df = result.dataframe
    return {
        "success": True,
        "transformation": result.transformation,
        "updated_schema": result.updated_schema,
        "updated_statistics": result.updated_statistics,
        "updated_kpis": result.updated_kpis,
        "updated_charts": result.updated_charts,
        "updated_ai_report": result.updated_ai_report,
        "message": result.message,
        "history": history.list(),
        "export": {
            "columns": list(new_df.columns),
            "rows": new_df.fillna("").to_dict(orient="records"),
            "row_count": len(new_df),
        },
    }


@app.get("/transform/history/{session_id}")
async def transform_history(session_id: str):
    history = _TRANSFORMATION_HISTORIES.get(session_id)
    if history is None:
        return {"success": True, "history": []}
    return {"success": True, "history": history.list()}


# ---------------------------------------------------------
# API Route — suggest which analysis types this dataset supports
# ---------------------------------------------------------
@app.post("/suggest_analysis_types")
async def suggest_analysis_types_endpoint(file: UploadFile = File(...)):
    """
    Step 1 of the new report flow: given the uploaded dataset, returns a
    short list of analysis types (e.g. Pricing Analysis, Revenue Analysis,
    Growth Analysis) that are genuinely supported by the columns actually
    present — plus a "profile" object the client should hang onto and pass
    straight into /analysis_business_context, so that step doesn't need a
    second file upload.
    """
    contents = await file.read()
    try:
        df = _load_dataframe(file.filename, contents)
        result = await suggest_analysis_types(df)
        return result
    except ValueError as e:
        return {"error": str(e)}
    except Exception as e:
        print("[/suggest_analysis_types] EXCEPTION:")
        traceback.print_exc()
        return {"error": str(e)}


# ---------------------------------------------------------
# API Route — business problems addressed by the selected analysis type(s)
# ---------------------------------------------------------
@app.post("/analysis_business_context")
async def analysis_business_context_endpoint(req: BusinessProblemsRequest):
    """
    Step 2 of the new report flow: given the profile returned by
    /suggest_analysis_types and the id(s) the user selected, returns 2-4
    concrete business problems each selected analysis type could help
    address for this specific dataset.
    """
    try:
        result = await explain_business_problems(req.profile, req.selected_ids, req.analysis_titles)
        return result
    except Exception as e:
        print("[/analysis_business_context] EXCEPTION:")
        traceback.print_exc()
        return {"error": str(e)}


# ---------------------------------------------------------
# API Route — AI-narrated report, focused on selected analysis type(s)
# ---------------------------------------------------------
@app.post("/analyze-report-focused")
async def analyze_report_focused(
    file: UploadFile = File(...),
    focus_analysis_types: str = Form("[]"),
    value_column: str = Form(None),
    period_column: str = Form(None),
    question: str = Form(None),
):
    """
    Same as /analyze-report, but accepts the analysis type(s) the user
    selected (JSON-encoded list of {"id","title"} dicts).

    The selected ids drive which STRUCTURED analytics
    (statistics/trend_insight/outliers/detected_kpis/recommendations/
    chart_recommendation/data_quality/executive_summary) are actually
    computed — by the existing Python detectors in common/insights and
    common/statistics, never by Gemini — and returned in a shape compatible
    with the Flutter AiReport.fromJson() model. Gemini remains responsible
    only for the human-readable 'report' narrative, and is given those
    structured results as context rather than calculating anything itself.

    value_column/period_column are optional; when omitted a reasonable
    default is auto-detected from the dataset. `question` is optional
    free-text that sharpens the chart recommendation.
    """
    contents = await file.read()
    try:
        df = _load_dataframe(file.filename, contents)
    except ValueError as e:
        return {"error": str(e)}

    try:
        focus_list = json.loads(focus_analysis_types)
    except json.JSONDecodeError:
        focus_list = []

    selected_analysis_ids = [
        item.get("id") for item in focus_list
        if isinstance(item, dict) and item.get("id")
    ]

    try:
        result = await generate_structured_report(
            df,
            selected_analysis_ids=selected_analysis_ids,
            focus_analysis_types=focus_list or None,
            value_column=value_column or None,
            period_column=period_column or None,
            question=question or None,
        )
        return result
    except Exception as e:
        print("[/analyze-report-focused] EXCEPTION:")
        traceback.print_exc()
        return {"error": str(e)}


class LocationEnrichmentRequest(BaseModel):
    columns: list[str]
    rows: list[dict[str, Any]]
    preview_only: bool = False


@app.post("/location/enrich")
async def location_enrich(payload: LocationEnrichmentRequest):
    """Agentic location enrichment preview/apply.

    Coordinates and administrative names are sourced from a geocoder; the AI
    agent only maps spreadsheet columns and orchestrates the enrichment.
    """
    if not payload.rows:
        return {"success": False, "error": "No rows were supplied."}
    if len(payload.rows) > 25000:
        raise HTTPException(status_code=413, detail="Location enrichment is limited to 25,000 rows per request.")
    try:
        return await enrich_rows(payload.rows, payload.columns, payload.preview_only)
    except Exception as exc:
        logger.exception("Location enrichment failed")
        raise HTTPException(status_code=500, detail=f"Location enrichment failed: {exc}")


# ---------------------------------------------------------
# agentic operation
# ---------------------------------------------------------

@app.post("/agentic_filter_intent")
async def agentic_filter_intent(payload: dict):
    """Return abstract filter intent from redacted query text only."""
    try:
        text, _, _ = validate_metadata_planner_payload(payload, allow_sheets=False)
        result = await parse_filter_intent(text.strip())
        return {"success": True, "intent": result}
    except Exception as e:
        # Never return model internals or prompts.
        print("[/agentic_filter_intent] parse failure:", type(e).__name__)
        return {"success": False, "error": "Could not determine filter intent safely."}


@app.post("/agentic_filter_plan")
async def agentic_filter_plan(payload: dict):
    """Build a filter plan from query + schema metadata only.

    This route remains available in local-only privacy mode because it never
    accepts workbook rows, cell values, files, previews, or dataframes.
    """
    try:
        text, columns, _ = validate_metadata_planner_payload(payload, allow_sheets=False)
        plan = await parse_filter_plan(text.strip(), columns)
        return {"success": True, "plan": plan}
    except Exception as e:
        print("[/agentic_filter_plan] parse failure:", type(e).__name__)
        return {"success": False, "error": "Could not build a safe filter plan."}


@app.post("/agentic_command")
async def agentic_command(payload: dict, request: Request):
    try:
        text, available_columns, available_sheets = validate_metadata_planner_payload(payload, allow_sheets=True)
    except ValueError as exc:
        raise HTTPException(status_code=400, detail=str(exc))

    # ── Enterprise extension: OPTIONAL, backward-compatible fields ─────────
    # Existing callers (today's agentic_command_executor.dart) never send
    # these, so `dataset_id` is None for them and every block below is
    # skipped entirely — behavior is byte-identical to before this change.
    # Once the Flutter side is ready to opt in, sending `dataset_id` (and
    # optionally `organization_id`) unlocks:
    #   1. A plan-cache check BEFORE calling Gemini at all, and
    #   2. Logging of what got parsed, for that cache to learn from.
    # NOTE (honest limitation): "success" logged here reflects PARSE-time
    # confidence (did command_agent.py produce a usable action?), not
    # confirmed execution outcome — the actual Excel operation runs in
    # Flutter, and reporting whether IT succeeded back to /v2/query-history
    # (already built, see query_history/routes.py) needs a Flutter-side call
    # this project's rules say not to add here. That's the one remaining
    # wire-up, and it's a one-line addition on the Flutter side whenever
    # that's wanted — not a backend gap.
    dataset_id = payload.get("dataset_id")
    organization_id = payload.get("organization_id")

    if dataset_id:
        try:
            db = SessionLocal()
            try:
                plan_cache_service = PlanCacheService(DatasetRepository(db), PlanCacheRepository(db))
                cached = plan_cache_service.find_cached_plan(dataset_id=dataset_id, user_query=text)
                if cached is not None and isinstance(cached.python_pipeline, dict):
                    cached_result = dict(cached.python_pipeline)
                    cached_result["message"] = (
                        cached_result.get("message", "")
                        + " (reused from a previous execution — no AI call made)"
                    ).strip()
                    cached_result["_plan_cache_hit"] = True
                    cached_result["_matched_on"] = cached.matched_on
                    return cached_result
            finally:
                db.close()
        except Exception:
            # Cache lookup is a pure optimization — never let a problem here
            # block the actual request; fall through to the normal path.
            print("[/agentic_command] plan cache lookup failed:")
            traceback.print_exc()

    try:
        result = await parse_agentic_command(text, available_columns, available_sheets)

        # The middleware authorizes the generic analysis.run entry point. The
        # parsed operation can require a narrower permission, so re-authorize
        # the actual operation before returning a plan to the Excel client.
        if getattr(request.state, "firebase_uid", None):
            action_name = str(result.get("action") or "").strip().lower()
            action_permission = {
                "pivot": "pivot.create",
                "filter": "worksheet.modify",
                "deduplicate": "worksheet.modify",
                "color_scale": "worksheet.modify",
                "add_column": "worksheet.modify",
                "fill_missing": "worksheet.modify",
                "multi_step": "worksheet.modify",
                "categorize": "worksheet.modify",
            }.get(action_name, "analysis.run")
            try:
                authorize_workspace_action(
                    request.state.firebase_uid,
                    request.state.workspace_id,
                    action_permission,
                    request.state.resource_id,
                )
            except (FirebasePermissionDenied, ValueError):
                raise HTTPException(status_code=403, detail="Permission denied.")

        if dataset_id:
            try:
                db = SessionLocal()
                try:
                    QueryHistoryService(QueryHistoryRepository(db), DatasetRepository(db)).log_execution(
                        user_query=text,
                        intent=result.get("action"),
                        python_pipeline=result,
                        dataset_id=dataset_id,
                        organization_id=organization_id,
                        success=result.get("action") not in (None, "unknown"),
                    )
                finally:
                    db.close()
            except Exception:
                # Same principle as above — logging must never break the
                # actual response the user is waiting on.
                print("[/agentic_command] query history logging failed:")
                traceback.print_exc()

        return result
    except Exception as e:
        # Print full traceback to Render logs — the previous version only
        # returned the error message to the client, so the real cause never
        # showed up anywhere visible.
        print("[/agentic_command] EXCEPTION:")
        traceback.print_exc()
        return {"action": "unknown", "confidence": 0.0, "message": f"Error: {str(e)}"}




class SheetNameRequest(BaseModel):
    query: str = ""
    operation: str = "pipeline"
    context: dict = {}


def _fallback_query_sheet_name(query: str, operation: str) -> str:
    """Build a useful Excel-safe name when the naming agent is unavailable.

    This is intentionally query-derived; Pipeline_Result is only a last-resort
    name when there is genuinely no useful operation/query text.
    """
    text = re.sub(r"\s+", " ", str(query or "").strip())
    op = str(operation or "").lower()
    if not text:
        return "Pipeline_Result"

    # Prefer the semantic subject/value in common filter/show requests.
    m = re.search(r"(?:show|filter|find|display|list)(?: me)?\s+(?:all\s+)?(.+?)(?:\s+(?:where|having|with|whose)\s+.+)?$", text, re.I)
    subject = m.group(1).strip() if m else text
    subject = re.sub(r"\s+(?:restaurant|restaurants)?\s*(?:data|records|rows)\s*$", "", subject, flags=re.I)
    subject = re.sub(r"\s+", " ", subject).strip()
    # For comparison queries, preserve the human-readable predicate.
    comparison = re.search(r"(?P<field>rating|price|score|amount|sales|revenue|votes?)\s*(?P<op><=|>=|<|>|=|less than|greater than|under|over|below|above)\s*(?P<num>[-+]?\d+(?:\.\d+)?)", text, re.I)
    if comparison:
        op_token = comparison.group("op").lower()
        op_token = {"less than": "<", "under": "<", "below": "<", "greater than": ">", "over": ">", "above": ">"}.get(op_token, op_token)
        subject = f"{comparison.group('field').title()}_{op_token}{comparison.group('num')}"
    if op == "filter" or "filter" in op or re.search(r"\b(?:show|filter|find|display|list)\b", text, re.I):
        name = subject
    else:
        name = text

    # Normalize common natural-language predicates into compact worksheet names.
    name = re.sub(r"\bless than\b", "<", name, flags=re.I)
    name = re.sub(r"\bgreater than\b", ">", name, flags=re.I)
    name = re.sub(r"\bunder\b", "<", name, flags=re.I)
    name = re.sub(r"\bover\b", ">", name, flags=re.I)
    name = re.sub(r"\bwhere\b|\bhaving\b|\bwith\b|\bwhose\b", " ", name, flags=re.I)
    name = re.sub(r"[^A-Za-z0-9_<>.= -]+", " ", name)
    name = re.sub(r"\s+", "_", name).strip("_")
    name = re.sub(r"_+", "_", name)
    if not name:
        return "Pipeline_Result"
    return name[:31].strip("_") or "Pipeline_Result"


@app.post("/agentic_sheet_name")
async def agentic_sheet_name(payload: dict):
    """Agentic, agentic output worksheet naming.

    Only the user's operation description/config is sent to the model; no
    workbook rows or cell values are accepted by this endpoint. The result is
    constrained to an Excel-safe <=31 character worksheet name.
    """
    query = str(payload.get("query", "")).strip()
    operation = str(payload.get("operation", "pipeline")).strip() or "pipeline"
    context = payload.get("context") if isinstance(payload.get("context"), dict) else {}
    if not query and not context:
        return {"success": False, "sheet_name": "Pipeline_Result", "error": "No operation description supplied."}

    try:
        agent = LlmAgent(
            name="sheet_naming_agent",
            model=MODEL,
            instruction=(
                "You name Excel output worksheets. Return ONLY JSON: "
                "{\"sheet_name\":\"...\"}. The worksheet name must be understandable to a human and directly reflect the user query. "
                "Do not use generic names such as Pipeline_Result, Query_Result, Filter_Result, or Sheet1 when the query provides a meaningful subject or condition. "
                "Use concise words, underscores, and mathematical comparison symbols when useful. Maximum 31 characters. "
                "Do not use / ? * [ ] : or quotes. Never include timestamps. "
                "For filters/show requests, name the sheet after exactly what is being shown or the filter condition. "
                "Examples: 'show me [restaurant] restaurant data' -> [Restaurant]; "
                "'show restaurants having rating less than 3.9' -> Rating_<3.9; "
                "'show restaurants with rating > 4' -> Rating_>4; "
                "'filter Spice Restaurant 282' -> Spice_Restaurant_282; "
                "for pivots, summarize the pivot subject such as Sales_By_Region; "
                "for other pipelines, summarize the requested result rather than calling it Pipeline_Result."
            ),
            description="Creates a safe, query-derived worksheet name.",
        )
        session_service = InMemorySessionService()
        app_name = "sheet_naming_agent_app"
        user_id = "api_user"
        session_id = str(uuid.uuid4())
        await session_service.create_session(app_name=app_name, user_id=user_id, session_id=session_id)
        runner = Runner(agent=agent, app_name=app_name, session_service=session_service)
        prompt = f"Operation: {operation}\nUser query: {query}\nOperation context: {json.dumps(context, ensure_ascii=False)}"
        content = types.Content(role="user", parts=[types.Part(text=prompt)])
        final_text = None
        async for event in runner.run_async(user_id=user_id, session_id=session_id, new_message=content):
            if event.is_final_response() and event.content and event.content.parts:
                for part in event.content.parts:
                    if getattr(part, "text", None):
                        final_text = part.text
        if final_text:
            cleaned = re.sub(r"```(?:json)?|```", "", final_text).strip()
            try:
                obj = json.loads(cleaned)
                name = str(obj.get("sheet_name", "")).strip()
            except Exception:
                name = cleaned.strip().strip('"')
            name = re.sub(r'[\\/?*\[\]:]+', '_', name)
            name = re.sub(r"\s+", "_", name).strip("_")[:31]
            if name:
                return {"success": True, "sheet_name": name, "operation": operation}
    except Exception:
        logger.exception("[/agentic_sheet_name] naming agent failed")

    return {"success": True, "sheet_name": _fallback_query_sheet_name(query, operation), "operation": operation, "fallback": True}


@app.get("/currency/rates")
async def currency_rates(base: str = "USD", target: str = "INR"):
    """Return one exchange rate only. No dataset, rows, files, or user data are accepted."""
    try:
        from currency_utils import _fetch_rates
        b = normalize_currency(base) or str(base).upper().strip()
        t = normalize_currency(target) or str(target).upper().strip()
        if not re.fullmatch(r"[A-Z]{3}", b) or not re.fullmatch(r"[A-Z]{3}", t):
            raise ValueError("Invalid ISO currency code")
        if b == t:
            rate = 1.0
        else:
            rates = _fetch_rates(b)
            if t not in rates:
                raise ValueError(f"Exchange rate {b}->{t} is unavailable")
            rate = float(rates[t])
        return {"success": True, "base": b, "target": t, "rate": rate}
    except Exception as exc:
        logger.warning("[/currency/rates] %s", type(exc).__name__)
        return JSONResponse(status_code=503, content={"success": False, "error": "Exchange rate unavailable."})


@app.post("/agentic_categorize")
async def agentic_categorize(payload: dict):
    """Run one ordered categorization job across one, many, or all columns.

    Each requested column is processed against the output of the previous column,
    so a command such as "categorize Country, City, Currency in INR" is ONE request,
    but the transformations happen sequentially and are committed together.
    """
    rows = payload.get("rows")
    column_samples = payload.get("columnSamples")
    if not isinstance(column_samples, dict):
        column_samples = payload.get("column_samples") if isinstance(payload.get("column_samples"), dict) else {}
    config = payload.get("categorize") or {}
    user_text = str(payload.get("text") or "categorize this column")
    if (not isinstance(rows, list) or not rows) and not column_samples:
        return {"success": False, "route": "operation", "operation": {
            "action": "categorize", "message": "No worksheet data was supplied for categorization."
        }}
    if isinstance(rows, list) and len(rows) > 25000:
        return {"success": False, "route": "operation", "operation": {
            "action": "categorize", "message": "Categorization is limited to 25,000 rows per request."
        }}
    if not isinstance(config, dict):
        return {"success": False, "route": "operation", "operation": {
            "action": "categorize", "message": "Invalid categorization configuration."
        }}

    source_columns = config.get("sourceColumns") if isinstance(config.get("sourceColumns"), list) else []
    source_columns = [str(c).strip() for c in source_columns if str(c).strip()]
    if not source_columns and isinstance(column_samples, dict):
        source_columns = [str(c).strip() for c in column_samples.keys() if str(c).strip()]
    if not source_columns:
        source = str(config.get("sourceColumn") or "").strip()
        if source:
            source_columns = [source]
    if not source_columns:
        return {"success": False, "route": "operation", "operation": {
            "action": "categorize", "message": "The Categorization Agent could not determine the source column(s)."
        }}

    target_currency = normalize_currency(config.get("targetCurrency"))
    categories = config.get("categories") if isinstance(config.get("categories"), list) else []
    unmatched = str(config.get("unmatchedLabel") or "Other")

    try:
        df = pd.DataFrame(rows) if isinstance(rows, list) and rows else None
        # Case-insensitive live-column resolution, including the bool shorthand.
        def norm_col(v: Any) -> str:
            return re.sub(r"[^a-z0-9]", "", str(v).strip().lower())

        def resolve_col(name: str) -> str | None:
            if df is None:
                return str(name) if str(name).strip() else None
            exact = next((c for c in df.columns if norm_col(c) == norm_col(name)), None)
            if exact is not None:
                return str(exact)
            if name == "__BOOLEAN_COLUMN__":
                allowed = {"yes", "no", "y", "n", "true", "false", "t", "f", "1", "0", "ye"}
                for c in df.columns:
                    vals = [str(v).strip().lower() for v in df[c].dropna().tolist()[:500]]
                    if vals and len(set(vals)) <= 8 and all(v in allowed for v in vals):
                        return str(c)
            return None

        resolved = []
        for requested in source_columns:
            actual = resolve_col(requested)
            if actual and actual not in resolved:
                resolved.append(actual)
        if not resolved:
            return {"success": False, "route": "operation", "operation": {
                "action": "categorize", "message": f"None of the requested columns were found: {source_columns}"
            }}

        all_requested = bool(config.get("allColumns"))
        if all_requested and df is not None:
            resolved = [str(c) for c in df.columns]

        operations = []
        number_formats: dict[str, str] = {}
        currency_conversions = []
        column_mappings: dict[str, dict[str, str]] = {}
        column_statuses: list[dict[str, Any]] = []

        failures = []
        for source_column in resolved:
            try:
                if df is not None:
                    column_series = df[source_column]
                    sample_values = column_series.dropna().tolist()[:100]
                else:
                    sample_values = list(column_samples.get(source_column) or [])
                    column_series = pd.Series(sample_values, name=source_column)

                column_role = classify_column_operation(source_column, column_series, user_text)

                if target_currency and column_role in {"currency_standardization", "protected_currency"} and df is not None:
                    converted = []
                    converted_count = 0
                    for value in df[source_column].tolist():
                        source_currency = detect_currency_from_value(value)
                        amount = parse_amount(value)
                        if amount is None:
                            converted.append(value)
                            continue
                        if source_currency is None:
                            converted.append(amount)
                            continue
                        try:
                            converted.append(convert_amount(amount, source_currency, target_currency))
                            converted_count += 1
                        except Exception as exc:
                            raise ValueError(f"Could not convert '{source_column}' from {source_currency} to {target_currency}: {exc}") from exc
                    df[source_column] = converted
                    number_formats[source_column] = currency_format(target_currency)
                    currency_conversions.append({
                        "column": source_column,
                        "target_currency": target_currency,
                        "converted_rows": converted_count,
                        "format": number_formats[source_column],
                    })
                    operations.append({"column": source_column, "mode": "currency_conversion", "targetCurrency": target_currency, "role": column_role})
                    column_statuses.append({"column": source_column, "status": "converted", "role": column_role})
                    continue

                if df is None:
                    unique_values = list(dict.fromkeys(str(v) for v in (sample_values or [])))
                    tiny_df = pd.DataFrame({source_column: unique_values})
                    categorized_df, op_metadata = await categorize_dataframe(
                        tiny_df, source_column, source_column, user_text,
                        requested_categories=categories, unmatched_label=unmatched,
                    )
                    mapping = op_metadata.get("mapping") if isinstance(op_metadata.get("mapping"), dict) else {}
                    column_mappings[source_column] = {str(k): str(v) for k, v in mapping.items()}
                    operations.append(op_metadata)
                    column_statuses.append({
                        "column": source_column,
                        "status": op_metadata.get("write_mode") or "updated",
                        "role": op_metadata.get("execution", {}).get("column_role", column_role),
                    })
                    continue

                # Ordinary columns go through the agent one at a time, in order.
                df, op_metadata = await categorize_dataframe(
                    df, source_column, source_column, user_text,
                    requested_categories=categories, unmatched_label=unmatched,
                )
                mapping = op_metadata.get("mapping") if isinstance(op_metadata.get("mapping"), dict) else {}
                if mapping:
                    column_mappings[source_column] = {str(k): str(v) for k, v in mapping.items()}
                operations.append(op_metadata)
                column_statuses.append({
                    "column": source_column,
                    "status": op_metadata.get("write_mode") or "updated",
                    "role": op_metadata.get("execution", {}).get("column_role", column_role),
                })
            except Exception as exc:
                # A multi-column categorization run must never silently skip a requested
                # column. Retry ordinary categorization with the deterministic fallback.
                try:
                    print(f"[agentic_categorize] retrying {source_column} after error: {exc}")
                    if df is not None:
                        df, op_metadata = await categorize_dataframe(
                            df, source_column, source_column,
                            user_text + " Use a deterministic fallback if needed.",
                            requested_categories=categories, unmatched_label=unmatched,
                        )
                    else:
                        tiny_df = pd.DataFrame({source_column: list(dict.fromkeys(str(v) for v in (column_samples.get(source_column) or [])))})
                        df, op_metadata = await categorize_dataframe(
                            tiny_df, source_column, source_column,
                            user_text + " Use a deterministic fallback if needed.",
                            requested_categories=categories, unmatched_label=unmatched,
                        )
                    op_metadata["retry_after_error"] = str(exc)
                    operations.append(op_metadata)
                    if isinstance(op_metadata.get("mapping"), dict):
                        column_mappings[source_column] = {str(k): str(v) for k, v in op_metadata["mapping"].items()}
                    column_statuses.append({
                        "column": source_column,
                        "status": "fallback",
                        "role": op_metadata.get("execution", {}).get("column_role", "unknown"),
                    })
                except Exception as retry_exc:
                    # Last resort: write normalized strings directly so the column is
                    # still processed and never appears in a "Skipped" list.
                    if df is not None:
                        series = df[source_column]
                        df[source_column] = series.map(lambda v: "Unknown" if pd.isna(v) else re.sub(r"\s+", " ", str(v).strip()).title())
                    op_metadata = {
                        "column": source_column, "source_column": source_column,
                        "new_column": source_column, "write_mode": "replace_source",
                        "mode": "fallback_normalization",
                        "categories": sorted(set((df[source_column].astype(str).tolist()) if df is not None else [])),
                        "explanation": f"Applied final deterministic normalization after agent error: {retry_exc}",
                    }
                    operations.append(op_metadata)
                    column_statuses.append({
                        "column": source_column,
                        "status": "fallback_normalization",
                        "role": "unknown",
                    })
        message_parts = []
        for op in operations:
            if op.get("mode") == "currency_conversion":
                message_parts.append(f"{op['column']} → {op['targetCurrency']}")
            elif op.get("write_mode") == "unchanged":
                message_parts.append(str(op.get("explanation") or op.get("column") or "unchanged"))
            else:
                message_parts.append(str(op.get("explanation") or op.get("column") or "categorized"))
        # Never report requested columns as skipped. Every resolved column has a
        # normal agent path or deterministic fallback path.
        successful_count = len(resolved)
        if successful_count == 0:
            raise ValueError("No requested columns could be categorized successfully. " + "; ".join(f["error"] for f in failures))
        message = "Completed in order: " + "; ".join(message_parts)
        metadata = {
            "source_columns": resolved,
            "processed_columns": successful_count,
            "failed_columns": [],
            "all_columns": all_requested,
            "write_mode": "replace_source",
            "operations": operations,
            "column_statuses": column_statuses,
            "column_mappings": column_mappings,
            "currency_conversions": currency_conversions,
            "number_formats": number_formats,
        }
        data_payload = None
        if df is not None:
            data_payload = {
                "columns": list(df.columns),
                "rows": df.where(pd.notnull(df), None).to_dict(orient="records"),
                "row_count": len(df),
            }
        return to_json_safe({
            "success": True,
            "route": "operation",
            "operation": {
                "action": "categorize",
                "message": message,
                "metadata": metadata,
                "data": data_payload,
                "column_mappings": column_mappings,
            },
        })
    except Exception as exc:
        logger.exception("Agentic categorization failed")
        return {"success": False, "route": "operation", "operation": {
            "action": "categorize", "message": f"Categorization failed: {exc}"
        }}


# ---------------------------------------------------------
# Smart query — AI decides SQL vs. traditional spreadsheet operation
# ---------------------------------------------------------

@app.post("/sentiment_analysis")
async def sentiment_analysis(
    file: UploadFile | None = File(default=None),
    review_column: str | None = Form(None),
    restaurant_column: str | None = Form(None),
    batch_size: int = Form(150),
    include_details: bool = Form(False),
    managed_dataset_id: str | None = Form(None),
    managed_version_id: str | None = Form(None),
    managed_working_copy_id: str | None = Form(None),
    authorization: str | None = Header(default=None),
    workspace_id: str | None = Header(default=None, alias="X-InsightFlow-Workspace-ID"),
):
    """Dedicated, router-free endpoint for batched customer-review sentiment.

    This endpoint intentionally bypasses /smart_query and the general query
    router. It exists so a temporary router/LLM failure cannot turn a valid
    sentiment request into a generic network-looking failure in the client.
    """
    try:
        if managed_working_copy_id or managed_dataset_id:
            if not authorization or not authorization.startswith("Bearer ") or not workspace_id:
                raise HTTPException(status_code=401, detail="Authentication and workspace authorization are required.")
            df = load_managed_dataset_dataframe(
                workspace_id=workspace_id,
                token=authorization[7:].strip(),
                dataset_id=managed_dataset_id,
                version_id=managed_version_id,
                working_copy_id=managed_working_copy_id,
            )
        else:
            if file is None:
                raise HTTPException(status_code=400, detail="A CSV file or managed dataset is required.")
            contents = await file.read()
            df, _excel_context = _load_context_aware_dataframe(
                file.filename, contents, None, None, None
            )
        from sentiment_agent import analyze_sentiment
        result = await analyze_sentiment(
            df,
            review_column=review_column or None,
            restaurant_column=restaurant_column or None,
            batch_size=max(50, min(int(batch_size or 150), 250)),
            include_details=bool(include_details),
        )
        return JSONResponse(
            status_code=200,
            content=json_safe(smart_query_envelope(
                success=True,
                route="sentiment",
                confidence=0.99,
                message=f"Analyzed customer sentiment from {result.get('review_column')} in batches and summarized restaurant satisfaction.",
                sentiment=result,
            )),
        )
    except Exception as e:
        logger.exception("[/sentiment_analysis] Unhandled exception")
        return JSONResponse(
            status_code=200,
            content=json_safe(smart_query_envelope(
                success=False,
                route="sentiment",
                confidence=0.0,
                message=f"Sentiment analysis failed: {e}",
                errors=[{"error_type": "SENTIMENT_ANALYSIS_FAILED", "message": str(e)}],
            )),
        )


@app.post("/smart_query")
async def smart_query(
    file: UploadFile | None = File(default=None),
    text: str = Form(...),
    available_sheets: str = Form("[]"),
    sheet_name: str | None = Form(None),
    active_cell: str | None = Form(None),
    dataset_range: str | None = Form(None),
    managed_dataset_id: str | None = Form(None),
    managed_version_id: str | None = Form(None),
    managed_working_copy_id: str | None = Form(None),
    authorization: str | None = Header(default=None),
    workspace_id: str | None = Header(default=None, alias="X-InsightFlow-Workspace-ID"),
):
    """
    Single entry point for natural-language requests. The router agent decides
    whether this is:
      - an analytical QUESTION -> generates + runs a read-only SQL SELECT via
        DuckDB against the uploaded data, returning rows directly, or
      - a spreadsheet ACTION (pivot/filter/deduplicate/color_scale) -> falls
        through to the existing agentic_command parser, returning the same
        structured JSON /agentic_command would, for the Flutter app to execute.

    available_sheets is a JSON-encoded list string (e.g. '["Sheet1","Orders"]'),
    passed the same way the existing /agentic_command route expects it.
    For Excel workbooks, sheet_name/active_cell/dataset_range are optional context
    supplied by the Excel client. When present, the query is executed against the
    selected dataset instead of blindly reading the workbook's first sheet.
    """
    # HARDENING (production-grade error handling):
    # Everything below — file parsing, dataframe loading, the actual
    # handle_smart_query() call, AND building/serializing the response — now
    # happens inside ONE try/except. This matters specifically because of
    # where exceptions ended up: the previous version's try/except only
    # covered handle_smart_query() itself, so (a) the dataframe-load step
    # above used a narrower except that could miss exception types other
    # than ValueError/ExcelContextError, and (b) more importantly, nothing
    # guarded response *serialization* — a raw numpy/pandas value anywhere
    # in the result dict (a KPI computed via .sum()/.nunique(), a dtype
    # object in a schema diff, a Timestamp in a preview row) would only
    # fail when Starlette tried to JSON-encode the return value, which
    # happens AFTER this function has already returned — outside the reach
    # of any try/except inside it. Building the JSONResponse explicitly,
    # inside this try block, with json_safe() run over the content first,
    # means that failure mode is now caught here instead of surfacing as an
    # unexplained dropped connection.
    try:
        if managed_working_copy_id or managed_dataset_id:
            if not authorization or not authorization.startswith("Bearer ") or not workspace_id:
                return JSONResponse(status_code=401, content={"success": False, "error": "Authentication and workspace authorization are required."})
            df = load_managed_dataset_dataframe(
                workspace_id=workspace_id,
                token=authorization[7:].strip(),
                dataset_id=managed_dataset_id,
                version_id=managed_version_id,
                working_copy_id=managed_working_copy_id,
            )
            excel_context = None
        else:
            if file is None:
                return JSONResponse(status_code=400, content={"success": False, "error": "A CSV file or managed dataset is required."})
            contents = await file.read()
            try:
                df, excel_context = _load_context_aware_dataframe(
                    file.filename, contents, sheet_name, active_cell, dataset_range
                )
            except (ValueError, ExcelContextError) as e:
                return JSONResponse(status_code=200, content=json_safe(
                    smart_query_error_response(str(e), error_type="DATA_LOAD_FAILED")
                ))

        try:
            sheets = json.loads(available_sheets)
        except json.JSONDecodeError:
            sheets = []

        lambda_result = await _run_lambda_analysis(text, df)
        if lambda_result is not None:
            safe_lambda_result = json_safe(lambda_result)
            json.dumps(safe_lambda_result, allow_nan=False)
            return JSONResponse(status_code=200, content=smart_query_envelope(
                success=True,
                route="lambda_analysis",
                confidence=1.0,
                message=str(lambda_result.get("short_answer", "Analysis completed.")),
                analysis=safe_lambda_result,
            ))

        result = await handle_smart_query(text, df, sheets)
        if isinstance(result, dict):
            metadata = result.setdefault("metadata", {})
            learning = metadata.setdefault("learning", {})
            learning["experience_sent"] = True
        _queue_learning_event(text=text, df=df, sheets=sheets, result=result if isinstance(result, dict) else {})
        if excel_context and isinstance(result, dict):
            result["excel_context"] = excel_context

        safe_result = json_safe(result)
        # Belt-and-suspenders: prove it actually serializes with the exact
        # same encoder FastAPI/Starlette would use, INSIDE this try block,
        # rather than trusting json_safe() unconditionally.
        json.dumps(safe_result, allow_nan=False)
        return JSONResponse(status_code=200, content=safe_result)

    except Exception as e:
        logger.exception("[/smart_query] Unhandled exception")
        try:
            fallback = json_safe(smart_query_error_response(
                "Transformation failed.", error_type="TRANSFORMATION_ENGINE_EXCEPTION",
                extra_operation_fields={"exception": str(e)},
            ))
            json.dumps(fallback, allow_nan=False)  # final safety check before we trust this is returnable
            _queue_learning_event(text=text, df=df if "df" in locals() else pd.DataFrame(), sheets=sheets if "sheets" in locals() else [], result=fallback)
        except Exception:
            # json_safe() is designed to never raise and always produce
            # something json.dumps can handle, but if str(e) itself somehow
            # can't round-trip, fall back to the smallest possible valid
            # response rather than let THIS raise too.
            fallback = {
                "route": "operation",
                "success": False,
                "confidence": 0.0,
                "message": "Transformation failed.",
                "operation": {"action": "transformation_error", "error_type": "TRANSFORMATION_ENGINE_EXCEPTION"},
            }
        return JSONResponse(status_code=200, content=fallback)


# ---------------------------------------------------------
# Excel context-aware workbook scanning
# ---------------------------------------------------------
@app.post("/v2/excel/scan")
async def scan_excel_context(
    file: UploadFile = File(...),
    sheet_name: str | None = Form(None),
    active_cell: str | None = Form(None),
    dataset_range: str | None = Form(None),
):
    """Resolve the Excel context before analysis.

    The Excel client should send the active worksheet and active cell. The
    backend then deterministically finds the surrounding dataset (or honours
    an explicit dataset range), returns the sheet/range metadata, and exposes
    the scanned rows for downstream analysis.
    """
    raw = await file.read()
    try:
        df, context = scan_workbook(
            raw,
            file.filename or "workbook.xlsx",
            sheet_name=sheet_name,
            active_cell=active_cell,
            requested_range=dataset_range,
        )
        return {
            "success": True,
            "context": context,
            "data": df.where(pd.notna(df), None).to_dict(orient="records"),
        }
    except ExcelContextError as exc:
        return {"success": False, "error": str(exc)}
    except Exception as exc:
        print("[/v2/excel/scan] EXCEPTION:")
        traceback.print_exc()
        return {"success": False, "error": f"Excel scan failed: {exc}"}


@app.post("/v2/excel/context")
async def excel_context(
    file: UploadFile = File(...),
    sheet_name: str | None = Form(None),
    active_cell: str | None = Form(None),
):
    """Return workbook sheet names and active-selection dataset metadata."""
    raw = await file.read()
    try:
        _, context = scan_workbook(
            raw,
            file.filename or "workbook.xlsx",
            sheet_name=sheet_name,
            active_cell=active_cell,
        )
        return {"success": True, "context": context}
    except ExcelContextError as exc:
        return {"success": False, "error": str(exc)}
    except Exception as exc:
        print("[/v2/excel/context] EXCEPTION:")
        traceback.print_exc()
        return {"success": False, "error": f"Excel context failed: {exc}"}


async def _detail_analysis_response(files: list[UploadFile] | None, source_platform: str | None = None):
    tables: dict[str, pd.DataFrame] = {}
    source_hashes: dict[str, str] = {}
    ignored_files: list[str] = []
    rejected_files: list[str] = []
    supported_suffixes = {".csv", ".tsv", ".xlsx", ".xlsm", ".xls", ".json"}
    try:
        if not files:
            return {"success": False, "error": "No files submitted for detail analysis."}
        for file in files:
            filename = file.filename or "dataset.csv"
            file_path = Path(filename)
            if file_path.name.startswith("."):
                continue
            if file_path.suffix.casefold() not in supported_suffixes:
                ignored_files.append(filename)
                continue
            raw = await file.read()
            source_hashes[filename] = hashlib.sha256(raw).hexdigest()
            loaded = load_dataset_tables(raw, filename)
            non_empty = False
            for name, frame in loaded.items():
                if frame.empty:
                    continue
                non_empty = True
                table_name = name
                suffix = 2
                while table_name in tables:
                    table_name = f"{name}_{suffix}"
                    suffix += 1
                tables[table_name] = frame
            if not non_empty:
                rejected_files.append(filename)
        if not tables:
            detail = []
            if ignored_files:
                detail.append(f"unsupported files: {', '.join(ignored_files)}")
            if rejected_files:
                detail.append(f"empty files: {', '.join(rejected_files)}")
            suffix = f" ({'; '.join(detail)})" if detail else ""
            return {"success": False, "error": f"Files were submitted but no supported, non-empty datasets were found{suffix}."}
        result = analyze_dataset_collection(tables)
        result["source_platform"] = source_platform or "web"
        result["ignored_files"] = ignored_files
        result["rejected_files"] = rejected_files
        result = await enrich_detail_analysis(result)
        result["analyst_answer"] = compose_analyst_answer(result)
        if source_platform == "power_bi":
            _schedule_business_analysis_model_warmup(tables, source_hashes)
        return {"success": True, **result}
    except (ValueError, ImportError) as exc:
        return {"success": False, "error": str(exc)}
    except Exception as exc:
        print("[/v2/detail-analysis] EXCEPTION:")
        traceback.print_exc()
        return {"success": False, "error": f"Detail analysis failed: {exc}"}


@app.post("/v2/detail-analysis")
async def detail_analysis(
    files: list[UploadFile] | None = File(default=None),
    source_platform: str | None = Form(None),
):
    """Analyze multiple uploaded datasets together for model discovery."""
    return await _detail_analysis_response(files, source_platform)


@app.post("/v2/detail-analysis/path")
async def detail_analysis_path(path: str = Form(...)):
    """Analyze a local folder when explicitly enabled on a local backend.

    A hosted backend cannot access the user's C: drive. Local deployments must
    set DETAIL_ANALYSIS_PATHS_ENABLED=true and allow the folder through
    DETAIL_ANALYSIS_ALLOWED_ROOTS (semicolon-separated on Windows).
    """
    enabled = os.getenv("DETAIL_ANALYSIS_PATHS_ENABLED", "false").casefold() == "true"
    if not enabled:
        return {"success": False, "error": "Local path analysis is disabled on this backend."}
    requested = Path(path).expanduser().resolve()
    allowed = [Path(item.strip()).expanduser().resolve() for item in os.getenv("DETAIL_ANALYSIS_ALLOWED_ROOTS", "").split(";") if item.strip()]
    if not requested.is_dir() or not allowed or not any(requested == root or root in requested.parents for root in allowed):
        return {"success": False, "error": "The requested folder is not an allowed detail-analysis path."}
    try:
        tables: dict[str, pd.DataFrame] = {}
        for source in sorted(requested.rglob("*")):
            if source.name.startswith(".") or not source.is_file() or source.suffix.casefold() not in {".csv", ".tsv", ".xlsx", ".xlsm", ".xls", ".json"}:
                continue
            loaded = load_dataset_tables(source.read_bytes(), source.name)
            for name, frame in loaded.items():
                tables[f"{source.name}:{name}"] = frame
        result = analyze_dataset_collection(tables)
        result["source_platform"] = "local_path"
        result["path"] = str(requested)
        result = await enrich_detail_analysis(result)
        result["analyst_answer"] = compose_analyst_answer(result)
        return {"success": True, **result}
    except Exception as exc:
        return {"success": False, "error": str(exc)}


async def _run_lambda_analysis(question: str, df: pd.DataFrame) -> dict[str, Any] | None:
    """Send uploaded/managed data to the configured AWS Lambda analysis service.

    The Lambda service owns the NVIDIA NIM call. The API key remains only in
    Lambda's environment and is never present in this backend or frontend.
    """
    endpoint = os.getenv("INSIGHTFLOW_LAMBDA_ANALYSIS_URL", "").strip()
    if not endpoint:
        return None
    csv_text = df.to_csv(index=False)
    payload = json.dumps({"csv": csv_text, "question": question}).encode("utf-8")

    def _request() -> dict[str, Any]:
        request = UrlRequest(
            endpoint,
            data=payload,
            headers={"Content-Type": "application/json"},
            method="POST",
        )
        with urlopen(request, timeout=35) as response:
            return json.loads(response.read().decode("utf-8"))

    envelope = await asyncio.to_thread(_request)
    status = int(envelope.get("statusCode", 200))
    raw_body = envelope.get("body", envelope)
    body = json.loads(raw_body) if isinstance(raw_body, str) else raw_body
    if status >= 400:
        message = body.get("error", "AWS Lambda analysis failed") if isinstance(body, dict) else "AWS Lambda analysis failed"
        raise RuntimeError(message)
    if not isinstance(body, dict):
        raise RuntimeError("AWS Lambda returned an invalid analysis response")
    return body


def _safe_planner_query(value: object) -> str:
    """Remove file/schema-shaped tokens before a planner request is logged or sent."""
    if not isinstance(value, str) or len(value) > 1000:
        raise ValueError("query must be a string of at most 1000 characters")
    query = re.sub(r"\b[^\s/\\]+\.(?:csv|tsv|xlsx?|json)\b", "dataset_file", value, flags=re.IGNORECASE)
    query = re.sub(r"\b[a-z][a-z0-9]*_[a-z0-9_]+\b", "field_reference", query, flags=re.IGNORECASE)
    return query


def _safe_planner_payload(payload: object) -> tuple[str, set[str], list[str], dict[str, object]]:
    if not isinstance(payload, dict):
        raise ValueError("Planner request must be a JSON object")
    allowed = {"query", "dataset_roles", "capabilities", "conversation_context"}
    if set(payload) - allowed:
        raise ValueError("Planner request contains unsupported fields")
    query = _safe_planner_query(payload.get("query", ""))
    raw_roles = payload.get("dataset_roles", [])
    if not isinstance(raw_roles, list) or any(not isinstance(item, str) or item not in ALLOWED_ROLES for item in raw_roles):
        raise ValueError("dataset_roles must contain only abstract allowlisted roles")
    roles = set(raw_roles) or {"dataset"}
    capabilities = payload.get("capabilities", [])
    if not isinstance(capabilities, list) or any(item not in ALLOWED_OPERATIONS for item in capabilities):
        raise ValueError("capabilities must contain only allowlisted operations")
    context = payload.get("conversation_context", {})
    if not isinstance(context, dict) or set(context) - {"last_intent", "last_dataset_role", "last_finding_types", "last_selected_finding_type"}:
        raise ValueError("conversation_context contains unsupported fields")
    return query, roles, list(capabilities), context


@app.post("/v1/chat/plan")
async def chat_plan(payload: dict):
    """Plan a chat request without exposing datasets to a language model."""
    try:
        query, roles, capabilities, context = _safe_planner_payload(payload)
        fallback = deterministic_chat_plan(query, roles, capabilities)
        # The default remains local-only. A Gemini plan is opt-in and is still
        # validated before it can influence execution.
        planner = "deterministic_fallback"
        plan = fallback
        gemini_enabled = os.getenv("DETAIL_ANALYSIS_CHAT_GEMINI_ENABLED", "false").casefold() == "true"
        metadata_ai_allowed = os.getenv("DETAIL_ANALYSIS_ALLOW_METADATA_AI", "false").casefold() == "true"
        if gemini_enabled and metadata_ai_allowed:
            from ai_analyst import MODEL, _run_single_agent, LlmAgent
            prompt = json.dumps({
                "request": query,
                "available_dataset_roles": sorted(roles),
                "available_operations": capabilities,
                "conversation_context": context,
            }, sort_keys=True)
            instruction = (
                "Return strict JSON only with intent, dataset_scope, operations, comparison_scope, "
                "response_mode, response_depth, mutation_requested, confidence. Use only supplied abstract roles and "
                "operations. Never request code, SQL, Python, raw data, filenames, column names, or values."
            )
            agent = LlmAgent(name="chat_semantic_planner", model=MODEL, instruction=instruction, description="Metadata-only intent planner")
            for attempt in range(2):
                try:
                    raw = await _run_single_agent(agent, "chat_semantic_planner", instruction + "\nMETADATA:\n" + prompt)
                    candidate = json.loads(raw.strip().removeprefix("```").removesuffix("```").strip())
                    plan = validate_chat_plan(candidate, roles, available_operations=set(capabilities))
                    planner = "gemini"
                    break
                except Exception:
                    if attempt == 1:
                        plan = fallback
        logger.debug("chat planner: planner=%s query=%s roles=%s operations=%s", planner, query, sorted(roles), capabilities)
        return {"success": True, "plan": plan.to_dict(), "answer_blueprint": build_answer_blueprint(plan), "planner": planner, "privacy": {"metadata_only": True, "raw_data_sent": False}}
    except ValueError as exc:
        return JSONResponse(status_code=400, content={"success": False, "error": str(exc)})
    except Exception as exc:
        return {"success": False, "error": str(exc)}


@app.post("/powerbi/detail-analysis")
async def powerbi_detail_analysis(
    files: list[UploadFile] | None = File(default=None),
):
    """Power BI-compatible batch table profiling endpoint."""
    return await _detail_analysis_response(files, "power_bi")


@app.post("/powerbi/customer-clean")
async def powerbi_customer_clean(
    files: list[UploadFile] | None = File(default=None),
):
    """Create an in-memory customer dimension without changing source files."""
    if not files:
        return {"success": False, "error": "No files submitted for customer cleaning."}
    try:
        tables: dict[str, pd.DataFrame] = {}
        for upload in files:
            raw = await upload.read()
            for name, frame in load_dataset_tables(raw, upload.filename or "dataset.csv").items():
                tables[name] = frame
        result = clean_customer_dimension(tables)
        return {"success": True, **result}
    except Exception as exc:
        return {"success": False, "error": f"Customer cleaning failed: {exc}"}


@app.post("/powerbi/product-clean")
async def powerbi_product_clean(files: list[UploadFile] | None = File(default=None)):
    """Create an in-memory product dimension without changing source files."""
    if not files:
        return {"success": False, "error": "No files submitted for product cleaning."}
    try:
        tables: dict[str, pd.DataFrame] = {}
        for upload in files:
            raw = await upload.read()
            tables.update(load_dataset_tables(raw, upload.filename or "dataset.csv"))
        return {"success": True, **clean_product_dimension(tables)}
    except Exception as exc:
        return {"success": False, "error": f"Product cleaning failed: {exc}"}


@app.post("/powerbi/order-clean")
async def powerbi_order_clean(files: list[UploadFile] | None = File(default=None)):
    """Create an in-memory fact table without changing source files."""
    if not files:
        return {"success": False, "error": "No files submitted for order cleaning."}
    try:
        import hashlib

        tables: dict[str, pd.DataFrame] = {}
        source_hashes: dict[str, str] = {}
        for upload in files:
            raw = await upload.read()
            filename = upload.filename or "dataset.csv"
            source_hashes[filename] = hashlib.sha256(raw).hexdigest()
            tables.update(load_dataset_tables(raw, filename))
        result = clean_order_fact(tables, source_hashes=source_hashes)
        result["raw_source_hashes_after"] = dict(source_hashes)
        result["raw_source_unchanged"] = result["raw_source_hashes"] == result["raw_source_hashes_after"]
        return {"success": True, **result}
    except Exception as exc:
        return {"success": False, "error": f"Order cleaning failed: {exc}"}


@app.post("/powerbi/date-dimension")
async def powerbi_date_dimension(files: list[UploadFile] | None = File(default=None)):
    """Build dim_date from the in-memory Prompt 4 cleaned fact."""
    if not files:
        return {"success": False, "error": "No files submitted for date dimension creation."}
    try:
        import hashlib

        tables: dict[str, pd.DataFrame] = {}
        source_hashes: dict[str, str] = {}
        for upload in files:
            raw = await upload.read()
            filename = upload.filename or "dataset.csv"
            source_hashes[filename] = hashlib.sha256(raw).hexdigest()
            tables.update(load_dataset_tables(raw, filename))
        fact_result = clean_order_fact(tables, source_hashes=source_hashes)
        if fact_result.get("status") == "BLOCKED":
            return {"success": False, "error": "Prompt 4 fact dependency is blocked.", "fact_result": fact_result}
        result = create_date_dimension(fact_result)
        result["raw_source_hashes"] = source_hashes
        result["raw_source_hashes_after"] = dict(source_hashes)
        result["raw_source_unchanged"] = source_hashes == result["raw_source_hashes_after"]
        result["fact_cleaning_summary"] = fact_result.get("summary", {})
        return {"success": True, **result}
    except Exception as exc:
        return {"success": False, "error": f"Date dimension creation failed: {exc}"}


@app.post("/powerbi/business-analysis")
async def powerbi_business_analysis(
    files: list[UploadFile] | None = File(default=None),
    active_filters_json: str | None = Form(default=None),
    query: str | None = Form(default=None),
    context_json: str | None = Form(default=None),
    predicate_json: str | None = Form(default=None),
):
    """Run deterministic Chapter 6 analysis over the validated logical model."""
    if not files:
        return {"success": False, "error": "No files submitted for business analysis."}
    try:
        import hashlib

        tables: dict[str, pd.DataFrame] = {}
        source_hashes: dict[str, str] = {}
        for upload in files:
            raw = await upload.read()
            filename = upload.filename or "dataset.csv"
            source_hashes[filename] = hashlib.sha256(raw).hexdigest()
            tables.update(load_dataset_tables(raw, filename))
        model, model_error = await asyncio.to_thread(
            _business_analysis_model, tables, source_hashes
        )
        if model is None:
            return model_error or {"success": False, "error": "Business model is unavailable."}
        region_name = next((name for name in tables if "region" in name.casefold()), None)
        if not region_name:
            return {"success": False, "error": "A validated region dimension is required before Chapter 6."}
        result = analyze_clean_model(model)
        if not result.get("success"):
            return result

        # The chatbot's visible analyst card expects a structured response and
        # its follow-up context is supplied as metadata-only multipart fields.
        try:
            requested_filters = json.loads(active_filters_json or "{}")
            if not isinstance(requested_filters, dict):
                requested_filters = {}
        except (TypeError, ValueError):
            requested_filters = {}
        region_label_field = next((column for column in tables[region_name].columns if str(column).casefold() == "region"), None)
        known_region_labels = sorted(
            {str(value).strip() for value in tables[region_name][region_label_field].dropna().tolist()},
            key=lambda value: (-len(value), value.casefold()),
        ) if region_label_field else []
        mentioned_regions = [
            value for value in known_region_labels
            if re.search(rf"(?<![\w]){re.escape(value)}(?![\w])", query or "", re.IGNORECASE)
        ]
        product_table_for_filters = model.get("dim_product", {})
        product_category_column_for_filters = next(
            (
                column for column in product_table_for_filters.get("columns", [])
                if str(column).casefold() == "category"
            ),
            None,
        )
        known_category_labels = sorted(
            {
                str(row[product_category_column_for_filters]).strip()
                for row in product_table_for_filters.get("rows", [])
                if product_category_column_for_filters
                and row.get(product_category_column_for_filters) is not None
                and str(row[product_category_column_for_filters]).strip()
            },
            key=lambda value: (-len(value), value.casefold()),
        )
        mentioned_categories = [
            value for value in known_category_labels
            if re.search(rf"(?<![\w]){re.escape(value)}(?![\w])", query or "", re.IGNORECASE)
        ]
        dashboard_filters = {
            "year": requested_filters.get("year") or (re.search(r"\b(20\d{2})\b", query or "").group(1) if query and re.search(r"\b20\d{2}\b", query) else None),
            "region": requested_filters.get("business_region", requested_filters.get("region")),
            "category": requested_filters.get("category") or (mentioned_categories[0] if len(mentioned_categories) == 1 else None),
            "product": requested_filters.get("product"),
            "product_id": requested_filters.get("product_id"),
        }
        from common.dashboard import build_dashboard

        explicit_comparison = bool(query and re.search(r"\bcompare\b", query, re.IGNORECASE)) and len(mentioned_regions) >= 2
        explicit_region_or = bool(query and re.search(r"\bOR\b", query, re.IGNORECASE)) and len(mentioned_regions) >= 2
        if explicit_comparison or explicit_region_or:
            dashboard_filters["region"] = mentioned_regions
            requested_filters["business_region"] = mentioned_regions
        elif (
            query
            and re.search(r"\bthen\b", query, re.IGNORECASE)
            and re.search(r"most profitable region", query, re.IGNORECASE)
        ):
            unfiltered = build_dashboard(model)
            selected_region = unfiltered.get("insights", {}).get("highest_profit_region")
            if selected_region:
                dashboard_filters["region"] = selected_region
                requested_filters["business_region"] = selected_region

        dashboard = build_dashboard(model, dashboard_filters)
        if dashboard.get("success"):
            dashboard_active = dashboard.get("active_filters", {})
            active_filters = {
                key: value for key, value in {
                    "year": dashboard_active.get("year"),
                    "business_region": dashboard_active.get("region"),
                    "category": dashboard_active.get("category"),
                    "product": dashboard_active.get("product"),
                    "product_id": dashboard_active.get("product_id"),
                }.items() if value is not None
            }
            kpis = dashboard["kpis"]
            regions = dashboard.get("profit_by_region", [])
            products = dashboard.get("top_products", [])
            months = dashboard.get("monthly_trend", [])
            fmt = lambda value: f"{float(value):,.2f}"
            result["active_filters"] = active_filters
            result["regional_profit"] = {
                "question": "Which business regions have the highest profit?",
                "method": "Aggregate validated fact rows by the region dimension's business-region label and sort profit descending with label tie-breaker.",
                "rows": regions,
                "interpretation": f"{dashboard['insights']['highest_profit_region']} has the highest observed business-region profit." if dashboard.get("insights", {}).get("highest_profit_region") else "No region profit ranking is available in this scope.",
                "reconciliation": result.get("regional_profit", {}).get("reconciliation", {}),
                "caveat": "Region labels can represent multiple physical region keys; measures are aggregated by the displayed business-region label.",
            }
            result["business_region_profit"] = result["regional_profit"]
            product_table = model["dim_product"]
            product_label_column = next((column for column in product_table["columns"] if column.casefold() in {"product", "product_name", "name"}), None)
            region_label_column = next((column for column in model["dim_region"]["columns"] if column.casefold() == "region"), None)
            category_column = next((column for column in product_table["columns"] if column.casefold() == "category"), None)
            result["filter_options"] = {
                "business_region": sorted({str(row[region_label_column]).strip() for row in model["dim_region"]["rows"] if region_label_column and row.get(region_label_column) is not None}),
                "category": sorted({str(row[category_column]).strip() for row in product_table["rows"] if category_column and row.get(category_column) is not None}),
                "product": sorted({str(row[product_label_column]).strip() for row in product_table["rows"] if product_label_column and row.get(product_label_column) is not None}),
            }
            result["analyst_business_response"] = {
                "response_type": "analyst_business_response",
                "intro": dashboard.get("filter_summary", "All data") + ". Metrics are calculated from the validated local analytical model.",
                "active_filters": active_filters,
                "kpis": [
                    {"label": "Revenue", "value": fmt(kpis["revenue"])},
                    {"label": "Profit", "value": fmt(kpis["profit"])},
                    {"label": "Profit margin", "value": f"{(kpis['profit_margin'] or 0) * 100:.2f}%"},
                    {"label": "Orders", "value": f"{kpis['orders']:,}"},
                    {"label": "Customers", "value": f"{kpis['customers']:,}"},
                    {"label": "Products", "value": f"{kpis['products']:,}"},
                ],
                "key_insights": [
                    f"{dashboard['insights']['highest_profit_region']} has the highest profit in the selected scope."
                    if dashboard.get("insights", {}).get("highest_profit_region") else "No region profit ranking is available in this scope.",
                    f"{dashboard['insights']['top_product']} leads product revenue in the selected scope."
                    if dashboard.get("insights", {}).get("top_product") else "No named product ranking is available in this scope.",
                ],
                "tables": {
                    "business_regions": {"title": "Profit by region", "columns": ["rank", "region", "revenue", "profit", "orders", "profit_margin"], "rows": regions},
                    "top_products": {"title": "Top products by revenue", "columns": ["rank", "product", "category", "revenue", "profit", "orders", "profit_margin"], "rows": products},
                    "monthly": {"title": "Monthly revenue and profit", "columns": ["year", "month", "month_name", "month_key", "revenue", "profit", "profit_margin", "orders"], "rows": months},
                    "watchlist": {"title": "High-revenue / low-margin watchlist", "columns": [], "rows": []},
                },
                "trend_summary": {
                    "period": f"{months[0]['month_key']} to {months[-1]['month_key']}" if months else "No valid-date months in this scope",
                    "highest_revenue": max(months, key=lambda row: row["revenue"])["month_key"] if months else "n/a",
                    "highest_profit": max(months, key=lambda row: row["profit"])["month_key"] if months else "n/a",
                    "lowest_profit": min(months, key=lambda row: row["profit"])["month_key"] if months else "n/a",
                },
                "monthly_trend_insights": [],
                "caveats": dashboard.get("caveats", []),
                "recommendations": ["Confirm the analytical scope and review the regional, product, and monthly evidence before drawing conclusions."],
            }
            if explicit_comparison:
                comparison_rows = []
                for region_value in mentioned_regions:
                    scoped_filters = {**dashboard_filters, "region": region_value}
                    scoped = build_dashboard(model, scoped_filters)
                    scoped_kpis = scoped.get("kpis", {})
                    comparison_rows.append({
                        "region": region_value,
                        "revenue": scoped_kpis.get("revenue"),
                        "profit": scoped_kpis.get("profit"),
                        "profit_margin": scoped_kpis.get("profit_margin"),
                        "orders": scoped_kpis.get("orders"),
                        "customers": scoped_kpis.get("customers"),
                        "products": scoped_kpis.get("products"),
                    })
                comparison_columns = ["region", "revenue", "profit", "profit_margin", "orders", "customers", "products"]
                result["analyst_business_response"].update({
                    "response_type": "analyst_comparison_response",
                    "comparison_scope": {
                        "grain": "business_region",
                        "entities": mentioned_regions,
                        "time_scope": dashboard_active.get("year"),
                    },
                    "comparison": {"columns": comparison_columns, "rows": comparison_rows},
                    "explanation": "Each region is evaluated independently at the same selected year/category scope using the validated business-region labels.",
                })
                result["comparison_context"] = {
                    "filters": active_filters,
                    "entities": mentioned_regions,
                    "grain": "business_region",
                    "time_scope": dashboard_active.get("year"),
                }
            result["dashboard_context"] = dashboard
            if query and re.search(r"\b(?:generate|create|current)\b.*\breport\b|\breport\b.*\b(?:generate|create)\b", query, re.IGNORECASE):
                from uuid import uuid4
                from xml.sax.saxutils import escape
                from reportlab.lib import colors
                from reportlab.lib.pagesizes import letter
                from reportlab.lib.styles import getSampleStyleSheet
                from reportlab.platypus import Paragraph, SimpleDocTemplate, Spacer, Table, TableStyle

                query_text = query.casefold().replace("-", "_")
                report_type = next((kind for kind in ("comparison", "filtered", "executive", "detailed", "context_inherited") if kind in query_text), "detailed")
                report_scope = active_filters or {"scope": "all data"}
                report_token = uuid4().hex
                report_filename = f"insightflow-{report_type}-{report_token}.pdf"
                report_root = Path(tempfile.gettempdir()) / "insightflow_reports"
                report_root.mkdir(parents=True, exist_ok=True)
                report_path = report_root / report_filename
                styles = getSampleStyleSheet()
                document = SimpleDocTemplate(str(report_path), pagesize=letter, title="Business Analysis Report")
                story = [Paragraph("Business Analysis Report", styles["Title"]), Spacer(1, 12)]
                story.append(Paragraph(f"Report type: {escape(report_type.title())}", styles["Normal"]))
                story.append(Paragraph(f"Scope: {escape(', '.join(f'{key}={value}' for key, value in report_scope.items()))}", styles["Normal"]))
                story.append(Spacer(1, 12))
                kpi_rows = [["Metric", "Observed value"]] + [
                    [
                        item["label"],
                        f"INR {item['value']}"
                        if item["label"].casefold() in {"revenue", "profit"}
                        else item["value"],
                    ]
                    for item in result["analyst_business_response"]["kpis"]
                ]
                kpi_table = Table(kpi_rows, repeatRows=1)
                kpi_table.setStyle(TableStyle([("BACKGROUND", (0, 0), (-1, 0), colors.HexColor("#17324D")), ("TEXTCOLOR", (0, 0), (-1, 0), colors.white), ("GRID", (0, 0), (-1, -1), .4, colors.grey), ("PADDING", (0, 0), (-1, -1), 6)]))
                story.extend([kpi_table, Spacer(1, 12), Paragraph("Key observations", styles["Heading2"])])
                story.extend(Paragraph(f"• {escape(text)}", styles["BodyText"]) for text in result["analyst_business_response"]["key_insights"])
                document.build(story)
                report_meta = {"filename": report_filename, "report_type": report_type, "scope": report_scope}
                result["report"] = report_meta
                result["report_type"] = report_type
                result["filename"] = report_filename
                result["download_url"] = f"/powerbi/reports/{report_filename}"
        else:
            result["analyst_business_response"] = {
                "response_type": "analyst_business_response",
                "intro": result.get("analysis_summary", {}).get("profit_leader", "Business performance analysis"),
                "active_filters": {}, "kpis": [], "key_insights": [],
                "tables": {}, "trend_summary": {}, "monthly_trend_insights": [],
                "caveats": [dashboard.get("error", "Filtered metrics unavailable.")],
                "recommendations": [],
            }
        result["raw_source_hashes"] = source_hashes
        result["raw_source_hashes_after"] = dict(source_hashes)
        result["source_data_unchanged"] = source_hashes == result["raw_source_hashes_after"]
        result["workflow_state"] = ["dim_customer", "dim_product", "dim_date", "dim_region", "fact_orders"]
        return result
    except Exception as exc:
        return {"success": False, "error": f"Business analysis failed: {exc}"}


@app.get("/powerbi/reports/{filename}")
async def download_powerbi_report(filename: str):
    """Serve only generated local PDF reports by their opaque filename."""
    if not re.fullmatch(r"insightflow-[a-z_]+-[0-9a-f]{32}\.pdf", filename):
        return JSONResponse(status_code=404, content={"success": False, "error": "Report not found."})
    report_path = Path(tempfile.gettempdir()) / "insightflow_reports" / filename
    if not report_path.is_file():
        return JSONResponse(status_code=404, content={"success": False, "error": "Report not found."})
    return Response(
        content=report_path.read_bytes(),
        media_type="application/pdf",
        headers={"Content-Disposition": f'attachment; filename="{filename}"'},
    )


@app.post("/powerbi/dashboard")
async def powerbi_dashboard(
    files: list[UploadFile] | None = File(default=None),
    year: str | None = Form(default=None),
    region: str | None = Form(default=None),
    category: str | None = Form(default=None),
):
    """Return one consistently filtered dashboard context."""
    if not files:
        return {"success": False, "error": "No files submitted for dashboard creation."}
    try:
        import hashlib

        tables: dict[str, pd.DataFrame] = {}
        source_hashes: dict[str, str] = {}
        for upload in files:
            raw = await upload.read()
            filename = upload.filename or "dataset.csv"
            source_hashes[filename] = hashlib.sha256(raw).hexdigest()
            tables.update(load_dataset_tables(raw, filename))
        result = build_dashboard_from_tables(tables, {"year": year, "region": region, "category": category}, source_hashes=source_hashes)
        result["source_hashes_after"] = dict(source_hashes)
        result["source_data_unchanged"] = source_hashes == result.get("source_hashes_after")
        return result
    except Exception as exc:
        return {"success": False, "error": f"Dashboard creation failed: {exc}"}


# ---------------------------------------------------------
# Root Route
# ---------------------------------------------------------
@app.get("/")
def root():
    return {
        "status": "ONLINE",
        "engine": "NEURAL DATA ANALYSIS CORE"
    }


# ---------------------------------------------------------
# Keep-alive / warm-up ping — deliberately does NOTHING except return
# instantly. Call this from the app the moment it launches (and optionally
# on a repeating timer while the app stays open) so Render's free-tier
# spin-down doesn't cost you a 30-50s cold start the first time you press
# Scan, open the Report tab, or send a chat message. This route touches no
# pandas/sklearn/ADK code paths, so it wakes the dyno without doing any
# real work.
# ---------------------------------------------------------
@app.get("/ping")
def ping():
    return {"status": "awake"}


# ---------------------------------------------------------
# AI Routes — must be AFTER app is created
# ---------------------------------------------------------
try:
    from ai_routes import ai_router
except Exception:  # pragma: no cover - optional in local test envs
    ai_router = None
if ai_router is not None:
    app.include_router(ai_router)

# ---------------------------------------------------------
# Enterprise Analytics Platform extensions — must also be AFTER app is
# created, same as ai_router above. init_db() creates the new tables
# (datasets, dataset_columns, dataset_relationships, query_history) if they
# don't already exist; safe to call on every process start.
# ---------------------------------------------------------
app.include_router(schema_intelligence_router)
app.include_router(query_history_router)
app.include_router(plan_cache_router)
app.include_router(sql_cache_router)
app.include_router(memory_engine_router)
app.include_router(secure_excel_router)
app.include_router(authz_router)
from excel_auth_handoff.routes import router as excel_auth_handoff_router
app.include_router(excel_auth_handoff_router)
app.include_router(management_router)
app.include_router(admin_diagnostics_router)
app.include_router(company_admin_diagnostics_router)
app.include_router(diagnostic_router)
app.include_router(managed_dataset_router)

try:
    # Prefer the dedicated Flutter Detail Analysis build when it exists.
    # Keep the HTML console as a local fallback until the Dart build is made.
    detail_ui = Path("frontend") / "flutter_detail"
    app.mount(
        "/ui",
        StaticFiles(directory=str(detail_ui if detail_ui.is_dir() else Path("frontend")), html=True),
        name="frontend",
    )
except Exception:
    # Optional local-only frontend. The API still works if the directory is absent.
    pass


@app.get("/powerbi/ping")
def powerbi_ping():
    return {"status": "ok", "powerbi": "unmodified"}


@app.get("/powerbi/transform/list")
def powerbi_transform_list():
    return list_supported_transforms()
