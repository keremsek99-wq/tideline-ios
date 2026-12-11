"""Create (or reuse) an App Store version, attach a build, set the release notes and submit it for review.

Runs from .github/workflows/submit-review.yml through the App Store Connect API, so it needs no browser.
It stops without changing anything when another version is still in review or waiting for release.

With REPLACE=1 a version still waiting for (or in) review is pulled back, renamed to VERSION and resubmitted
with the new build, so one review covers both. A version Apple has already approved is never touched.

Env: ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_PATH, APP_ID, VERSION, BUILD, REPLACE
"""
import hashlib, os, pathlib, re, sys, time
import jwt, requests

BASE = "https://api.appstoreconnect.apple.com"
APP_ID = os.environ.get("APP_ID", "6842891956")
VERSION = os.environ["VERSION"]
BUILD = os.environ["BUILD"]
REPLACE = os.environ.get("REPLACE") == "1"
CANCELLABLE = {"WAITING_FOR_REVIEW", "IN_REVIEW"}

def section(name):
    text = open("store/listing_en-US.md", encoding="utf-8").read()
    m = re.search(rf"^## {re.escape(name)} \(4000\).*?\n(.*?)(?=^## )", text, re.S | re.M)
    return m.group(1).strip() if m else ""


# Release notes live in store/listing_en-US.md under "## What's New (4000)"; update them with each version.
WHATS_NEW = section("What's New")
assert 20 < len(WHATS_NEW) <= 4000, "add the release notes to store/listing_en-US.md"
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
    body = section("Description")
    assert 200 < len(body) <= 4000, f"description length {len(body)}"
    return body


def wait_for_build():
    """The build must be processed before anything is withdrawn."""
    for attempt in range(40):
        found = api("GET", "/v1/builds", params={"filter[app]": APP_ID, "filter[version]": BUILD,
                                                  "filter[preReleaseVersion.version]": VERSION, "limit": 5})["data"]
        if found and found[0]["attributes"].get("processingState") == "VALID":
            return found[0]
        state_now = found[0]["attributes"].get("processingState") if found else "not uploaded"
        print(f"build {BUILD} of {VERSION}: {state_now}, waiting")
        time.sleep(30)
    print(f"Build {BUILD} of {VERSION} did not finish processing.")
    sys.exit(1)


def cancel_review(version):
    subs = api("GET", "/v1/reviewSubmissions", params={
        "filter[app]": APP_ID, "filter[platform]": "IOS", "filter[state]": "WAITING_FOR_REVIEW,IN_REVIEW"})["data"]
    for sub in subs:
        items = api("GET", f"/v1/reviewSubmissions/{sub['id']}/items", params={"include": "appStoreVersion"})["data"]
        if any((i["relationships"].get("appStoreVersion", {}).get("data") or {}).get("id") == version["id"] for i in items):
            api("PATCH", f"/v1/reviewSubmissions/{sub['id']}", json={"data": {
                "type": "reviewSubmissions", "id": sub["id"], "attributes": {"canceled": True}}})
            print(f"withdrew {version['attributes']['versionString']} from review (submission {sub['id']})")
    for attempt in range(30):
        v = api("GET", f"/v1/appStoreVersions/{version['id']}")["data"]
        if state(v) in EDITABLE:
            return v
        print(f"waiting for the withdrawal: {state(v)}")
        time.sleep(10)
    print("The version did not come back from review in time.")
    sys.exit(1)


# Which frame size goes into which screenshot set (display type -> file suffix in SCREENSHOTS dir).
SET_SIZES = {"APP_IPHONE_67": "6.9", "APP_IPHONE_61": "6.3"}


def upload_screenshot(set_id: str, path: pathlib.Path) -> str:
    data = path.read_bytes()
    shot = api("POST", "/v1/appScreenshots", json={"data": {
        "type": "appScreenshots", "attributes": {"fileName": path.name, "fileSize": len(data)},
        "relationships": {"appScreenshotSet": {"data": {"type": "appScreenshotSets", "id": set_id}}}}})["data"]
    for op in shot["attributes"]["uploadOperations"]:
        chunk = data[op["offset"]:op["offset"] + op["length"]]
        headers = {h["name"]: h["value"] for h in op.get("requestHeaders") or []}
        r = requests.request(op["method"], op["url"], headers=headers, data=chunk, timeout=120)
        if r.status_code >= 400:
            print(f"upload of {path.name} failed: HTTP {r.status_code} {r.text[:500]}")
            sys.exit(1)
    api("PATCH", f"/v1/appScreenshots/{shot['id']}", json={"data": {
        "type": "appScreenshots", "id": shot["id"],
        "attributes": {"uploaded": True, "sourceFileChecksum": hashlib.md5(data).hexdigest()}}})
    return shot["id"]


