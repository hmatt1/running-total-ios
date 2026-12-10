#!/usr/bin/env python3
"""One-time setup for fixed CI code signing for My Running Total.

Supports two modes:
  1. Reuse an existing Apple Distribution certificate on your account
     (RECOMMENDED if you already created one for Shortcut Launcher Widget):
       python3 Tools/setup-signing.py --reuse-cert-id <CERT_ID>
     This creates only the two App Store provisioning profiles for
     My Running Total (app + widget) and does NOT mint a duplicate cert.

  2. Create a new Apple Distribution certificate + both profiles:
       python3 Tools/setup-signing.py

Requires:
    pip install pyjwt cryptography
    openssl on PATH (only when minting a new certificate)

Environment variables:
    ASC_KEY_ID            App Store Connect API Key ID
    ASC_ISSUER_ID         App Store Connect API Issuer ID
    ASC_PRIVATE_KEY_PATH  Path to AuthKey_<KEY_ID>.p8
"""
import argparse
import base64
import json
import os
import secrets
import subprocess
import time
import urllib.error
import urllib.parse
import urllib.request

import jwt  # pip install pyjwt cryptography

API_BASE = "https://api.appstoreconnect.apple.com/v1"
APP_BUNDLE_ID = "com.hmatt1.myrunningtotal"
WIDGET_BUNDLE_ID = "com.hmatt1.myrunningtotal.Widget"

APP_PROFILE_NAME = "My Running Total App Store"
WIDGET_PROFILE_NAME = "My Running Total Widget App Store"

OUT_DIR = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), ".signing")
_token = None


def make_jwt():
    key_id = os.environ["ASC_KEY_ID"]
    issuer_id = os.environ.get("ASC_ISSUER_ID", "").strip()
    if "ASC_PRIVATE_KEY" in os.environ and os.environ["ASC_PRIVATE_KEY"].strip():
        private_key = os.environ["ASC_PRIVATE_KEY"]
    else:
        key_path = os.environ["ASC_PRIVATE_KEY_PATH"]
        with open(key_path) as f:
            private_key = f.read()
    now = int(time.time())
    payload = {"iat": now, "exp": now + 19 * 60, "aud": "appstoreconnect-v1"}
    if issuer_id:
        payload["iss"] = issuer_id
    else:
        payload["sub"] = "user"
    return jwt.encode(payload, private_key, algorithm="ES256", headers={"kid": key_id, "typ": "JWT"})


def api(method, path, body=None):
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
        detail = e.read().decode(errors="replace")
        raise SystemExit(f"{method} {url} -> {e.code}\n{detail}")


def run(*cmd):
    env = dict(os.environ, MSYS_NO_PATHCONV="1")
    subprocess.run(cmd, check=True, env=env)


def list_distribution_certificates():
    res = api("GET", "/certificates?filter[certificateType]=DISTRIBUTION,IOS_DISTRIBUTION&limit=50")
    return res.get("data", [])


def find_bundle_id(identifier):
    q = urllib.parse.urlencode({"filter[identifier]": identifier, "limit": 50})
    res = api("GET", f"/bundleIds?{q}")
    for b in res.get("data", []):
        if b["attributes"].get("identifier") == identifier:
            return b["id"]
    raise SystemExit(
        f"Bundle ID {identifier!r} not found in Apple Developer Portal.\n"
        "Create it first with App Groups (group.com.hmatt1.myrunningtotal) and "
        "iCloud/CloudKit (iCloud.com.hmatt1.myrunningtotal) enabled."
    )


def delete_profile_if_exists(name):
    q = urllib.parse.urlencode({"filter[name]": name, "limit": 50})
    res = api("GET", f"/profiles?{q}")
    for p in res.get("data", []):
        if p["attributes"].get("name") == name:
            print(f"Deleting existing profile {name!r} (id={p['id']})...")
            api("DELETE", f"/profiles/{p['id']}")


def create_profile(name, bundle_id, certificate_id):
    delete_profile_if_exists(name)
    print(f"Creating profile {name!r}...")
    result = api("POST", "/profiles", {
        "data": {
            "type": "profiles",
            "attributes": {"name": name, "profileType": "IOS_APP_STORE"},
            "relationships": {
                "bundleId": {"data": {"type": "bundleIds", "id": bundle_id}},
                "certificates": {"data": [{"type": "certificates", "id": certificate_id}]},
            },
        }
    })
    profile = result["data"]
    print(f"  created id={profile['id']}  uuid={profile['attributes'].get('uuid')}\n")
    return profile["attributes"]["profileContent"]


