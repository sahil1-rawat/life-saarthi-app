import unittest
from datetime import datetime, timedelta, timezone

from main import get_server_time


class ServerTimeTests(unittest.TestCase):
    def test_server_time_is_a_current_utc_timestamp(self):
        before = datetime.now(timezone.utc)
        response = get_server_time()
        after = datetime.now(timezone.utc)

        self.assertEqual(set(response), {"server_time"})
        timestamp = datetime.fromisoformat(response["server_time"])
        self.assertEqual(timestamp.utcoffset(), timedelta(0))
        self.assertLessEqual(before, timestamp)
        self.assertLessEqual(timestamp, after)
