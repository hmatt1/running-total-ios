import importlib.util
import json
import pathlib
import tempfile
import unittest

TOOLS_DIR = pathlib.Path(__file__).resolve().parent


def load_module(name, filename):
    spec = importlib.util.spec_from_file_location(name, TOOLS_DIR / filename)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


org = load_module("organize_screenshots", "organize-screenshots.py")


class OrganizeScreenshotsTests(unittest.TestCase):
    def test_organizes_nested_manifest(self):
        with tempfile.TemporaryDirectory() as tmp:
            export_dir = pathlib.Path(tmp) / "export"
            dest_dir = pathlib.Path(tmp) / "dest"
            export_dir.mkdir()
            (export_dir / "abc.png").write_bytes(b"png-bytes")
            manifest = [
                {
                    "testIdentifier": "ScreenshotTests/testCapture",
                    "attachments": [
                        {
                            "exportedFileName": "abc.png",
                            "suggestedHumanReadableName": "01-primary-canvas_0_1234.png",
                        }
                    ],
                }
            ]
            (export_dir / "manifest.json").write_text(json.dumps(manifest), encoding="utf-8")

            copied = org.organize(export_dir, dest_dir, prefix="iphone-")
            self.assertEqual(len(copied), 1)
            self.assertEqual(copied[0].name, "iphone-01-primary-canvas.png")
            self.assertEqual(copied[0].read_bytes(), b"png-bytes")


if __name__ == "__main__":
    unittest.main()
