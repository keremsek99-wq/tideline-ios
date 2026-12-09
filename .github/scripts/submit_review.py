"""Create (or reuse) an App Store version, attach a build, set the release notes and submit it for review.

Runs from .github/workflows/submit-review.yml through the App Store Connect API, so it needs no browser.
It stops without changing anything when another version is still in review or waiting for release.

Env: ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_PATH, APP_ID, VERSION, BUILD
"""
import os, re, sys, time
import jwt, requests

BASE = "https://api.appstoreconnect.apple.com"
APP_ID = os.environ.get("APP_ID", "6842891956")
VERSION = os.environ["VERSION"]
BUILD = os.environ["BUILD"]

WHATS_NEW = """Tide duel, every day: five new rounds each morning, the same for everyone. Two tasks, one tide: which stays dry longer? Share your score and keep your run of days going.

An optional 9:00 reminder when the new duel is up.

Horizons shorter than a month now say so instead of reading "now"."""
assert not any(c in WHATS_NEW for c in "<>"), "App Store Connect treats < and > as markup"

BUSY = {"WAITING_FOR_REVIEW", "IN_REVIEW", "PENDING_DEVELOPER_RELEASE", "PENDING_APPLE_RELEASE",
        "PROCESSING_FOR_APP_STORE", "WAITING_FOR_EXPORT_COMPLIANCE", "ACCEPTED"}
EDITABLE = {"PREPARE_FOR_SUBMISSION", "DEVELOPER_REJECTED", "REJECTED", "METADATA_REJECTED", "INVALID_BINARY"}


def token():
    key = open(os.environ["ASC_KEY_PATH"]).read()
    now = int(time.time())
    return jwt.encode({"iss": os.environ["ASC_ISSUER_ID"], "iat": now, "exp": now + 1200, "aud": "appstoreconnect-v1"},
                      key, algorithm="ES256", headers={"kid": os.environ["ASC_KEY_ID"], "typ": "JWT"})


H = {"Authorization": "Bearer " + token(), "Content-Type": "application/json"}


def api(method, path, ok404=False, **kw):
    r = requests.request(method, BASE + path, headers=H, timeout=60, **kw)
    if ok404 and r.status_code == 404:
        return None
    if r.status_code >= 400:
        print(f"{method} {path} -> HTTP {r.status_code}\n{r.text[:3000]}")
        sys.exit(1)
    return r.json() if r.text else {}


def state(v):
    a = v["attributes"]
    return a.get("appVersionState") or a.get("appStoreState")


def description():
    text = open("store/listing_en-US.md", encoding="utf-8").read()
    m = re.search(r"^## Description \(4000\).*?\n(.*?)(?=^## )", text, re.S | re.M)
    body = m.group(1).strip() if m else ""
    assert 200 < len(body) <= 4000, f"description length {len(body)}"
    return body


