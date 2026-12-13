import importlib.util
import pathlib
import unittest

TOOLS_DIR = pathlib.Path(__file__).resolve().parent


def load_module(name, filename):
    spec = importlib.util.spec_from_file_location(name, TOOLS_DIR / filename)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


rs = load_module("resolve_simulator", "resolve-simulator.py")


class ResolveSimulatorTests(unittest.TestCase):
    def test_prefers_iphone_13_pro_max_for_app_store_dimensions(self):
        devices = [
            {"name": "iPhone 13 Pro Max", "identifier": "com.apple.CoreSimulator.SimDeviceType.iPhone-13-Pro-Max"},
            {"name": "iPhone 17 Pro Max", "identifier": "com.apple.CoreSimulator.SimDeviceType.iPhone-17-Pro-Max"},
        ]
        self.assertEqual(rs.find_iphone_pro_max(devices)["name"], "iPhone 13 Pro Max")

    def test_falls_back_to_newest_pro_max(self):
        devices = [
            {"name": "iPhone 15 Pro Max", "identifier": "com.apple.CoreSimulator.SimDeviceType.iPhone-15-Pro-Max"},
            {"name": "iPhone 17 Pro Max", "identifier": "com.apple.CoreSimulator.SimDeviceType.iPhone-17-Pro-Max"},
        ]
        self.assertEqual(rs.find_iphone_pro_max(devices)["name"], "iPhone 17 Pro Max")

    def test_picks_newest_ipad_pro_and_runtime(self):
        devices = [
            {"name": "iPad Pro (12.9-inch) (5th generation)", "identifier": "com.apple.CoreSimulator.SimDeviceType.iPad-Pro-12-9-inch-5th-generation"},
            {"name": "iPad Pro 13-inch (M4)", "identifier": "com.apple.CoreSimulator.SimDeviceType.iPad-Pro-13-inch-M4"},
        ]
        self.assertEqual(rs.find_ipad_pro(devices)["name"], "iPad Pro 13-inch (M4)")

        runtimes = [
            {"name": "iOS 26.0", "version": "26.0", "identifier": "com.apple.CoreSimulator.SimRuntime.iOS-26-0", "isAvailable": True},
            {"name": "iOS 27.9", "version": "27.9", "identifier": "com.apple.CoreSimulator.SimRuntime.iOS-27-9", "isAvailable": True},
            {"name": "iOS 27.10", "version": "27.10", "identifier": "com.apple.CoreSimulator.SimRuntime.iOS-27-10", "isAvailable": True},
            {"name": "iOS 28.0", "version": "28.0", "identifier": "com.apple.CoreSimulator.SimRuntime.iOS-28-0", "isAvailable": False},
        ]
        self.assertEqual(rs.find_latest_ios_runtime(runtimes)["version"], "27.10")

    def test_filters_devicetypes_to_runtime_supported_devices(self):
        devices = [
            {"name": "iPhone 13 Pro Max", "identifier": "com.apple.CoreSimulator.SimDeviceType.iPhone-13-Pro-Max"},
            {"name": "iPhone 17 Pro Max", "identifier": "com.apple.CoreSimulator.SimDeviceType.iPhone-17-Pro-Max"},
        ]
        runtime = {
            "name": "iOS 27.0",
            "version": "27.0",
            "identifier": "com.apple.CoreSimulator.SimRuntime.iOS-27-0",
            "isAvailable": True,
            "supportedDeviceTypes": [
                {"identifier": "com.apple.CoreSimulator.SimDeviceType.iPhone-17-Pro-Max"},
            ],
        }
        supported = rs.filter_supported_devicetypes(devices, runtime)
        self.assertEqual(rs.find_iphone_pro_max(supported)["name"], "iPhone 17 Pro Max")


if __name__ == "__main__":
    unittest.main()
