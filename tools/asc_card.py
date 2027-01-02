"""The store page in App Store Connect. MODE=look only reads, MODE=fill writes the texts, pictures and the build.
It never submits anything for review: the owner presses that button himself."""
import base64, glob, hashlib, json, os, re, sys, time
import jwt, requests
KID, ISS, KEY = os.environ["ASC_KEY_ID"], os.environ["ASC_ISSUER_ID"], os.environ["ASC_KEY"]
if "BEGIN" not in KEY: KEY = base64.b64decode(KEY).decode()
FILL = os.environ.get("MODE") == "fill"
B = "https://api.appstoreconnect.apple.com"; SITE = "https://arestilabs.com"; VER = "1.0"; APP = "6828567846"
EDIT = ("PREPARE_FOR_SUBMISSION", "DEVELOPER_REJECTED", "REJECTED", "METADATA_REJECTED"); bad = []
def H(): return {"Authorization": "Bearer " + jwt.encode({"iss": ISS, "iat": int(time.time()), "exp": int(time.time()) + 900, "aud": "appstoreconnect-v1"}, KEY, algorithm="ES256", headers={"kid": KID})}
def call(m, p, body=None):
    r = requests.request(m, B + p, headers=H(), json=body, timeout=90)
    if r.status_code >= 300: print("ERR", m, p, r.status_code, r.text[:700]); bad.append(p); return {}
    return r.json() if r.text else {}
def res(t, i=None, at=None, rel=None):
    d = {"type": t}
    if i: d["id"] = i
    if at is not None: d["attributes"] = at
    if rel: d["relationships"] = {k: {"data": v} for k, v in rel.items()}
    return {"data": d}
def ref(t, i): return {"type": t, "id": i}
def mask(s): return re.sub(r"\+?\d[\d ()-]{8,}\d", "<phone>", re.sub(r"\S+@\S+", "<mail>", s or ""))
def look():
    for v in call("GET", f"/v1/apps/{APP}/appStoreVersions?filter[platform]=IOS&limit=5").get("data", []):
        a = v["attributes"]; b = call("GET", f"/v1/appStoreVersions/{v['id']}/build").get("data")
        print("=== version", a["versionString"], a["appStoreState"], a.get("releaseType"), "build", b and b["attributes"]["version"])
        for l in call("GET", f"/v1/appStoreVersions/{v['id']}/appStoreVersionLocalizations").get("data", []):
            print(json.dumps(l["attributes"], ensure_ascii=False, indent=1))
            for s in call("GET", f"/v1/appStoreVersionLocalizations/{l['id']}/appScreenshotSets").get("data", []):
                print("   pictures", s["attributes"]["screenshotDisplayType"], [(x["attributes"]["fileName"], (x["attributes"].get("assetDeliveryState") or {}).get("state")) for x in call("GET", f"/v1/appScreenshotSets/{s['id']}/appScreenshots").get("data", [])])
        d = call("GET", f"/v1/appStoreVersions/{v['id']}/appStoreReviewDetail").get("data")
        if d: print("NOTES:", mask(d["attributes"].get("notes")))
    for i in call("GET", f"/v1/apps/{APP}/appInfos").get("data", []):
        print("=== info", i["attributes"]); ar = call("GET", f"/v1/appInfos/{i['id']}/ageRatingDeclaration").get("data"); print("age", {k: v for k, v in ar["attributes"].items() if v not in ("NONE", False)} if ar else None)
        for l in call("GET", f"/v1/appInfos/{i['id']}/appInfoLocalizations").get("data", []): print("  ", l["attributes"])
    for i in call("GET", f"/v1/apps/{APP}/inAppPurchasesV2").get("data", []):
        print("=== purchase", i["attributes"])
        for l in call("GET", f"/v2/inAppPurchases/{i['id']}/inAppPurchaseLocalizations").get("data", []): print("  ", l["attributes"])
    print("builds", [(b["attributes"]["version"], b["attributes"]["processingState"]) for b in call("GET", f"/v1/builds?filter[app]={APP}&sort=-uploadedDate&limit=4").get("data", [])])