def main():
    # 1. Where every version stands.
    versions = api("GET", f"/v1/apps/{APP_ID}/appStoreVersions",
                   params={"filter[platform]": "IOS", "limit": 50, "include": "build"})
    builds = {b["id"]: b["attributes"].get("version") for b in versions.get("included", []) if b["type"] == "builds"}
    current = None
    previous = None
    for v in versions["data"]:
        a = v["attributes"]
        bid = (v["relationships"].get("build", {}).get("data") or {}).get("id")
        print(f"version {a['versionString']}: {state(v)} (appStoreState {a.get('appStoreState')}), "
              f"release {a.get('releaseType')}, build {builds.get(bid)}")
        if a["versionString"] == VERSION:
            current = v
        elif state(v) in BUSY:
            print(f"\nStopped: version {a['versionString']} is {state(v)}. Release or withdraw it first.")
            sys.exit(2)
        elif previous is None and state(v) in {"READY_FOR_SALE", "READY_FOR_DISTRIBUTION"}:
            previous = v

    # 2. The version itself.
    if current and state(current) in BUSY:
        print(f"\n{VERSION} is already {state(current)}. Nothing to do.")
        return
    if current and state(current) not in EDITABLE:
        print(f"\n{VERSION} is {state(current)}, which can't be edited.")
        sys.exit(2)
    if current is None:
        release = (previous or {}).get("attributes", {}).get("releaseType") or "MANUAL"
        current = api("POST", "/v1/appStoreVersions", json={"data": {
            "type": "appStoreVersions",
            "attributes": {"platform": "IOS", "versionString": VERSION, "releaseType": release},
            "relationships": {"app": {"data": {"type": "apps", "id": APP_ID}}}}})["data"]
        print(f"\ncreated version {VERSION} ({current['id']}), release type {release}")
    vid = current["id"]

    # 3. The build.
    found = api("GET", "/v1/builds", params={"filter[app]": APP_ID, "filter[version]": BUILD,
                                              "filter[preReleaseVersion.version]": VERSION, "limit": 5})["data"]
    if not found:
        print(f"Build {BUILD} of {VERSION} not found on App Store Connect.")
        sys.exit(1)
    build = found[0]
    ba = build["attributes"]
    print(f"build {BUILD}: {ba.get('processingState')}, expired {ba.get('expired')}, "
          f"encryption {ba.get('usesNonExemptEncryption')}")
    if ba.get("processingState") != "VALID":
        print("Build is not processed yet.")
        sys.exit(1)
    if ba.get("usesNonExemptEncryption") is None:
        api("PATCH", f"/v1/builds/{build['id']}", json={"data": {
            "type": "builds", "id": build["id"], "attributes": {"usesNonExemptEncryption": False}}})
    api("PATCH", f"/v1/appStoreVersions/{vid}/relationships/build",
        json={"data": {"type": "builds", "id": build["id"]}})
    print(f"attached build {BUILD}")

    # 4. Release notes and description.
    locs = api("GET", f"/v1/appStoreVersions/{vid}/appStoreVersionLocalizations")["data"]
    for loc in locs:
        attrs = {"whatsNew": WHATS_NEW}
        if loc["attributes"]["locale"] == "en-US":
            attrs["description"] = description()
        api("PATCH", f"/v1/appStoreVersionLocalizations/{loc['id']}", json={"data": {
            "type": "appStoreVersionLocalizations", "id": loc["id"], "attributes": attrs}})
        print(f"localization {loc['attributes']['locale']}: release notes set")
    if not locs:
        print("No localizations on the new version.")
        sys.exit(1)

    # 5. Review details, copied from the last released version when missing.
    detail = api("GET", f"/v1/appStoreVersions/{vid}/appStoreReviewDetail", ok404=True)
    if not (detail and detail.get("data")) and previous:
        old = api("GET", f"/v1/appStoreVersions/{previous['id']}/appStoreReviewDetail", ok404=True)
        if old and old.get("data"):
            keep = ["contactFirstName", "contactLastName", "contactPhone", "contactEmail",
                    "demoAccountRequired", "notes"]
            attrs = {k: old["data"]["attributes"].get(k) for k in keep if old["data"]["attributes"].get(k) is not None}
            api("POST", "/v1/appStoreReviewDetails", json={"data": {
                "type": "appStoreReviewDetails", "attributes": attrs,
                "relationships": {"appStoreVersion": {"data": {"type": "appStoreVersions", "id": vid}}}}})
            print("review details copied from the previous version")
    else:
        print("review details present")

    # 6. Submit.
    open_subs = api("GET", "/v1/reviewSubmissions", params={
        "filter[app]": APP_ID, "filter[platform]": "IOS", "filter[state]": "READY_FOR_REVIEW"})["data"]
    if open_subs:
        sid = open_subs[0]["id"]
        print(f"reusing draft submission {sid}")
    else:
        sid = api("POST", "/v1/reviewSubmissions", json={"data": {
            "type": "reviewSubmissions", "attributes": {"platform": "IOS"},
            "relationships": {"app": {"data": {"type": "apps", "id": APP_ID}}}}})["data"]["id"]
        print(f"created submission {sid}")
    items = api("GET", f"/v1/reviewSubmissions/{sid}/items", params={"include": "appStoreVersion"})["data"]
    has_version = any((i["relationships"].get("appStoreVersion", {}).get("data") or {}).get("id") == vid for i in items)
    print(f"submission has {len(items)} item(s); version included: {has_version}")
    if not has_version:
        api("POST", "/v1/reviewSubmissionItems", json={"data": {
            "type": "reviewSubmissionItems",
            "relationships": {"reviewSubmission": {"data": {"type": "reviewSubmissions", "id": sid}},
                              "appStoreVersion": {"data": {"type": "appStoreVersions", "id": vid}}}}})
        print("added version to the submission")
    done = api("PATCH", f"/v1/reviewSubmissions/{sid}", json={"data": {
        "type": "reviewSubmissions", "id": sid, "attributes": {"submitted": True}}})
    print(f"\nsubmitted: {done['data']['attributes'].get('state')}")
    after = api("GET", f"/v1/appStoreVersions/{vid}")["data"]
    print(f"version {VERSION}: {state(after)}, release type {after['attributes'].get('releaseType')}")


main()
