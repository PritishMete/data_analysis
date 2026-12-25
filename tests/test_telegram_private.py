"""All updates, credentials, datasets and bot replies here are synthetic."""

import base64
import io
import json
import secrets
import time
from unittest.mock import AsyncMock, Mock

import pytest
from sqlalchemy import create_engine

import telegram_private as tg
from telegram_analysis import read_file

OWNER = 41414141
CSV = b"Region,Sales,Orders\nEast,100,1\nWest,250,2\nEast,175,3\nNorth,200,\n"


@pytest.fixture
def config(monkeypatch):
    settings = {
        "TELEGRAM_OWNER_ID": str(OWNER),
        "TELEGRAM_WEBHOOK_SECRET": secrets.token_urlsafe(32),
        "TELEGRAM_BOT_TOKEN": "123456789:" + secrets.token_urlsafe(28),
        "TELEGRAM_ALLOW_FILES": "1",
    }
    for k, v in settings.items():
        monkeypatch.setenv(k, v)
    engine = create_engine("sqlite://")
    with engine.begin() as conn:
        conn.exec_driver_sql(
            "CREATE TABLE api_rate_limit_buckets (bucket_key TEXT PRIMARY KEY, "
            "window_start INTEGER NOT NULL, request_count INTEGER NOT NULL)"
        )
    yield engine, settings
    engine.dispose()


def update(settings, update_id=12, **fields):
    msg = {
        "date": int(time.time()),
        "message_id": 8,
        "chat": {"id": OWNER, "type": "private"},
        "from": {"id": OWNER, "is_bot": False},
        "text": "/start",
        **fields,
    }
    return {
        "rawPath": tg.PATH,
        "requestContext": {"http": {"method": "POST"}},
        "headers": {"X-Telegram-Bot-Api-Secret-Token": settings["TELEGRAM_WEBHOOK_SECRET"]},
        "body": json.dumps({"update_id": update_id, "message": msg}),
    }


def file(name="example.csv", size=None):
    if size is None:
        size = len(CSV)
    return {"file_id": "abcabcabc123", "file_name": name, "file_size": size}


def test_expenses_keyboard_stays_in_chat(config):
    engine, settings = config
    response = tg.handle(update(settings, text="/start"), engine)
    reply = json.loads(response["body"])
    assert reply["reply_markup"]["keyboard"] == [
        ["/help", "/topics", "/expenses"], ["/balance", "/ledgers", "/ledger"], ["/cancel", "/lock"]
    ]
    assert "https://" not in response["body"] and "web_app" not in response["body"]
    assert "5 minutes" in reply["text"] and "Telegram keeps" in reply["text"]


def test_secret_required_and_no_side_effects(config, monkeypatch):
    engine, settings = config
    event = update(settings)
    for headers in ({}, {"x-telegram-bot-api-secret-token": "wrong"}):
        assert tg.handle({**event, "headers": headers}, engine)["statusCode"] == 403
    assert tg.handle({**event, "body": "{"}, engine)["statusCode"] == 400
    monkeypatch.delenv("TELEGRAM_OWNER_ID")
    assert tg.handle(event, engine)["statusCode"] == 404


@pytest.mark.parametrize(
    "changes",
    [
        {"from": {"id": OWNER + 1, "is_bot": False}},
        {"from": {"id": OWNER, "is_bot": True}},
        {"chat": {"id": OWNER, "type": "supergroup"}},
        {"chat": {"type": "private", "id": OWNER + 1}},
        {"date": 1},
        {"sender_chat": {"id": OWNER}},
        {"via_bot": {"id": 3}},
        {"business_connection_id": "other"},
        {"from": None},
        {"chat": None},
    ],
)
def test_unauthorized_updates_have_no_effect(config, monkeypatch, changes):
    engine, settings = config
    process = Mock()
    monkeypatch.setattr(tg, "_answer", process)
    response = tg.handle(update(settings, **changes), engine)
    assert response["statusCode"] == 200 and not response["body"]
    process.assert_not_called()
    with engine.begin() as conn:
        assert conn.exec_driver_sql("SELECT COUNT(*) FROM api_rate_limit_buckets").scalar_one() == 0