def create_certificate(csr_pem):
    print("Requesting Apple Distribution certificate...")
    result = api("POST", "/certificates", {
        "data": {
            "type": "certificates",
            "attributes": {"certificateType": "DISTRIBUTION", "csrContent": csr_pem},
        }
    })
    cert = result["data"]
    print(f"  created id={cert['id']}\n")
    return cert["id"], cert["attributes"]["certificateContent"]


def main():
    parser = argparse.ArgumentParser(description="Create CI signing assets for My Running Total.")
    parser.add_argument(
        "--reuse-cert-id",
        help="Existing Apple Distribution certificate ID to bind the new profiles to (avoids minting a duplicate cert).",
    )
    parser.add_argument(
        "--list-certs",
        action="store_true",
        help="List existing Distribution certificates on this account and exit.",
    )
    args = parser.parse_args()

    if "ASC_KEY_ID" not in os.environ or (
        "ASC_PRIVATE_KEY" not in os.environ and "ASC_PRIVATE_KEY_PATH" not in os.environ
    ):
        raise SystemExit("Missing ASC_KEY_ID and either ASC_PRIVATE_KEY or ASC_PRIVATE_KEY_PATH.")

    existing_certs = list_distribution_certificates()
    if args.list_certs:
        for c in existing_certs:
            attrs = c["attributes"]
            print(f"{c['id']}  {attrs.get('displayName')}  expires={attrs.get('expirationDate')}")
        return

    os.makedirs(OUT_DIR, exist_ok=True)
    p12_b64_path = None
    p12_password = None

    if args.reuse_cert_id:
        cert_id = args.reuse_cert_id
        print(f"Reusing existing Apple Distribution certificate id={cert_id}\n")
    else:
        if existing_certs:
            print("WARNING: Existing Distribution certificate(s) found on this account:")
            for c in existing_certs:
                print(f"  {c['id']}  {c['attributes'].get('displayName')}")
            print("Tip: re-run with --reuse-cert-id <ID> to reuse your existing P12 secret.\n")

        key_path = os.path.join(OUT_DIR, "distribution.key")
        csr_path = os.path.join(OUT_DIR, "distribution.csr")
        cer_path = os.path.join(OUT_DIR, "distribution.cer")
        pem_path = os.path.join(OUT_DIR, "distribution.pem")
        p12_path = os.path.join(OUT_DIR, "distribution.p12")

        run("openssl", "genrsa", "-out", key_path, "2048")
        run("openssl", "req", "-new", "-key", key_path, "-out", csr_path,
            "-subj", "/CN=My Running Total CI Distribution")
        with open(csr_path) as f:
            csr_pem = f.read()

        cert_id, cert_content_b64 = create_certificate(csr_pem)
        with open(cer_path, "wb") as f:
            f.write(base64.b64decode(cert_content_b64))
        run("openssl", "x509", "-inform", "DER", "-in", cer_path, "-out", pem_path)

        p12_password = secrets.token_urlsafe(24)
        run("openssl", "pkcs12", "-export", "-legacy",
            "-inkey", key_path, "-in", pem_path,
            "-out", p12_path, "-passout", f"pass:{p12_password}")

        with open(p12_path, "rb") as f:
            p12_b64 = base64.b64encode(f.read()).decode()
        p12_b64_path = os.path.join(OUT_DIR, "distribution.p12.b64")
        with open(p12_b64_path, "w") as f:
            f.write(p12_b64)
        p12_pw_path = os.path.join(OUT_DIR, "distribution.p12.password.txt")
        with open(p12_pw_path, "w") as f:
            f.write(p12_password)

    app_bundle_id = find_bundle_id(APP_BUNDLE_ID)
    widget_bundle_id = find_bundle_id(WIDGET_BUNDLE_ID)

    app_profile_b64 = create_profile(APP_PROFILE_NAME, app_bundle_id, cert_id)
    widget_profile_b64 = create_profile(WIDGET_PROFILE_NAME, widget_bundle_id, cert_id)

    app_profile_path = os.path.join(OUT_DIR, "app.mobileprovision.b64")
    widget_profile_path = os.path.join(OUT_DIR, "widget.mobileprovision.b64")
    with open(app_profile_path, "w") as f:
        f.write(app_profile_b64)
    with open(widget_profile_path, "w") as f:
        f.write(widget_profile_b64)

    print("Signing assets written to .signing/. Set GitHub secrets and delete .signing/.")


if __name__ == "__main__":
    main()
