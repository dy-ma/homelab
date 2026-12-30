"""Test with synthetic responses and no network access."""
import unittest
from unittest.mock import patch
from urllib.error import HTTPError

with patch.dict("os.environ", LICHESS_ACCOUNT="test_bot"):
    import lichess_exporter as exporter


PROFILE = {
    "id": exporter.ACCOUNT,
    "count": {"all": 11, "rated": 8},
    "perfs": {
        "blitz": {"games": 8, "rating": 1675, "prov": True},
        "rapid": {"games": 0, "rating": 3000, "prov": True},
    },
}


class AccountMetrics(unittest.TestCase):
    @patch.object(exporter.time, "sleep")
    def test_configured_account(self, sleep):
        with patch.object(exporter, "fetch", side_effect=[[{"id": "test_bot"}], PROFILE]) as fetch:
            body, _ = exporter.collect()
        self.assertEqual([call.args[0] for call in fetch.call_args_list],
                         ["users/status?ids=test_bot", "user/test_bot"])
        self.assertIn(b"lichess_account_status 0", body)

    def test_presence(self):
        for flags, expected in [
            ({}, 0),
            ({"online": True}, 1),
            ({"online": True, "playing": True}, 2),
        ]:
            with self.subTest(flags=flags):
                metrics = exporter.status_metrics([{"id": exporter.ACCOUNT, **flags}])
                self.assertEqual(metrics, [f"lichess_account_status {expected}"])

    def test_ratings(self):
        metrics = exporter.profile_metrics(PROFILE)
        self.assertIn("lichess_account_games 11", metrics)
        self.assertIn("lichess_account_rated_games 8", metrics)
        self.assertIn('lichess_rating{pool="blitz",standing="Provisional"} 1675', metrics)
        self.assertIn('lichess_pool_games{pool="rapid"} 0', metrics)
        self.assertFalse(any('lichess_rating{pool="rapid"' in line for line in metrics))
        settled = {"games": 50, "rating": 1800}
        profile = {**PROFILE, "perfs": {**PROFILE["perfs"], "rapid": settled}}
        self.assertIn('lichess_rating{pool="rapid",standing="Rating"} 1800',
                      exporter.profile_metrics(profile))

    @patch.object(exporter.time, "sleep")
    def test_failed_status_does_not_mean_offline(self, sleep):
        for response in ([], [{"id": "other"}], TimeoutError()):
            with patch.object(exporter, "fetch", side_effect=[response, PROFILE]):
                body, _ = exporter.collect()
            self.assertNotIn(b"lichess_account_status", body)
            self.assertIn(b'lichess_lookup_success{source="status"} 0', body)
            self.assertIn(b"lichess_account_games 11", body)

    @patch.object(exporter.time, "sleep")
    def test_failed_profile_preserves_status(self, sleep):
        with patch.object(exporter, "fetch", side_effect=[[{"id": exporter.ACCOUNT}], {}]):
            body, _ = exporter.collect()
        self.assertIn(b"lichess_account_status 0", body)
        self.assertNotIn(b"lichess_account_games", body)

    def test_rate_limit_stops_requests(self):
        error = HTTPError("", 429, "Too many requests", {}, None)
        with patch.object(exporter, "fetch", side_effect=error) as fetch:
            body, delay = exporter.collect()
        self.assertEqual(fetch.call_count, 1)
        self.assertGreaterEqual(delay, 60)
        self.assertNotIn(b"lichess_account_status", body)


if __name__ == "__main__":
    unittest.main()
