#!/usr/bin/env python3
"""Sync App Store Connect listing copy for My Running Total.

Dry-run by default; pass --apply to write changes.
"""
import json
import os
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

import jwt  # pip install pyjwt cryptography

API_BASE = "https://api.appstoreconnect.apple.com/v1"
BUNDLE_ID = "com.hmatt1.myrunningtotal"
LOCALE = "en-US"
DRY_RUN = "--apply" not in sys.argv

NAME = "My Running Total"
SUBTITLE = "Fast Minimalist Number Tally"
PROMOTIONAL_TEXT = (
    "Log numbers and maintain running sums in under three seconds. "
    "Supports multiple counters, widgets, Control Center, Siri, and iCloud sync."
)
DESCRIPTION = (
    "My Running Total is a minimalist utility built to log numbers and maintain "
    "running sums with zero friction.\n\n"
    "• Instant entry: Opens directly to your last counter with a custom numeric keypad ready.\n"
    "• Multiple counters: Track water intake, expenses, miles, reps, or anything else with custom units, decimal precision, targets, and accent colors.\n"
    "• Flexible reset cadences: Keep lifetime totals or reset Daily, Weekly, or Monthly while preserving your full history.\n"
    "• Full ledger & undo: Review, backdate, edit, or delete entries with instant recalculation.\n"
    "• Widgets & Control Center: Log quick presets silently from your Home Screen, Lock Screen, or Control Center.\n"
    "• Shortcuts, Siri & Action Button: Automate entries with Apple Pay, voice commands, and Shortcuts.\n"
    "• Private & offline-first: Exact base-10 Decimal math, private iCloud sync, CSV/JSON export, and zero third-party tracking."
)
KEYWORDS = "counter,tally,running total,sum,calculator,ledger,tracker,budget,water,habit,widget,shortcuts"
COPYRIGHT = "2026 Matt"
PRIVACY_POLICY_URL = "https://hmatt1.github.io/running-total-ios/"
SUPPORT_URL = "https://hmatt1.github.io/running-total-ios/support/"
MARKETING_URL = "https://hmatt1.github.io/running-total-ios/"
REVIEW_NOTES = (
    "My Running Total is a free, offline-first utility with no account login required. "
    "Data is stored locally via SwiftData and optionally synced via the user's private iCloud account."
)

AGE_RATING_ATTRIBUTES = {
    "advertising": False,
    "ageAssurance": False,
    "alcoholTobaccoOrDrugUseOrReferences": "NONE",
    "contests": "NONE",
    "gambling": False,
    "gamblingSimulated": "NONE",
    "gunsOrOtherWeapons": "NONE",
    "healthOrWellnessTopics": False,
    "horrorOrFearThemes": "NONE",
    "lootBox": False,
    "matureOrSuggestiveThemes": "NONE",
    "medicalOrTreatmentInformation": "NONE",
    "messagingAndChat": False,
    "parentalControls": False,
    "profanityOrCrudeHumor": "NONE",
    "sexualContentGraphicAndNudity": "NONE",
    "sexualContentOrNudity": "NONE",
    "socialMedia": False,
    "unrestrictedWebAccess": False,
    "userGeneratedContent": False,
    "violenceCartoonOrFantasy": "NONE",
    "violenceRealistic": "NONE",
    "violenceRealisticProlongedGraphicOrSadistic": "NONE",
}

_token = None


def make_jwt():
    with open(os.environ["ASC_PRIVATE_KEY_PATH"]) as f:
        private_key = f.read()
    now = int(time.time())
    payload = {
        "iat": now,
        "exp": now + 19 * 60,
        "aud": "appstoreconnect-v1",
    }
    issuer_id = os.environ.get("ASC_ISSUER_ID", "").strip()
    if issuer_id:
        payload["iss"] = issuer_id
    else:
        payload["sub"] = "user"
    return jwt.encode(payload, private_key, algorithm="ES256", headers={"kid": os.environ["ASC_KEY_ID"], "typ": "JWT"})


def api(method, path, body=None, *, allow_statuses=()):
    global _token
    if _token is None:
        _token = make_jwt()
    url = path if path.startswith("http") else f"{API_BASE}{path}"
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(url, data=data, method=method)
    req.add_header("Authorization", f"Bearer {_token}")
    if data is not None:
        req.add_header("Content-Type", "application/json")
    try:
        with urllib.request.urlopen(req) as resp:
            raw = resp.read()
            return json.loads(raw) if raw else {}
    except urllib.error.HTTPError as e:
        if e.code in allow_statuses:
            e.read()
            return None
        raise SystemExit(f"{method} {url} -> {e.code}\n{e.read().decode(errors='replace')}")


def write(method, path, body, label):
    if DRY_RUN:
        print(f"[DRY RUN] Would {method} {path} ({label})")
        return {}
    print(f"Applying: {label} ({method} {path})")
    return api(method, path, body)


