#!/usr/bin/env python3
"""Resolve iOS Simulator device types and runtime for screenshot capture."""
import json
import subprocess
import sys


def simctl_json(*args):
    result = subprocess.run(["xcrun", "simctl", "list", *args, "-j"], capture_output=True, text=True, check=True)
    return json.loads(result.stdout)


def newest(candidates, key):
    if not candidates:
        return None
    return sorted(candidates, key=key)[-1]


def find_iphone_pro_max(devicetypes):
    for t in devicetypes:
        if t["name"] == "iPhone 13 Pro Max":
            return t
    return newest(
        [t for t in devicetypes if "iPhone" in t["name"] and "Pro Max" in t["name"]],
        key=lambda t: t["identifier"],
    )


def find_ipad_pro(devicetypes):
    return newest(
        [t for t in devicetypes if "iPad Pro" in t["name"]],
        key=lambda t: t["identifier"],
    )


def _version_key(version_str):
    parts = []
    for seg in str(version_str).split("."):
        try:
            parts.append(int(seg))
        except ValueError:
            parts.append(0)
    return tuple(parts)


def find_latest_ios_runtime(runtimes):
    return newest(
        [r for r in runtimes if r["name"].startswith("iOS") and r.get("isAvailable", True)],
        key=lambda r: _version_key(r.get("version", "")),
    )


def filter_supported_devicetypes(devicetypes, runtime):
    supported = runtime.get("supportedDeviceTypes") if runtime else None
    if not supported:
        return devicetypes
    supported_ids = {t["identifier"] for t in supported if "identifier" in t}
    filtered = [t for t in devicetypes if t.get("identifier") in supported_ids]
    return filtered or devicetypes


def main():
    runtimes = simctl_json("runtimes")["runtimes"]
    runtime = find_latest_ios_runtime(runtimes)
    if not runtime:
        print("Could not resolve an iOS simulator runtime.", file=sys.stderr)
        sys.exit(1)

    devicetypes = filter_supported_devicetypes(
        simctl_json("devicetypes")["devicetypes"],
        runtime,
    )
    iphone = find_iphone_pro_max(devicetypes)
    ipad = find_ipad_pro(devicetypes)
    if not iphone or not ipad:
        print("Could not resolve a simulator device type.", file=sys.stderr)
        sys.exit(1)

    print(f"IPHONE_TYPE={iphone['identifier']}")
    print(f"IPAD_TYPE={ipad['identifier']}")
    print(f"RUNTIME={runtime['identifier']}")


if __name__ == "__main__":
    main()
