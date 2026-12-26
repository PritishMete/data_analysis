"""Optional serial pytest plugin. Record only method, template, status, test name and count."""
from collections import Counter
import json
from pathlib import Path

from fastapi.routing import APIRoute

counts = Counter()
current_test = "outside-test"
original = APIRoute.handle


async def observe(self, scope, receive, send):
    async def observe_send(message):
        if message['type'] == 'http.response.start':
            counts[(scope['method'], self.path, str(message['status']), current_test)] += 1
        await send(message)
    return await original(self, scope, receive, observe_send)


def pytest_runtest_setup(item):
    global current_test
    # Exclude parametrization IDs, which can contain fixture values.
    current_test = item.name.split("[", 1)[0]


def pytest_runtest_logfinish(nodeid, location):
    global current_test
    current_test = "outside-test"


def pytest_sessionstart(session):
    APIRoute.handle = observe


def pytest_sessionfinish(session, exitstatus):
    APIRoute.handle = original
    rows = [list(key) + [count] for key, count in sorted(counts.items())]
    Path('http-observations.json').write_text(json.dumps(rows), encoding='utf-8')
