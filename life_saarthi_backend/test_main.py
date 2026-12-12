import asyncio
import json
import unittest
from datetime import datetime, timedelta, timezone

from main import app, get_server_time


class ServerTimeTests(unittest.TestCase):
    def test_time_route_returns_json_through_asgi(self):
        messages = []

        async def receive():
            return {"type": "http.request", "body": b"", "more_body": False}

        async def send(message):
            messages.append(message)

        asyncio.run(app({
            "type": "http",
            "asgi": {"version": "3.0"},
            "http_version": "1.1",
            "method": "GET",
            "scheme": "http",
            "path": "/api/time",
            "root_path": "",
            "query_string": b"",
            "headers": [],
        }, receive, send))

        start, body = messages
        self.assertEqual(start["status"], 200)
        self.assertIn((b"content-type", b"application/json"), start["headers"])
        payload = json.loads(body["body"])
        self.assertEqual(set(payload), {"server_time"})
        self.assertEqual(
            datetime.fromisoformat(payload["server_time"]).utcoffset(), timedelta(0)
        )

    def test_server_time_is_a_current_utc_timestamp(self):
        before = datetime.now(timezone.utc)
        response = get_server_time()
        after = datetime.now(timezone.utc)

        self.assertEqual(set(response), {"server_time"})
        timestamp = datetime.fromisoformat(response["server_time"])
        self.assertEqual(timestamp.utcoffset(), timedelta(0))
        self.assertLessEqual(before, timestamp)
        self.assertLessEqual(timestamp, after)