def find_app():
    q = urllib.parse.urlencode({"filter[bundleId]": BUNDLE_ID})
    res = api("GET", f"/apps?{q}")
    if not res.get("data"):
        raise SystemExit(f"App {BUNDLE_ID} not found in App Store Connect.")
    return res["data"][0]["id"]


EDITABLE_STATES = (
    "PREPARE_FOR_SUBMISSION",
    "DEVELOPER_REJECTED",
    "REJECTED",
    "WAITING_FOR_REVIEW",
    "IN_REVIEW",
)


def select_editable_app_info(infos):
    if not infos:
        raise SystemExit("No appInfo records found in App Store Connect.")
    for info in infos:
        if info.get("attributes", {}).get("appStoreState") in EDITABLE_STATES:
            return info
    return infos[0]


def apply_review_notes(version_id):
    detail = api("GET", f"/appStoreVersions/{version_id}/appStoreReviewDetail", allow_statuses=(404,))
    detail_id = detail["data"]["id"] if detail and detail.get("data") and detail["data"].get("id") else None
    if detail_id:
        write("PATCH", f"/appStoreReviewDetails/{detail_id}", {"data": {"type": "appStoreReviewDetails", "id": detail_id, "attributes": {"notes": REVIEW_NOTES}}}, "update review notes")
    else:
        write("POST", "/appStoreReviewDetails", {"data": {"type": "appStoreReviewDetails", "attributes": {"notes": REVIEW_NOTES}, "relationships": {"appStoreVersion": {"data": {"type": "appStoreVersions", "id": version_id}}}}}, "create review notes")


def main():
    missing = [v for v in ("ASC_KEY_ID", "ASC_PRIVATE_KEY_PATH") if v not in os.environ]
    if missing:
        raise SystemExit(f"Missing environment variable(s): {', '.join(missing)}")

    app_id = find_app()
    infos = api("GET", f"/apps/{app_id}/appInfos").get("data", [])
    app_info_id = select_editable_app_info(infos)["id"]

    locs = api("GET", f"/appInfos/{app_info_id}/appInfoLocalizations").get("data", [])
    existing = next((l for l in locs if l["attributes"].get("locale") == LOCALE), None)
    attrs = {"name": NAME, "subtitle": SUBTITLE, "privacyPolicyUrl": PRIVACY_POLICY_URL}
    if existing:
        write("PATCH", f"/appInfoLocalizations/{existing['id']}",
              {"data": {"type": "appInfoLocalizations", "id": existing["id"], "attributes": attrs}},
              "update app info localization")

    age = api("GET", f"/appInfos/{app_info_id}/ageRatingDeclaration")["data"]["id"]
    write("PATCH", f"/ageRatingDeclarations/{age}",
          {"data": {"type": "ageRatingDeclarations", "id": age, "attributes": AGE_RATING_ATTRIBUTES}},
          "set age rating")

    write("PATCH", f"/appInfos/{app_info_id}",
          {"data": {
              "type": "appInfos",
              "id": app_info_id,
              "relationships": {
                  "primaryCategory": {"data": {"type": "appCategories", "id": "UTILITIES"}},
                  "secondaryCategory": {"data": {"type": "appCategories", "id": "PRODUCTIVITY"}},
              },
          }},
          "set primary (Utilities) and secondary (Productivity) categories")

    versions = api("GET", f"/apps/{app_id}/appStoreVersions").get("data", [])
    editable = next((v for v in versions if v["attributes"].get("appStoreState") in (
        "PREPARE_FOR_SUBMISSION", "DEVELOPER_REJECTED", "REJECTED")), None)
    if not editable:
        raise SystemExit("No editable App Store version found.")
    version_id = editable["id"]

    vlocs = api("GET", f"/appStoreVersions/{version_id}/appStoreVersionLocalizations").get("data", [])
    vexisting = next((l for l in vlocs if l["attributes"].get("locale") == LOCALE), None)
    vattrs = {
        "description": DESCRIPTION,
        "keywords": KEYWORDS,
        "promotionalText": PROMOTIONAL_TEXT,
        "supportUrl": SUPPORT_URL,
        "marketingUrl": MARKETING_URL,
    }
    if vexisting:
        write("PATCH", f"/appStoreVersionLocalizations/{vexisting['id']}",
              {"data": {"type": "appStoreVersionLocalizations", "id": vexisting["id"], "attributes": vattrs}},
              "update version metadata")
    write("PATCH", f"/appStoreVersions/{version_id}",
          {"data": {"type": "appStoreVersions", "id": version_id, "attributes": {"copyright": COPYRIGHT}}},
          "update copyright")

    apply_review_notes(version_id)


if __name__ == "__main__":
    main()
