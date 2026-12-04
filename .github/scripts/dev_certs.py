"""List or revoke the Apple Development certificates Xcode creates per CI run.

Each runner starts with an empty keychain, so `-allowProvisioningUpdates` creates a
new "Apple Development: Created via API" certificate every run. The account limit is
then reached and archives fail. This script snapshots the certificate ids before the
archive and revokes only the ones created during this run.

usage: dev_certs.py snapshot FILE | dev_certs.py revoke-new FILE
Env: ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_PATH
"""
import json, os, sys, time
import jwt, requests

API = "https://api.appstoreconnect.apple.com/v1/certificates"


def token():
    key = open(os.environ["ASC_KEY_PATH"]).read()
    now = int(time.time())
    return jwt.encode(
        {"iss": os.environ["ASC_ISSUER_ID"], "iat": now, "exp": now + 600, "aud": "appstoreconnect-v1"},
        key, algorithm="ES256", headers={"kid": os.environ["ASC_KEY_ID"], "typ": "JWT"})


def dev_certs(h):
    r = requests.get(API, headers=h, params={"filter[certificateType]": "DEVELOPMENT", "limit": 200}, timeout=60)
    r.raise_for_status()
    return {c["id"]: c["attributes"]["name"] for c in r.json()["data"]}


def main():
    mode, path = sys.argv[1], sys.argv[2]
    h = {"Authorization": "Bearer " + token()}
    current = dev_certs(h)
    if mode == "snapshot":
        json.dump(sorted(current), open(path, "w"))
        print(f"{len(current)} development certificates before archive")
        return
    before = set(json.load(open(path)))
    for cid, name in current.items():
        if cid not in before and name == "Apple Development: Created via API":
            r = requests.delete(f"{API}/{cid}", headers=h, timeout=60)
            print(f"revoke {cid}: HTTP {r.status_code}")


main()
