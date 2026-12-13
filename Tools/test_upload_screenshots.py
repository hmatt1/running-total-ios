import importlib.util
import pathlib
import struct
import tempfile
import unittest
from unittest import mock

TOOLS_DIR = pathlib.Path(__file__).resolve().parent


def load_module(name, filename):
    spec = importlib.util.spec_from_file_location(name, TOOLS_DIR / filename)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


us = load_module("upload_screenshots", "upload-screenshots.py")


def make_fake_png(path, width, height):
    header = b"\x89PNG\r\n\x1a\n" + b"\x00\x00\x00\x0dIHDR" + struct.pack(">II", width, height) + b"\x08\x02\x00\x00\x00"
    pathlib.Path(path).write_bytes(header)


class UploadScreenshotsTests(unittest.TestCase):
    def test_groups_iphone_65_and_ipad_13_screenshots_in_order(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = pathlib.Path(tmp)
            (root / "iphone").mkdir()
            (root / "ipad").mkdir()
            make_fake_png(root / "iphone" / "02-second.png", 1284, 2778)
            make_fake_png(root / "iphone" / "01-first.png", 1284, 2778)
            make_fake_png(root / "ipad" / "01-ipad.png", 2064, 2752)

            grouped = us.group_screenshots_by_display_type(root)
            self.assertEqual(set(grouped.keys()), {"APP_IPHONE_65", "APP_IPAD_PRO_3GEN_129"})
            self.assertEqual([p.name for p in grouped["APP_IPHONE_65"]], ["01-first.png", "02-second.png"])
            self.assertEqual([p.name for p in grouped["APP_IPAD_PRO_3GEN_129"]], ["01-ipad.png"])

    def test_rejects_unsupported_dimensions(self):
        with tempfile.TemporaryDirectory() as tmp:
            p = pathlib.Path(tmp) / "bad.png"
            make_fake_png(p, 500, 500)
            with self.assertRaises(ValueError):
                us.display_type_for_png(p)

    def test_upload_set_creates_deletes_and_commits(self):
        with tempfile.TemporaryDirectory() as tmp:
            p = pathlib.Path(tmp) / "01-primary.png"
            make_fake_png(p, 1284, 2778)

            fake_asc = mock.MagicMock()
            fake_asc.api.side_effect = [
                {"data": []},  # GET appScreenshotSets
                {"data": {"id": "set-1"}},  # POST appScreenshotSets
                {"data": [{"id": "old-shot"}]},  # GET appScreenshots
                {},  # DELETE old-shot
                {
                    "data": {
                        "id": "new-shot",
                        "attributes": {
                            "uploadOperations": [
                                {
                                    "method": "PUT",
                                    "url": "https://upload.example/part1",
                                    "offset": 0,
                                    "length": p.stat().st_size,
                                    "requestHeaders": [{"name": "Content-Type", "value": "image/png"}],
                                }
                            ]
                        },
                    }
                },  # POST appScreenshots
                {},  # PATCH appScreenshots
            ]

            with mock.patch.object(us, "upload_chunk") as mock_chunk:
                us.upload_set(fake_asc, "loc-1", "APP_IPHONE_65", [p], dry_run=False)

            mock_chunk.assert_called_once()
            self.assertEqual(fake_asc.api.call_args_list[1].args[:2], ("POST", "/appScreenshotSets"))
            self.assertEqual(fake_asc.api.call_args_list[3].args[:2], ("DELETE", "/appScreenshots/old-shot"))
            self.assertEqual(fake_asc.api.call_args_list[5].args[:2], ("PATCH", "/appScreenshots/new-shot"))
            patch_body = fake_asc.api.call_args_list[5].args[2]
            self.assertTrue(patch_body["data"]["attributes"]["uploaded"])
            self.assertEqual(len(patch_body["data"]["attributes"]["sourceFileChecksum"]), 32)


if __name__ == "__main__":
    unittest.main()
