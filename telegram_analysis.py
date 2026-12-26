"""Bounded in-memory analysis for documents deliberately sent to the owner bot."""

import asyncio
import csv
import io
import re
import zipfile
from xml.etree.ElementTree import ParseError

import duckdb
import pandas as pd

from privacy_context import safe_columns, sanitize_user_text, strict_enabled

_MAX_CELLS = 500_000
_MAX_ROWS = 100_000
_MAX_COLS = 128
_FUNCTIONS = {
    "count": "Count",
    "count_distinct": "Distinct count",
    "sum": "Total",
    "avg": "Average",
    "min": "Minimum",
    "max": "Maximum",
}


def _rows(source):
    first = next(source, None)
    if not first or len(first) > _MAX_COLS:
        raise ValueError("Invalid header")
    cols = [str(value).strip() if value is not None else "" for value in first]
    if any(not col or len(col) > 120 or not col.isprintable() for col in cols) or len(
        {c.casefold() for c in cols}
    ) != len(cols):
        raise ValueError("Invalid columns")
    data = []
    for i, row in enumerate(source, 1):
        if i > _MAX_ROWS or i * len(cols) > _MAX_CELLS:
            raise ValueError("Table too large")
        if not row or all(cell is None or cell == "" for cell in row):
            continue
        if len(row) != len(cols):
            raise ValueError("Nonrectangular table")
        data.append(
            [None if isinstance(value, str) and not value.strip() else value for value in row]
        )
    if not data:
        raise ValueError("Empty table")
    frame = pd.DataFrame(data, columns=cols)
    for name in cols:
        if pd.api.types.is_string_dtype(frame[name].dtype) or frame[name].dtype == object:
            converted = pd.to_numeric(frame[name], errors="coerce")
            if converted.notna().equals(frame[name].notna()):
                frame[name] = converted
    return frame


def read_file(content, suffix):
    if suffix == ".csv":
        if b"\0" in content:
            raise ValueError("Binary file")
        try:
            return _rows(
                csv.reader(io.StringIO(content.decode("utf-8-sig"), newline=""), strict=True)
            )
        except csv.Error as exc:
            raise ValueError("Invalid CSV") from exc
    if suffix != ".xlsx":
        raise ValueError("Unsupported document")
    from openpyxl import load_workbook
    from openpyxl.utils.exceptions import InvalidFileException

    try:
        with zipfile.ZipFile(io.BytesIO(content)) as archive:
            items = archive.infolist()
            if len(items) > 256 or sum(it.file_size for it in items) > 24 * 1024 * 1024:
                raise ValueError("Workbook too large")
            for it in items:
                name = it.filename.lower()
                if (
                    it.flag_bits & 1
                    or name.endswith(".bin")
                    or name.startswith("xl/externallinks/")
                ):
                    raise ValueError("Unsupported workbook")
                if name.endswith((".xml", ".rels")):
                    xml = archive.read(it).replace(b"\x00", b"").upper()
                    if b"<!DOCTYPE" in xml or b"<!ENTITY" in xml:
                        raise ValueError("Unsupported XML")
        wb = load_workbook(io.BytesIO(content), read_only=True, data_only=True, keep_links=False)
        try:
            sheet = wb.worksheets[0]
            if (sheet.max_column or 0) > _MAX_COLS or (sheet.max_row or 0) > _MAX_ROWS + 1:
                raise ValueError("Worksheet too large")
            return _rows(sheet.iter_rows(values_only=True))
        finally:
            wb.close()
    except (
        zipfile.BadZipFile,
        ParseError,
        InvalidFileException,
        KeyError,
        IndexError,
        OSError,
        TypeError,
        OverflowError,
    ) as exc:
        raise ValueError("Unreadable workbook") from exc