def test_lambda_replies_only_to_owner_and_deduplicates(config):
    engine, settings = config
    event = update(settings)
    raw = base64.b64encode(event["body"].encode()).decode()
    response = tg.handle({**event, "body": raw, "isBase64Encoded": True}, engine)
    reply = json.loads(response["body"])
    assert reply["method"] == "sendMessage" and reply["chat_id"] == OWNER
    assert reply["protect_content"] and "CSV" in reply["text"]
    assert tg.handle(event, engine)["body"] == ""
    assert settings["TELEGRAM_BOT_TOKEN"] not in str(response)
    assert settings["TELEGRAM_WEBHOOK_SECRET"] not in str(response)


def test_telegram_flag_only_and_file_limits(config, monkeypatch):
    engine, settings = config
    fetch = Mock()
    monkeypatch.setattr(tg, "_download", fetch)
    for i, doc in enumerate([file("bad.xlsm"), file(size=tg.MAX_BYTES + 1)]):
        res = tg.handle(update(settings, i, document=doc, text=None), engine)
        assert res["statusCode"] == 200 and "CSV" in res["body"]
    monkeypatch.delenv("TELEGRAM_ALLOW_FILES")
    res = tg.handle(update(settings, 40, document=file(), text=None), engine)
    assert "disabled" in res["body"]
    fetch.assert_not_called()


def test_profile_reuses_only_owner_attachment(config, monkeypatch):
    engine, settings = config
    fetch = Mock(return_value=CSV)
    monkeypatch.setattr(tg, "_download", fetch)
    original = json.loads(update(settings, document=file(), text=None)["body"])["message"]
    wrong = {**original, "from": {"id": OWNER + 1, "is_bot": False}}
    tg.handle(update(settings, 44, reply_to_message=wrong, text="profile"), engine)
    fetch.assert_not_called()
    res = tg.handle(update(settings, 45, reply_to_message=original, text="profile"), engine)
    text = json.loads(res["body"])["text"]
    assert "4 rows" in text and "3 columns" in text and "1 missing" in text
    assert "East" not in text and "250" not in text


def test_agent_gets_masked_schema_and_sql_runs(config, monkeypatch):
    import query_router

    engine, settings = config
    planner = AsyncMock(
        return_value={
            "route": "sql",
            "plan": {
                "metrics": [{"function": "sum", "column": "FIELD_02", "alias": "user_text"}],
                "filters": [{"column": "FIELD_01", "operator": "equals", "value": "East"}],
            },
        }
    )
    monkeypatch.setattr(query_router, "_run_router_agent", planner)
    monkeypatch.setattr(tg, "_download", Mock(return_value=CSV))
    res = tg.handle(
        update(
            settings,
            document=file(),
            caption="Total Sales where Region is East",
            text=None,
        ),
        engine,
    )
    text = json.loads(res["body"])["text"]
    assert "275" in text and "user_text" not in text
    args = planner.await_args.args
    assert args[1] == ["FIELD_01", "FIELD_02", "FIELD_03"] and len(args) == 2
    assert "Sales" not in args[0] and "Region" not in args[0] and "West" not in args[0]


def test_workbook_read_only_and_bad_inputs():
    from openpyxl import Workbook

    out = io.BytesIO()
    workbook = Workbook()
    workbook.active.append(["Orders", "Sales"])
    workbook.active.append([1, 50])
    workbook.save(out)
    assert read_file(out.getvalue(), ".xlsx").shape == (1, 2)
    for data in [b"name,name\nA,A", b"a,b\n1,2,3", b"header\n", b"\x00bad"]:
        with pytest.raises(ValueError):
            read_file(data, ".csv")


def test_size_mismatch_and_unsafe_download_path(config, monkeypatch):
    transport = Mock()
    monkeypatch.setattr(tg, "_telegram_request", transport)
    for path, size in (
        ("documents/../test.csv", len(CSV)),
        ("documents/file.csv", len(CSV) + 1),
    ):
        transport.return_value = json.dumps(
            {"ok": True, "result": {"file_path": path, "file_size": size}}
        )
        with pytest.raises(ValueError):
            tg._download(file())
    assert transport.call_count == 2


def test_ignores_duplicate_and_caps_usage_per_day(config):
    engine, settings = config
    for i in range(10):
        assert "CSV" in tg.handle(update(settings, i), engine)["body"]
        assert not tg.handle(update(settings, i), engine)["body"]
    assert "limit reached" in tg.handle(update(settings, 10), engine)["body"]
    assert not tg.handle(update(settings, 11), engine)["body"]