def fill():
    T = json.load(open("store/card.json", encoding="utf-8"))
    for l, t in T["loc"].items(): assert len(t["name"]) <= 30 and len(t["sub"]) <= 30 and len(t["kw"]) <= 100 and len(t["promo"]) <= 170 and len(t["desc"]) <= 4000, l
    vs = call("GET", f"/v1/apps/{APP}/appStoreVersions?filter[platform]=IOS&limit=5").get("data", [])
    v = next((x for x in vs if x["attributes"]["appStoreState"] in EDIT), None)
    if not v:
        v = call("POST", "/v1/appStoreVersions", res("appStoreVersions", None, {"platform": "IOS", "versionString": VER, "releaseType": "MANUAL"}, {"app": ref("apps", APP)})).get("data")
        if not v: return
        print("version", VER, "created"); time.sleep(5)
    assert v["attributes"]["versionString"] == VER, v["attributes"]["versionString"]
    v = v["id"]; call("PATCH", f"/v1/appStoreVersions/{v}", res("appStoreVersions", v, {"releaseType": "MANUAL"}))
    info = next(i["id"] for i in call("GET", f"/v1/apps/{APP}/appInfos")["data"] if i["attributes"].get("appStoreState") in EDIT)
    il = {l["attributes"]["locale"]: l["id"] for l in call("GET", f"/v1/appInfos/{info}/appInfoLocalizations")["data"]}
    vl = {l["attributes"]["locale"]: l["id"] for l in call("GET", f"/v1/appStoreVersions/{v}/appStoreVersionLocalizations")["data"]}
    for loc, t in T["loc"].items():
        at = {"name": t["name"], "subtitle": t["sub"], "privacyPolicyUrl": SITE + "/privacy"}
        if loc in il: call("PATCH", f"/v1/appInfoLocalizations/{il[loc]}", res("appInfoLocalizations", il[loc], at))
        else: call("POST", "/v1/appInfoLocalizations", res("appInfoLocalizations", None, dict(at, locale=loc), {"appInfo": ref("appInfos", info)}))
        vl = {l["attributes"]["locale"]: l["id"] for l in call("GET", f"/v1/appStoreVersions/{v}/appStoreVersionLocalizations")["data"]}
        at = {"description": t["desc"], "keywords": t["kw"], "promotionalText": t["promo"], "supportUrl": SITE, "marketingUrl": SITE}
        if loc in vl: call("PATCH", f"/v1/appStoreVersionLocalizations/{vl[loc]}", res("appStoreVersionLocalizations", vl[loc], at))
        else: vl[loc] = call("POST", "/v1/appStoreVersionLocalizations", res("appStoreVersionLocalizations", None, dict(at, locale=loc), {"appStoreVersion": ref("appStoreVersions", v)})).get("data", {}).get("id")
        for kind, folder in (("APP_IPHONE_67", "phone"), ("APP_IPAD_PRO_3GEN_129", "ipad")):
            fs = sorted(glob.glob(f"store/{loc}/{folder}/*.jpg"))
            if not fs or not vl.get(loc): bad.append(f"no pictures {loc} {folder}"); continue
            sets = call("GET", f"/v1/appStoreVersionLocalizations/{vl[loc]}/appScreenshotSets")["data"]
            st = next((s["id"] for s in sets if s["attributes"]["screenshotDisplayType"] == kind), None) or call("POST", "/v1/appScreenshotSets", res("appScreenshotSets", None, {"screenshotDisplayType": kind}, {"appStoreVersionLocalization": ref("appStoreVersionLocalizations", vl[loc])}))["data"]["id"]
            for s in call("GET", f"/v1/appScreenshotSets/{st}/appScreenshots")["data"]: call("DELETE", f"/v1/appScreenshots/{s['id']}")
            for f in fs:
                data = open(f, "rb").read(); r = call("POST", "/v1/appScreenshots", res("appScreenshots", None, {"fileName": os.path.basename(f), "fileSize": len(data)}, {"appScreenshotSet": ref("appScreenshotSets", st)})).get("data")
                if not r: continue
                for op in r["attributes"]["uploadOperations"]: requests.put(op["url"], headers={h["name"]: h["value"] for h in op["requestHeaders"]}, data=data[op["offset"]:op["offset"] + op["length"]], timeout=120).raise_for_status()
                call("PATCH", f"/v1/appScreenshots/{r['id']}", res("appScreenshots", r["id"], {"uploaded": True, "sourceFileChecksum": hashlib.md5(data).hexdigest()}))
            print("pictures", loc, folder, len(fs))
            for s in sets:  # old pictures of other sizes would be shown on those phones instead of the new ones
                if s["attributes"]["screenshotDisplayType"].startswith("APP_" + ("IPHONE" if folder == "phone" else "IPAD")) and s["id"] != st: call("DELETE", f"/v1/appScreenshotSets/{s['id']}"); print("old set removed", s["attributes"]["screenshotDisplayType"])
    d = call("GET", f"/v1/appStoreVersions/{v}/appStoreReviewDetail").get("data")
    if d: call("PATCH", f"/v1/appStoreReviewDetails/{d['id']}", res("appStoreReviewDetails", d["id"], {"notes": T["notes"].replace("{build}", newest())}))
    else: bad.append("no review details")
    ar = call("GET", f"/v1/appInfos/{info}/ageRatingDeclaration").get("data")
    no = {k: False for k, x in ar["attributes"].items() if x is None and re.search("ocation|dating|social", k)}  # only the unanswered new ones
    if no: call("PATCH", f"/v1/ageRatingDeclarations/{ar['id']}", res("ageRatingDeclarations", ar["id"], no)); print("age: answered NO:", list(no))
    bs = call("GET", f"/v1/builds?filter[app]={APP}&filter[preReleaseVersion.version]={VER}&sort=-uploadedDate&limit=3").get("data", [])
    ok = next((b for b in bs if b["attributes"]["processingState"] == "VALID"), None)
    if ok: call("PATCH", f"/v1/appStoreVersions/{v}/relationships/build", {"data": ref("builds", ok["id"])}); print("build", ok["attributes"]["version"], "is put into the version")
    if ok and ok["attributes"].get("usesNonExemptEncryption") is None:  # only hashing and Apple's own system encryption, as declared for the earlier builds
        call("PATCH", f"/v1/builds/{ok['id']}", res("builds", ok["id"], {"usesNonExemptEncryption": False})); print("encryption question answered: exempt"); time.sleep(20)
    if not ok: bad.append("no ready build")
    for g in call("GET", f"/v1/apps/{APP}/betaGroups").get("data", []) if ok else []:
        x = g["attributes"]
        if x.get("isInternalGroup") and not x.get("hasAccessToAllBuilds"): call("POST", f"/v1/betaGroups/{g['id']}/relationships/builds", {"data": [ref("builds", ok["id"])]})
