"""Exercise recovery offline with synthetic credentials and API responses."""
import io
import json
import unittest
from unittest.mock import Mock, patch

import reconcile as job

VIEWER = {"dashboards:read": ["*"], "datasources:query": ["*"]}
MISSING = {"totalCount": 0, "serviceAccounts": []}
READY = [(200, MISSING), (200, [{"uid": "fixture"}])]
ACCOUNT = {"name": job.ACCOUNT, "id": 4, "role": "Viewer", "isDisabled": False}
SECRET = {"metadata": {"resourceVersion": "42"}, "data": {"token": job.encode(b"old")}}


class Recovery(unittest.TestCase):
    def setUp(self):
        self.calls = []
        self.responses = []

        def start(patcher):
            self.addCleanup(patcher.stop)
            return patcher.start()

        start(patch.dict(job.os.environ, GRAFANA_HOST="grafana.example.test"))
        start(patch.object(job, "KUBE")).__truediv__.return_value.read_text.return_value = "fixture"
        self.admin = start(patch.object(job, "ADMIN"))
        self.admin.__truediv__.return_value.read_bytes.return_value = b"fixture"
        start(patch.object(job.time, "sleep"))
        start(patch.object(job.ssl, "create_default_context"))
        start(patch.object(job.http.client, "HTTPSConnection", self.connect))

    def connect(self, host, **kwargs):
        def record(method, path, body, headers):
            self.calls.append((host, method, path, json.loads(body) if body else None, headers))

        status, data = self.responses.pop(0)
        response = io.BytesIO(json.dumps(data).encode())
        response.status = status
        conn = Mock(request=record)
        conn.getresponse.return_value = response
        return conn

    def test_healthy_does_not_use_admin_or_write(self):
        self.responses = [(200, SECRET), (200, VIEWER)]
        job.reconcile()
        self.admin.__truediv__.assert_not_called()
        self.assertEqual([c[1] for c in self.calls], ["GET", "GET"])
        self.assertEqual(self.calls[1][4]["Authorization"], "Bearer old")

    def test_fresh_database_with_stale_or_absent_token(self):
        for initial in [[(200, SECRET), (401, {})], [(200, {"metadata": SECRET["metadata"]})]]:
            with self.subTest(requests=len(initial)):
                self.responses = initial + READY + [(201, ACCOUNT), (201, {"key": "new"}),
                                                    (200, VIEWER), (200, {})]
                job.reconcile()
                create, issue, verify, update = self.calls[-4:]
                self.assertEqual(create[1:4], ("POST", "/api/serviceaccounts",
                                              {"name": job.ACCOUNT, "role": "Viewer"}))
                self.assertEqual(issue[1:3], ("POST", "/api/serviceaccounts/4/tokens"))
                self.assertEqual(verify[4]["Authorization"], "Bearer new")
                self.assertEqual(update[:4], ("kubernetes.default.svc", "PATCH", job.SECRET,
                                              {"metadata": SECRET["metadata"],
                                               "data": {"token": job.encode(b"new")}}))
                self.assertEqual(update[4]["Content-Type"], "application/merge-patch+json")

    def test_revoked_or_interrupted_recovery_is_not_overwritten(self):
        self.responses = [(200, SECRET), (401, {}), (200, {"serviceAccounts": [ACCOUNT], "totalCount": 1})]
        with self.assertRaisesRegex(SystemExit, "Matching account"):
            job.reconcile()
        self.assertTrue(all(c[1] == "GET" for c in self.calls))

    def test_errors_are_not_treated_as_a_reset(self):
        for status, count in [(403, 1), (302, 1), (503, 3)]:
            self.responses = [(200, SECRET)] + [(status, {"error": "private"})] * count
            with self.assertRaisesRegex(SystemExit, f"HTTP {status}$"):
                job.reconcile()
            self.assertFalse(self.responses)
        self.admin.__truediv__.assert_not_called()

    def test_empty_dashboard_catalog_defers_creation(self):
        self.responses = [(200, SECRET), (401, {}), (200, MISSING), (200, [])]
        self.assertEqual(job.reconcile(), "Waiting for dashboard provisioning")
        self.assertEqual(self.calls[-1][2], "/api/search?type=dash-db&limit=1")
        self.assertTrue(all(c[1] == "GET" for c in self.calls))

    def test_failed_issuance_is_not_replayed(self):
        self.responses = [(200, SECRET), (401, {})] + READY + [(201, ACCOUNT), (503, {})]
        with self.assertRaisesRegex(SystemExit, "HTTP 503"):
            job.reconcile()

    def test_admin_rejection_stops_before_creation(self):
        self.responses = [(200, SECRET), (401, {}), (401, {"message": "private"})]
        with self.assertRaisesRegex(SystemExit, "HTTP 401$"):
            job.reconcile()
        self.assertTrue(self.calls[-1][4]["Authorization"].startswith("Basic "))
        self.assertTrue(all(c[1] == "GET" for c in self.calls))

    def test_transient_verification_failure_retries_the_same_token(self):
        self.responses = [(200, SECRET), (401, {})] + READY + [
            (201, ACCOUNT), (201, {"key": "new"}), (503, {}), (200, VIEWER), (200, {})]
        job.reconcile()
        self.assertEqual(self.calls[-3], self.calls[-2])
        self.assertEqual(self.calls[-2][4]["Authorization"], "Bearer new")
        self.assertEqual(self.calls[-1][1], "PATCH")

    def test_reject_wrong_role_or_permissions_before_publishing(self):
        for tail in [[(201, dict(ACCOUNT, role="Admin"))],
                     [(201, ACCOUNT), (201, {"key": "new"}), (200, {})],
                     [(201, ACCOUNT), (201, {"key": "new"}), (200, {**VIEWER, "dashboards:write": ["*"]})]]:
            self.responses = [(200, SECRET), (401, {})] + READY + tail
            with self.assertRaisesRegex(SystemExit, "Unexpected Grafana"):
                job.reconcile()
        self.assertFalse(any(c[1] == "PATCH" for c in self.calls))

    def test_concurrent_secret_change_wins(self):
        self.responses = [(200, SECRET), (401, {})] + READY + [
            (201, ACCOUNT), (201, {"key": "new"}), (200, VIEWER), (409, {})]
        with self.assertRaisesRegex(SystemExit, "HTTP 409"):
            job.reconcile()


if __name__ == "__main__":
    unittest.main()
