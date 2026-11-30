from __future__ import annotations

import asyncio
import json
from io import BytesIO

from fastapi import UploadFile
from starlette.requests import Request

import main


_MARKER = "private upstream address and credential marker"


def _raise_marker(*_args, **_kwargs):
    raise RuntimeError(_MARKER)


async def _raise_marker_async(*_args, **_kwargs):
    raise RuntimeError(_MARKER)


def _upload() -> UploadFile:
    return UploadFile(filename="dataset.csv", file=BytesIO(b"value\n1\n"))


def test_clean_data_sanitizes_unexpected_errors(monkeypatch, caplog):
    caplog.set_level("ERROR")
    monkeypatch.setattr(
        main,
        "_load_dataframe",
        lambda *_args, **_kwargs: {"not": "a dataframe"},
    )
    monkeypatch.setattr(main, "analyze_dataframe", _raise_marker)

    result = asyncio.run(main.clean_data(_upload(), "{}"))

    assert result == {
        "success": False,
        "error": "Cleaning failed. Please try again.",
        "message": "Cleaning failed. Please try again.",
    }
    assert _MARKER not in json.dumps(result)
    assert _MARKER not in caplog.text


def test_analysis_business_context_sanitizes_unexpected_errors(monkeypatch, caplog):
    caplog.set_level("ERROR")
    monkeypatch.setattr(main, "explain_business_problems", _raise_marker_async)

    result = asyncio.run(
        main.analysis_business_context_endpoint(
            main.BusinessProblemsRequest(
                profile={},
                selected_ids=[],
                analysis_titles={},
            )
        )
    )

    assert result == {
        "error": "Analysis context preparation failed. Please try again."
    }
    assert _MARKER not in json.dumps(result)
    assert _MARKER not in caplog.text


def test_focused_report_sanitizes_unexpected_errors(monkeypatch, caplog):
    caplog.set_level("ERROR")
    monkeypatch.setattr(
        main,
        "_load_dataframe",
        lambda *_args, **_kwargs: {"not": "a dataframe"},
    )
    monkeypatch.setattr(main, "generate_structured_report", _raise_marker_async)

    result = asyncio.run(
        main.analyze_report_focused(
            _upload(),
            "[]",
            None,
            None,
            None,
        )
    )

    assert result == {"error": "Focused analysis failed. Please try again."}
    assert _MARKER not in json.dumps(result)
    assert _MARKER not in caplog.text


def test_agentic_command_sanitizes_unexpected_errors(monkeypatch, caplog):
    caplog.set_level("ERROR")
    monkeypatch.setattr(
        main,
        "validate_metadata_planner_payload",
        lambda *_args, **_kwargs: ("query", [], []),
    )
    monkeypatch.setattr(main, "parse_agentic_command", _raise_marker_async)
    request = Request(
        {
            "type": "http",
            "method": "POST",
            "path": "/agentic_command",
            "headers": [],
            "query_string": b"",
            "scheme": "https",
            "server": ("test", 443),
            "client": ("test", 1),
        }
    )

    result = asyncio.run(main.agentic_command({}, request))

    assert result == {
        "action": "unknown",
        "confidence": 0.0,
        "message": "Agentic command failed. Please try again.",
    }
    assert _MARKER not in json.dumps(result)
    assert _MARKER not in caplog.text


def test_sentiment_analysis_sanitizes_unexpected_errors(monkeypatch, caplog):
    caplog.set_level("ERROR")
    monkeypatch.setattr(main, "_load_context_aware_dataframe", _raise_marker)

    response = asyncio.run(main.sentiment_analysis(file=_upload()))
    result = json.loads(response.body)

    assert response.status_code == 200
    assert result["message"] == "Sentiment analysis failed. Please try again."
    assert result["errors"] == [
        {
            "error_type": "SENTIMENT_ANALYSIS_FAILED",
            "message": "Sentiment analysis failed. Please try again.",
        }
    ]
    assert _MARKER not in response.body.decode()
    assert _MARKER not in caplog.text


def test_analyze_sanitizes_unexpected_errors(monkeypatch, caplog):
    caplog.set_level("ERROR")
    monkeypatch.setattr(main, "_load_context_aware_dataframe", _raise_marker)

    result = asyncio.run(main.analyze(_upload(), None, None, None))

    assert result == {"error": "Analysis failed. Please try again."}
    assert _MARKER not in json.dumps(result)
    assert _MARKER not in caplog.text


def test_suggest_analysis_types_sanitizes_unexpected_errors(monkeypatch, caplog):
    caplog.set_level("ERROR")
    monkeypatch.setattr(main, "suggest_analysis_types", _raise_marker_async)

    result = asyncio.run(main.suggest_analysis_types_endpoint(_upload()))

    assert result == {"error": "Unable to suggest analysis types. Please try again."}
    assert _MARKER not in json.dumps(result)
    assert _MARKER not in caplog.text


def test_excel_context_sanitizes_unexpected_errors(monkeypatch, caplog):
    caplog.set_level("ERROR")
    monkeypatch.setattr(main, "scan_workbook", _raise_marker)

    result = asyncio.run(main.excel_context(_upload(), None, None))

    assert result == {"success": False, "error": "Excel context failed. Please try again."}
    assert _MARKER not in json.dumps(result)
    assert _MARKER not in caplog.text


def test_chat_plan_sanitizes_unexpected_errors(monkeypatch, caplog):
    caplog.set_level("ERROR")
    monkeypatch.setattr(main, "deterministic_chat_plan", _raise_marker)

    result = asyncio.run(
        main.chat_plan(
            {
                "query": "show the dataset",
                "dataset_roles": ["dataset"],
                "capabilities": [],
                "conversation_context": {},
            }
        )
    )

    assert result == {"success": False, "error": "Chat planning failed. Please try again."}
    assert _MARKER not in json.dumps(result)
    assert _MARKER not in caplog.text


def test_agentic_categorize_redacts_fallback_diagnostics(monkeypatch, caplog):
    caplog.set_level("ERROR")
    monkeypatch.setattr(main, "categorize_dataframe", _raise_marker_async)

    result = asyncio.run(
        main.agentic_categorize(
            {
                "rows": [{"category": "raw"}],
                "categorize": {"sourceColumns": ["category"]},
            }
        )
    )

    encoded = json.dumps(result)
    assert _MARKER not in encoded
    assert _MARKER not in caplog.text
    assert result["success"] is True
