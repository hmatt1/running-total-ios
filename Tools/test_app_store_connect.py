import importlib.util
import pathlib
import sys
import types
import unittest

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


if __name__ == "__main__":
    unittest.main()
