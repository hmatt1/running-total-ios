#!/usr/bin/env python3
"""Upload App Store screenshots to App Store Connect.

Dry-run by default; pass --apply to upload.
"""
import argparse
import hashlib
import importlib.util
import pathlib
import struct
import sys
import urllib.error
import urllib.request

TOOLS_DIR = pathlib.Path(__file__).resolve().parent


def _load_asc():
    spec = importlib.util.spec_from_file_location("app_store_connect", TOOLS_DIR / "app-store-connect.py")
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


DISPLAY_TYPE_BY_DIMENSIONS = {
    (1284, 2778): "APP_IPHONE_65",
    (2778, 1284): "APP_IPHONE_65",
    (1242, 2688): "APP_IPHONE_65",
    (2688, 1242): "APP_IPHONE_65",
    (1290, 2796): "APP_IPHONE_67",
    (2796, 1290): "APP_IPHONE_67",
    (1320, 2868): "APP_IPHONE_67",
    (2868, 1320): "APP_IPHONE_67",
    (2064, 2752): "APP_IPAD_PRO_3GEN_129",
    (2752, 2064): "APP_IPAD_PRO_3GEN_129",
    (2048, 2732): "APP_IPAD_PRO_3GEN_129",
    (2732, 2048): "APP_IPAD_PRO_3GEN_129",
}


def png_dimensions(path):
    with open(path, "rb") as f:
        header = f.read(24)
    if len(header) < 24 or header[:8] != b"\x89PNG\r\n\x1a\n":
        raise ValueError(f"Not a valid PNG file: {path}")
    return struct.unpack(">II", header[16:24])


def display_type_for_png(path):
    dims = png_dimensions(path)
    display_type = DISPLAY_TYPE_BY_DIMENSIONS.get(dims)
    if not display_type:
        raise ValueError(f"Unsupported App Store screenshot dimensions {dims[0]}x{dims[1]} for {path}")
    return display_type


def group_screenshots_by_display_type(root_dir):
    root = pathlib.Path(root_dir)
    pngs = sorted(p for p in root.rglob("*.png") if p.is_file())
    if not pngs:
        raise SystemExit(f"No PNG screenshots found under {root}")
    grouped = {}
    for p in pngs:
        dt = display_type_for_png(p)
        grouped.setdefault(dt, []).append(p)
    for dt in grouped:
        grouped[dt].sort(key=lambda p: p.name)
    return grouped


def upload_chunk(op, raw_bytes):
    offset = op["offset"]
    length = op["length"]
    chunk = raw_bytes[offset : offset + length]
    req = urllib.request.Request(op["url"], data=chunk, method=op["method"])
    for header in op.get("requestHeaders", []):
        req.add_header(header["name"], header["value"])
    try:
        with urllib.request.urlopen(req) as resp:
            resp.read()
    except urllib.error.HTTPError as e:
        raise SystemExit(f"Upload chunk {op['method']} {op['url']} -> {e.code}\n{e.read().decode(errors='replace')}")


def upload_set(asc, localization_id, display_type, files, *, dry_run):
    sets = asc.api("GET", f"/appStoreVersionLocalizations/{localization_id}/appScreenshotSets").get("data", [])
    existing_set = next(
        (s for s in sets if s.get("attributes", {}).get("screenshotDisplayType") == display_type),
        None,
    )

    if dry_run:
        action = f"reuse set {existing_set['id']}" if existing_set else "create set"
        print(f"[DRY RUN] {display_type}: would {action} and upload {len(files)} file(s): {[f.name for f in files]}")
        return

    if existing_set:
        set_id = existing_set["id"]
        print(f"Using existing screenshot set {set_id} ({display_type})")
    else:
        created = asc.api(
            "POST",
            "/appScreenshotSets",
            {
                "data": {
                    "type": "appScreenshotSets",
                    "attributes": {"screenshotDisplayType": display_type},
                    "relationships": {
                        "appStoreVersionLocalization": {
                            "data": {"type": "appStoreVersionLocalizations", "id": localization_id}
                        }
                    },
                }
            },
        )
        set_id = created["data"]["id"]
        print(f"Created screenshot set {set_id} ({display_type})")

    existing_shots = asc.api("GET", f"/appScreenshotSets/{set_id}/appScreenshots").get("data", [])
    for shot in existing_shots:
        shot_id = shot["id"]
        print(f"Deleting existing screenshot {shot_id}")
        asc.api("DELETE", f"/appScreenshots/{shot_id}")

    for path in files:
        raw = path.read_bytes()
        checksum = hashlib.md5(raw).hexdigest()
        print(f"Reserving {path.name} ({len(raw)} bytes) in {display_type}")
        reserved = asc.api(
            "POST",
            "/appScreenshots",
            {
                "data": {
                    "type": "appScreenshots",
                    "attributes": {"fileName": path.name, "fileSize": len(raw)},
                    "relationships": {
                        "appScreenshotSet": {"data": {"type": "appScreenshotSets", "id": set_id}}
                    },
                }
            },
        )
        shot_id = reserved["data"]["id"]
        ops = reserved["data"]["attributes"].get("uploadOperations", [])
        for op in ops:
            upload_chunk(op, raw)
        asc.api(
            "PATCH",
            f"/appScreenshots/{shot_id}",
            {
                "data": {
                    "type": "appScreenshots",
                    "id": shot_id,
                    "attributes": {"uploaded": True, "sourceFileChecksum": checksum},
                }
            },
        )
        print(f"Committed {path.name} ({shot_id})")


def main(argv=None):
    parser = argparse.ArgumentParser(description="Upload screenshots to App Store Connect.")
    parser.add_argument("screenshots_dir", help="Directory containing extracted PNG screenshots")
    parser.add_argument("--apply", action="store_true", help="Actually upload screenshots (default is dry-run)")
    args = parser.parse_args(argv)

    asc = _load_asc()
    grouped = group_screenshots_by_display_type(args.screenshots_dir)

    app_id = asc.find_app()
    versions = asc.api("GET", f"/apps/{app_id}/appStoreVersions").get("data", [])
    editable = next(
        (v for v in versions if v["attributes"].get("appStoreState") in (
            "PREPARE_FOR_SUBMISSION", "DEVELOPER_REJECTED", "REJECTED"
        )),
        None,
    )
    if not editable:
        raise SystemExit("No editable App Store version found.")

    vlocs = asc.api("GET", f"/appStoreVersions/{editable['id']}/appStoreVersionLocalizations").get("data", [])
    vloc = next((l for l in vlocs if l["attributes"].get("locale") == asc.LOCALE), None)
    if not vloc:
        raise SystemExit(f"No App Store version localization found for {asc.LOCALE}.")

    for display_type, files in sorted(grouped.items()):
        upload_set(asc, vloc["id"], display_type, files, dry_run=not args.apply)


if __name__ == "__main__":
    main()