def replace_screenshots(loc_id: str, locale: str, folder: pathlib.Path):
    sets = api("GET", f"/v1/appStoreVersionLocalizations/{loc_id}/appScreenshotSets")["data"]
    by_type = {s["attributes"]["screenshotDisplayType"]: s["id"] for s in sets}
    print(f"{locale}: screenshot sets {sorted(by_type)}")
    if "APP_IPHONE_67" not in by_type:
        by_type["APP_IPHONE_67"] = api("POST", "/v1/appScreenshotSets", json={"data": {
            "type": "appScreenshotSets", "attributes": {"screenshotDisplayType": "APP_IPHONE_67"},
            "relationships": {"appStoreVersionLocalization": {
                "data": {"type": "appStoreVersionLocalizations", "id": loc_id}}}}})["data"]["id"]
    for display, suffix in SET_SIZES.items():
        set_id = by_type.get(display)
        files = sorted(folder.glob(f"*-{suffix}.png"))
        if not set_id or not files:
            continue
        old = api("GET", f"/v1/appScreenshotSets/{set_id}/appScreenshots")["data"]
        for shot in old:
            api("DELETE", f"/v1/appScreenshots/{shot['id']}")
        ids = [upload_screenshot(set_id, f) for f in files]
        for attempt in range(40):
            states = [api("GET", f"/v1/appScreenshots/{i}")["data"]["attributes"].get("assetDeliveryState", {})
                      .get("state") for i in ids]
            if all(st == "COMPLETE" for st in states):
                break
            if any(st == "FAILED" for st in states):
                print(f"{locale} {display}: processing failed {states}")
                sys.exit(1)
            time.sleep(5)
        api("PATCH", f"/v1/appScreenshotSets/{set_id}/relationships/appScreenshots",
            json={"data": [{"type": "appScreenshots", "id": i} for i in ids]})
        print(f"{locale} {display}: replaced {len(old)} with {len(ids)} screenshots")


def status():
    versions = api("GET", f"/v1/apps/{APP_ID}/appStoreVersions", params={"filter[platform]": "IOS", "limit": 10})
    for v in versions["data"]:
        a = v["attributes"]
        print(f"version {a['versionString']}: {state(v)}, release {a.get('releaseType')}, created {a.get('createdDate')}")


def main():
    if os.environ.get("STATUS") == "1":
        status()
        return
    build = wait_for_build()
    ba = build["attributes"]
    print(f"build {BUILD}: {ba.get('processingState')}, expired {ba.get('expired')}, "
          f"encryption {ba.get('usesNonExemptEncryption')}")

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
    for v in versions["data"]:
        a = v["attributes"]
        if a["versionString"] == VERSION:
            current = v
        elif state(v) in CANCELLABLE and REPLACE:
            v = cancel_review(v)
            api("PATCH", f"/v1/appStoreVersions/{v['id']}", json={"data": {
                "type": "appStoreVersions", "id": v["id"], "attributes": {"versionString": VERSION}}})
            print(f"renamed {a['versionString']} to {VERSION}")
            current = api("GET", f"/v1/appStoreVersions/{v['id']}")["data"]
        elif state(v) in BUSY:
            print(f"\nStopped: version {a['versionString']} is {state(v)}. Release or withdraw it first.")
            sys.exit(2)
        elif state(v) in EDITABLE and current is None:
            api("PATCH", f"/v1/appStoreVersions/{v['id']}", json={"data": {
                "type": "appStoreVersions", "id": v["id"], "attributes": {"versionString": VERSION}}})
            print(f"renamed the unsubmitted {a['versionString']} to {VERSION}")
            current = api("GET", f"/v1/appStoreVersions/{v['id']}")["data"]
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
        if loc["attributes"]["locale"].startswith("en"):
            attrs["description"] = description()
        api("PATCH", f"/v1/appStoreVersionLocalizations/{loc['id']}", json={"data": {
            "type": "appStoreVersionLocalizations", "id": loc["id"], "attributes": attrs}})
        print(f"localization {loc['attributes']['locale']}: release notes set")
        if os.environ.get("SCREENSHOTS") and loc["attributes"]["locale"].startswith("en"):
            replace_screenshots(loc["id"], loc["attributes"]["locale"], pathlib.Path(os.environ["SCREENSHOTS"]))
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
        body = {"data": {"type": "reviewSubmissions", "attributes": {"platform": "IOS"},
                         "relationships": {"app": {"data": {"type": "apps", "id": APP_ID}}}}}
        for attempt in range(12):
            r = requests.post(BASE + "/v1/reviewSubmissions", headers=H, json=body, timeout=60)
            if r.status_code < 400:
                break
            # A withdrawn submission can take a minute to finish cancelling.
            print(f"creating the submission: HTTP {r.status_code}, retrying\n{r.text[:500]}")
            time.sleep(15)
        else:
            sys.exit(1)
        sid = r.json()["data"]["id"]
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