def _aggregate(decision, frame):
    from query_router import build_parameterized_filter_sql, build_sql_from_plan

    if (
        not isinstance(decision, dict)
        or decision.get("route") != "sql"
        or decision.get("errors")
        or decision.get("error")
    ):
        return None
    plan = decision.get("plan")
    if not isinstance(plan, dict) or any(
        v
        for k, v in plan.items()
        if k not in {"filters", "metrics", "group_by", "order_by", "limit"}
    ):
        return None
    metrics = plan.get("metrics")
    if not isinstance(metrics, list) or len(metrics) != 1 or not isinstance(metrics[0], dict):
        return None
    metric = metrics[0]
    func, col = metric.get("function"), metric.get("column")
    if func not in _FUNCTIONS or col not in frame.columns:
        return None
    if func not in ("count", "count_distinct") and not pd.api.types.is_numeric_dtype(frame[col]):
        return None
    group = plan.get("group_by") or []
    if not isinstance(group, list) or len(group) > 1 or any(c not in frame.columns for c in group):
        return None
    filters = plan.get("filters") or []
    if not isinstance(filters, list) or len(filters) > 8:
        return None
    columns = list(frame.columns)
    if any(not isinstance(f, dict) or f.get("column") not in columns for f in filters):
        return None
    # Reconstruct every SQL identifier from the anonymous schema. No model
    # expression, alias or unbound filter value is passed to DuckDB.
    safe = {"metrics": [{"function": func, "column": col, "alias": "answer"}], "group_by": group}
    if group:
        order = plan.get("order_by") or []
        if (
            not isinstance(order, list)
            or len(order) > 1
            or (order and not isinstance(order[0], dict))
        ):
            return None
        direction = "desc"
        if order:
            if order[0].get("column") not in (col, metric.get("alias")):
                return None
            direction = order[0].get("direction", "desc")
            if direction not in ("asc", "desc"):
                return None
        limit = plan.get("limit") or 10
        if type(limit) is not int or limit < 1:
            return None
        safe.update(order_by=[{"column": "answer", "direction": direction}], limit=min(10, limit))
    stmt = build_sql_from_plan(safe, columns, table_name="filtered")
    source, params = ("SELECT * FROM attached", [])
    if filters:
        source, params = build_parameterized_filter_sql(filters, columns, table_name="attached")
    with duckdb.connect(
        ":memory:",
        config={
            "threads": 1,
            "enable_external_access": False,
            "memory_limit": "96MB",
            "temp_directory": "",
        },
    ) as db:
        db.register("attached", frame)
        rows = db.execute(f"WITH filtered AS ({source}) {stmt}", params).fetchall()
    if not rows or rows[0][-1] is None:
        return "No matching result."
    if not group:
        return f"{_FUNCTIONS[func]}: {rows[0][0]}"
    return (
        _FUNCTIONS[func]
        + " by group (up to 10)\n"
        + "\n".join(
            f"{' '.join(str(label).split())[:70]}: {value}"
            for label, value in rows
            if value is not None
        )
    )


# Closed grammar shared with private_profile.dart. No question leaves Lambda.
_PROFILE_WORDS = set("""please show tell me give list describe check count find report what is are there how many number of the total and in for each per by this dataset data file sheet table with rows columns missing values cells null blank empty fields records also do we have it has does my can you a breakdown""".split())
_PROFILE_ALIASES = {
  'shw': 'show',
  'sho': 'show',
  'hw': 'how',
  'mny': 'many',
  'manny': 'many',
  'hwo': 'how',
  'mnay': 'many',
  'rws': 'rows',
  'row': 'rows',
  'roes': 'rows',
  'col': 'columns',
  'cols': 'columns',
  'column': 'columns',
  'colums': 'columns',
  'coloumns': 'columns',
  'colmns': 'columns',
  'collumns': 'columns',
  'colomns': 'columns',
  'cloumns': 'columns',
  'mising': 'missing',
  'missng': 'missing',
  'missin': 'missing',
  'misssing': 'missing',
  'missign': 'missing',
  'misisng': 'missing',
  'valus': 'values',
  'value': 'values',
  'vaues': 'values',
  'vales': 'values',
  'adn': 'and',
  'eahc': 'each',
  'datset': 'dataset',
}


def _profile_question(question):
    if len(question) > 350 or re.search(r"[^a-zA-Z\s?.,!]", question):
        return False
    words = {_PROFILE_ALIASES.get(w, w) for w in re.findall("[a-z]+", question.lower())}
    return words <= _PROFILE_WORDS and ("missing" in words or {"rows", "columns"} <= words)


def analyze(question, frame):
    if _profile_question(question):
        lines = [f"{len(frame):,} rows · {len(frame.columns)} columns", "Missing values"]
        for name, series in frame.items():
            missing = series.isna() | series.astype(str).str.strip().eq("")
            line = f"{str(name)[:60]}: {missing.sum()}"
            if sum(map(len, lines)) + len(lines) + len(line) > 1900:
                lines.append("… additional columns omitted")
                break
            lines.append(line)
        return "\n".join(lines)

    from query_router import PlanError, _run_router_agent

    if not strict_enabled():
        return "Field masking is unavailable. I can still show the file profile."
    masked, _, _ = safe_columns(frame.columns)
    prompt = sanitize_user_text(question, columns=list(frame.columns))
    local = frame.set_axis(masked, axis=1)

    async def plan():
        return await asyncio.wait_for(_run_router_agent(prompt, masked), timeout=12)

    try:
        # Use a private loop so subsequent Mangum requests retain their own loop.
        with asyncio.Runner(loop_factory=asyncio.new_event_loop) as runner:
            decision = runner.run(plan())
        reply = _aggregate(decision, local)
    except (
        ValueError,
        TypeError,
        LookupError,
        AttributeError,
        PlanError,
        duckdb.Error,
        OverflowError,
    ):
        reply = None
    return (
        reply or "Ask for one count, total or average. Use the column names shown in the profile."
    )
