#!/usr/bin/env python3
"""Organize exported XCTAttachment screenshots into a clean output folder."""
import json
import shutil
import sys
from pathlib import Path


def find_manifest(export_dir):
    for name in ("manifest.json", "Manifest.json"):
        candidate = export_dir / name
        if candidate.exists():
            return candidate
    raise SystemExit(f"No manifest found in {export_dir}")


def collect_attachments(manifest):
    if isinstance(manifest, dict):
        manifest = manifest.get("attachments", manifest.get("data", manifest.get("tests", [])))
    if not isinstance(manifest, list):
        return []

    attachments = []
    for entry in manifest:
        if not isinstance(entry, dict):
            continue
        nested = entry.get("attachments")
        if isinstance(nested, list):
            attachments.extend(a for a in nested if isinstance(a, dict))
        elif "exportedFileName" in entry:
            attachments.append(entry)
    return attachments


def shot_name(attachment):
    suggested = attachment.get("suggestedHumanReadableName") or attachment.get("name")
    if not suggested:
        return None
    return Path(suggested).stem.split("_")[0]


def organize(export_dir, dest_dir, prefix=""):
    export_dir = Path(export_dir)
    dest_dir = Path(dest_dir)
    dest_dir.mkdir(parents=True, exist_ok=True)

    manifest_path = find_manifest(export_dir)
    manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    attachments = collect_attachments(manifest)

    copied = []
    for att in attachments:
        exported = att.get("exportedFileName")
        name = shot_name(att)
        if not exported or not name:
            continue
        src = export_dir / exported
        if not src.exists():
            continue
        ext = src.suffix or ".png"
        dst = dest_dir / f"{prefix}{name}{ext}"
        shutil.copy2(src, dst)
        copied.append(dst)
    return copied


def main():
    args = sys.argv[1:]
    prefix = ""
    if "--prefix" in args:
        i = args.index("--prefix")
        if i + 1 >= len(args):
            raise SystemExit("Usage: organize-screenshots.py <export-dir> <dest-dir> [--prefix name]")
        prefix = args[i + 1] + "-"
        del args[i:i + 2]

    if len(args) != 2:
        raise SystemExit("Usage: organize-screenshots.py <export-dir> <dest-dir> [--prefix name]")

    copied = organize(args[0], args[1], prefix=prefix)
    print(f"Organized {len(copied)} screenshot(s) into {args[1]}")


if __name__ == "__main__":
    main()