def test_reject_raw_rows_and_operations_and_allow_grouped_sums():
    from telegram_analysis import _aggregate

    frame = read_file(CSV, ".csv")
    frame.columns = ["FIELD_01", "FIELD_02", "FIELD_03"]
    assert _aggregate({"route": "operation", "plan": {}}, frame) is None
    assert _aggregate({"route": "sql", "plan": {"metrics": []}}, frame) is None
    metric = {"column": "FIELD_02", "function": "sum", "alias": "amount"}
    plan = {"metrics": [metric], "group_by": ["FIELD_01"], "limit": 1}
    decision = {"route": "sql", "plan": plan}
    actual = _aggregate(decision, frame)
    assert "East: 275" in actual and "North" not in actual
    assert _aggregate({**decision, "plan": {**plan, "sql": "untrusted statement"}}, frame) is None


def test_unrelated_events_leave_lambda_dispatch_alone(config, monkeypatch):
    import lambda_handler

    engine, settings = config
    monkeypatch.setattr(lambda_handler, "engine", engine)
    app = Mock(return_value={"statusCode": 204})
    monkeypatch.setattr(lambda_handler, "_asgi", app)
    assert lambda_handler.handler({"rawPath": "/health"}, None)["statusCode"] == 204
    assert "sendMessage" in lambda_handler.handler(update(settings), None)["body"]
    app.assert_called_once()


def _http(status, body=b"", retry=None):
    response = Mock(status=status)
    response.read.return_value = body
    response.getheader.return_value = retry
    return response


def _metadata():
    return _http(
        200,
        json.dumps(
            {
                "ok": True,
                "result": {"file_path": "documents/file_1.csv", "file_size": len(CSV)},
            }
        ).encode(),
    )


def _connections(monkeypatch, *results):
    connections = []
    for result in results:
        conn = Mock()
        if isinstance(result, Exception):
            conn.getresponse.side_effect = result
        else:
            conn.getresponse.return_value = result
        connections.append(conn)
    monkeypatch.setattr(tg.http.client, "HTTPSConnection", Mock(side_effect=connections))
    monkeypatch.setattr(tg.time, "sleep", Mock())
    return connections


def test_start_greets_owner_without_fetching_a_file(config, monkeypatch):
    engine, settings = config
    _connections(monkeypatch)
    answer = json.loads(tg.handle(update(settings), engine)["body"])["text"]
    assert "InsightFlow" in answer and "CSV" in answer and "caption" in answer
    tg.http.client.HTTPSConnection.assert_not_called()


def test_retries_in_place_without_repeating_work_or_logging_private_data(
    config, monkeypatch, caplog
):
    engine, settings = config
    connections = _connections(
        monkeypatch,
        TimeoutError(settings["TELEGRAM_BOT_TOKEN"]),
        _metadata(),
        _http(503, b"private error"),
        _http(200, CSV),
    )
    event = update(settings, document=file(), text=None)
    reply = json.loads(tg.handle(event, engine)["body"])
    assert "4 rows" in reply["text"]
    assert not tg.handle(event, engine)["body"]
    with engine.begin() as db:
        assert (
            db.exec_driver_sql(
                "SELECT request_count FROM api_rate_limit_buckets WHERE bucket_key='tg:owner:day'"
            ).scalar_one()
            == 1
        )
    assert [c.request.call_args.args[0] for c in connections] == [
        "POST",
        "POST",
        "GET",
        "GET",
    ]
    assert all(c.close.call_count == 1 for c in connections)
    assert tg.time.sleep.call_count == 2
    assert "timeout" in caplog.text and "503" in caplog.text
    for private in (
        settings["TELEGRAM_BOT_TOKEN"],
        file()["file_id"],
        "private error",
        "file_1.csv",
        "East",
        str(OWNER),
    ):
        assert private not in caplog.text


@pytest.mark.parametrize(
    "failure",
    [
        ConnectionResetError(),
        tg.http.client.IncompleteRead(b"partial"),
        _http(200, CSV[:-1]),
        _http(408),
        _http(502),
        _http(504),
    ],
)
def test_retry_interrupted_download_only(config, monkeypatch, failure):
    _connections(monkeypatch, _metadata(), failure, _http(200, CSV))
    assert tg._download(file()) == CSV
    assert tg.time.sleep.call_count == 1


