import importlib.util
import io
import pathlib
import sys
import types
import unittest
import urllib.error
from unittest import mock

TOOLS_DIR = pathlib.Path(__file__).resolve().parent


def load_app_store_connect():
    # Stub jwt if pyjwt is not installed in the test environment
    injected = False
    if "jwt" not in sys.modules:
        sys.modules["jwt"] = types.ModuleType("jwt")
        injected = True
    try:
        spec = importlib.util.spec_from_file_location("app_store_connect", TOOLS_DIR / "app-store-connect.py")
        mod = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(mod)
        return mod
    finally:
        if injected:
            sys.modules.pop("jwt", None)


asc = load_app_store_connect()


class AppStoreConnectTests(unittest.TestCase):
    def test_select_editable_app_info_prefers_prepare_for_submission(self):
        infos = [
            {"id": "live-1", "attributes": {"appStoreState": "READY_FOR_SALE"}},
            {"id": "draft-2", "attributes": {"appStoreState": "PREPARE_FOR_SUBMISSION"}},
        ]
        self.assertEqual(asc.select_editable_app_info(infos)["id"], "draft-2")

    def test_select_editable_app_info_falls_back_to_first_when_only_live(self):
        infos = [
            {"id": "live-1", "attributes": {"appStoreState": "READY_FOR_SALE"}},
        ]
        self.assertEqual(asc.select_editable_app_info(infos)["id"], "live-1")

    def test_select_editable_app_info_raises_when_empty(self):
        with self.assertRaises(SystemExit):
            asc.select_editable_app_info([])


class ApplyReviewNotesTests(unittest.TestCase):
    def setUp(self):
        self._orig_api = asc.api
        self._orig_write = asc.write
        self.api_calls = []
        self.write_calls = []

    def tearDown(self):
        asc.api = self._orig_api
        asc.write = self._orig_write

    def _install(self, api_result=None, api_exc=None, write_exc=None):
        def fake_api(method, path, body=None, *, allow_statuses=()):
            self.api_calls.append({"method": method, "path": path, "body": body, "allow_statuses": allow_statuses})
            if api_exc is not None:
                raise api_exc
            return api_result

        def fake_write(method, path, body, label):
            self.write_calls.append({"method": method, "path": path, "body": body, "label": label})
            if write_exc is not None:
                raise write_exc
            return {}

        asc.api = fake_api
        asc.write = fake_write

    def test_existing_detail_patches_once_no_post(self):
        self._install(api_result={"data": {"id": "detail-1"}})
        asc.apply_review_notes("version-1")
        self.assertEqual(self.api_calls[0]["method"], "GET")
        self.assertEqual(self.api_calls[0]["path"], "/appStoreVersions/version-1/appStoreReviewDetail")
        self.assertEqual(self.api_calls[0]["allow_statuses"], (404,))
        self.assertEqual(len(self.write_calls), 1)
        call = self.write_calls[0]
        self.assertEqual(call["method"], "PATCH")
        self.assertEqual(call["path"], "/appStoreReviewDetails/detail-1")
        self.assertEqual(call["body"]["data"]["attributes"]["notes"], asc.REVIEW_NOTES)

    def test_get_none_posts_create(self):
        self._install(api_result=None)
        asc.apply_review_notes("version-1")
        self.assertEqual(len(self.write_calls), 1)
        call = self.write_calls[0]
        self.assertEqual(call["method"], "POST")
        self.assertEqual(call["path"], "/appStoreReviewDetails")
        self.assertEqual(call["body"]["data"]["relationships"]["appStoreVersion"]["data"]["id"], "version-1")
        self.assertEqual(call["body"]["data"]["attributes"]["notes"], asc.REVIEW_NOTES)

    def test_get_empty_posts_create(self):
        self._install(api_result={})
        asc.apply_review_notes("version-1")
        self.assertEqual(len(self.write_calls), 1)
        call = self.write_calls[0]
        self.assertEqual(call["method"], "POST")
        self.assertEqual(call["path"], "/appStoreReviewDetails")
        self.assertEqual(call["body"]["data"]["relationships"]["appStoreVersion"]["data"]["id"], "version-1")
        self.assertEqual(call["body"]["data"]["attributes"]["notes"], asc.REVIEW_NOTES)

    def test_patch_failure_propagates(self):
        self._install(api_result={"data": {"id": "detail-1"}}, write_exc=SystemExit("patch failed"))
        with self.assertRaises(SystemExit):
            asc.apply_review_notes("version-1")

    def test_get_failure_propagates(self):
        self._install(api_exc=SystemExit("get failed"))
        with self.assertRaises(SystemExit):
            asc.apply_review_notes("version-1")


class ApiAndDryRunTests(unittest.TestCase):
    def setUp(self):
        self._orig_token = asc._token
        asc._token = "test-token"

    def tearDown(self):
        asc._token = self._orig_token

    def test_api_404_allowed_returns_none(self):
        err = urllib.error.HTTPError(
            "https://api.appstoreconnect.apple.com/v1/test",
            404,
            "Not Found",
            {},
            io.BytesIO(b'{"errors": []}'),
        )
        with mock.patch.object(asc.urllib.request, "urlopen", side_effect=err):
            result = asc.api("GET", "/test", allow_statuses=(404,))
        self.assertIsNone(result)

    def test_api_500_not_allowed_raises_system_exit(self):
        err = urllib.error.HTTPError(
            "https://api.appstoreconnect.apple.com/v1/test",
            500,
            "Internal Server Error",
            {},
            io.BytesIO(b'{"errors": [{"title": "boom"}]}'),
        )
        with mock.patch.object(asc.urllib.request, "urlopen", side_effect=err):
            with self.assertRaises(SystemExit):
                asc.api("GET", "/test", allow_statuses=(404,))

    def test_api_200_returns_parsed_json(self):
        resp = mock.MagicMock()
        resp.__enter__.return_value.read.return_value = b'{"data": {"id": "app-1"}}'
        with mock.patch.object(asc.urllib.request, "urlopen", return_value=resp):
            result = asc.api("GET", "/apps")
        self.assertEqual(result, {"data": {"id": "app-1"}})

    @unittest.skipUnless(asc.DRY_RUN, "requires DRY_RUN=True")
    def test_dry_run_write_suppresses_api_call(self):
        with mock.patch.object(asc, "api", side_effect=AssertionError("api() should not be called in DRY_RUN")):
            result = asc.write("PATCH", "/x", {}, "label")
        self.assertEqual(result, {})


if __name__ == "__main__":
    unittest.main()