def note():
    """Only the note for the reviewer on the Premium purchase; nothing is submitted."""
    for i in call("GET", f"/v1/apps/{APP}/inAppPurchasesV2").get("data", []):
        call("PATCH", f"/v2/inAppPurchases/{i['id']}", res("inAppPurchases", i["id"], {"reviewNote": NOTE}))
        x = call("GET", f"/v2/inAppPurchases/{i['id']}/appStoreReviewScreenshot").get("data"); print("review screenshot", x and (x["attributes"]["fileName"], x["attributes"].get("assetDeliveryState")))
NOTE = "One-time non-consumable purchase. It removes all ads, gives hints without a video and allows creating nearby games over Wi-Fi and Bluetooth; joining a nearby game is free. Where to find it: main screen > \"Durak Premium\". \"Restore purchase\" is on the same screen. No login is needed."
def newest():
    bs = call("GET", f"/v1/builds?filter[app]={APP}&filter[preReleaseVersion.version]={VER}&sort=-uploadedDate&limit=5").get("data", [])
    ok = next((b for b in bs if b["attributes"]["processingState"] == "VALID"), None); return ok["attributes"]["version"] if ok else "?"
def attach():
    """Puts the newest ready build and the letter to the reviewer into the version, nothing else; nothing is submitted."""
    want = os.environ.get("BUILD") or ""
    bs = call("GET", f"/v1/builds?filter[app]={APP}&filter[preReleaseVersion.version]={VER}&sort=-uploadedDate&limit=5").get("data", [])
    b = next((b for b in bs if b["attributes"]["version"] == want and b["attributes"]["processingState"] == "VALID"), None)
    if not b: bad.append(f"build {want} is not ready: " + str([(x["attributes"]["version"], x["attributes"]["processingState"]) for x in bs])); return
    if b["attributes"].get("usesNonExemptEncryption") is None: call("PATCH", f"/v1/builds/{b['id']}", res("builds", b["id"], {"usesNonExemptEncryption": False}))
    v = next(x["id"] for x in call("GET", f"/v1/apps/{APP}/appStoreVersions?filter[platform]=IOS&limit=5")["data"] if x["attributes"]["appStoreState"] in EDIT)
    call("PATCH", f"/v1/appStoreVersions/{v}/relationships/build", {"data": ref("builds", b["id"])})
    d = call("GET", f"/v1/appStoreVersions/{v}/appStoreReviewDetail")["data"]; T = json.load(open("store/card.json", encoding="utf-8"))
    call("PATCH", f"/v1/appStoreReviewDetails/{d['id']}", res("appStoreReviewDetails", d["id"], {"notes": T["notes"].replace("{build}", want)}))
    for g in call("GET", f"/v1/apps/{APP}/betaGroups").get("data", []):
        x = g["attributes"]
        if x.get("isInternalGroup") and not x.get("hasAccessToAllBuilds"): call("POST", f"/v1/betaGroups/{g['id']}/relationships/builds", {"data": [ref("builds", b["id"])]})
    print("build", want, "and the letter are in the version")
if FILL: fill()
if os.environ.get("MODE") == "attach": attach()
if os.environ.get("MODE") == "note": note()
look(); print("NOT SUBMITTED", "with errors: " + ", ".join(bad) if bad else "OK"); sys.exit(1 if bad else 0)