@pytest.mark.parametrize(
    "response", [_http(429, b'{"parameters":{"retry_after":1}}'), _http(503, retry="1")]
)
def test_short_server_wait_is_respected(config, monkeypatch, response):
    _connections(monkeypatch, response, _metadata(), _http(200, CSV))
    assert tg._download(file()) == CSV
    tg.time.sleep.assert_called_once_with(1)


@pytest.mark.parametrize(
    "failure",
    [
        _http(400),
        _http(403),
        _http(404),
        _http(302),
        tg.ssl.SSLCertVerificationError(),
        _http(429, b'{"parameters":{"retry_after":120}}'),
        _http(503, retry="120"),
    ],
)
def test_permanent_or_long_wait_does_not_retry(config, monkeypatch, failure):
    engine, settings = config
    _connections(monkeypatch, failure)
    reply = tg.handle(update(settings, document=file(), text=None), engine)
    assert "4 rows" not in reply["body"]
    assert tg.http.client.HTTPSConnection.call_count == 1
    tg.time.sleep.assert_not_called()


def test_retry_limit_reports_one_failure(config, monkeypatch):
    engine, settings = config
    _connections(monkeypatch, TimeoutError(), TimeoutError(), TimeoutError())
    event = update(settings, document=file(), text=None)
    assert "automatically" in tg.handle(event, engine)["body"]
    assert tg.http.client.HTTPSConnection.call_count == 3
    assert tg.time.sleep.call_count == 2
    assert not tg.handle(event, engine)["body"]


def test_slow_metadata_leaves_only_remaining_budget_for_content(config, monkeypatch):
    _connections(monkeypatch, _metadata(), TimeoutError())
    # The request for metadata used almost all of the shared time budget.
    monkeypatch.setattr(tg, "time", Mock(monotonic=Mock(side_effect=[10, 10, 27, 27.95])))
    with pytest.raises(tg._FileUnavailable):
        tg._download(file())
    assert tg.http.client.HTTPSConnection.call_args.kwargs["timeout"] == 1
    tg.time.sleep.assert_not_called()


def test_timer_is_privileged_and_contains_no_chat_data(config, monkeypatch):
    import boto3
    import lambda_handler
    import telegram_timer

    engine, settings = config
    monkeypatch.setattr(lambda_handler, "engine", engine)
    mock = Mock(return_value={"status":"superseded"})
    monkeypatch.setattr(telegram_timer, "expire", mock)
    app = Mock(return_value={"statusCode": 204})
    monkeypatch.setattr(lambda_handler, "_asgi", app)
    event = {"source":"insightflow.telegram.expire","deadline":1234}
    lambda_handler.handler({"rawPath": "/health", **event}, None)
    lambda_handler.handler({**event, "deadline":True}, None)
    lambda_handler.handler({"rawPath":tg.PATH, "body":json.dumps(event)}, None)
    mock.assert_not_called()
    assert lambda_handler.handler(event, None) == {"status":"superseded"}
    mock.assert_called_once_with(engine, 1234)

    client = Mock()
    monkeypatch.setattr(boto3, "client", Mock(return_value=client))
    ctx = Mock(invoked_function_arn="arn:aws:lambda:us-west-2:000000000000:function:insightflow-backend")
    telegram_timer.start(ctx, 1234)
    params = client.start_execution.call_args.kwargs
    assert params["stateMachineArn"] == "arn:aws:states:us-west-2:000000000000:stateMachine:insightflow-telegram-expiry"
    assert json.loads(params["input"]) == {"deadline":1234}


def test_expiry_notice_is_private_silent_and_generic(config, monkeypatch):
    import telegram_timer

    _, settings = config
    response = _http(200, b'{"ok":true}')
    connection = _connections(monkeypatch, response)[0]
    telegram_timer._notify()
    payload = json.loads(connection.request.call_args.kwargs["body"])
    assert payload["chat_id"] == OWNER
    assert payload["disable_notification"] and payload["protect_content"]
    assert "5 minutes" in payload["text"] and "/expenses" in payload["text"]
    assert "₹" not in payload["text"]
    assert settings["TELEGRAM_BOT_TOKEN"] not in str(payload)
