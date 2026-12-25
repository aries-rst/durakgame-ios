"""Starts the app in simulators on the asked screens and saves pictures: shots.py App.app outdir"""
import json, os, subprocess, sys, time
app, out = sys.argv[1], sys.argv[2]; B = "com.aries-rst.durakgame.app"; log = []
def sh(*a): return subprocess.run(a, capture_output=True, text=True)
rt = [r for r in json.loads(sh("xcrun", "simctl", "list", "runtimes", "-j").stdout)["runtimes"] if r["isAvailable"] and r["platform"] == "iOS"]
rt.sort(key=lambda r: [int(x) for x in r["version"].split(".")]); r = rt[-1]; types = r["supportedDeviceTypes"]
def pick(*names):
    for n in names:
        t = sorted((t for t in types if n in t["name"]), key=lambda t: t["name"])
        if t: return t[-1]
def run(tag, t, names):
    if not t: return log.append(tag + " no device")
    u = sh("xcrun", "simctl", "create", tag, t["identifier"], r["identifier"]).stdout.strip(); log.append(f"{tag} {t['name']} {r['name']}")
    sh("xcrun", "simctl", "boot", u); sh("xcrun", "simctl", "bootstatus", u, "-b")
    sh("xcrun", "simctl", "status_bar", u, "override", "--time", "9:41", "--batteryState", "charged", "--batteryLevel", "100", "--cellularBars", "4", "--wifiBars", "3")
    sh("xcrun", "simctl", "install", u, app)
    for n in names:
        sh("xcrun", "simctl", "terminate", u, B); sh("xcrun", "simctl", "launch", u, B, "-shot", n); p = f"{out}/{tag}_{n}.png"; t0 = time.time()
        while time.time() - t0 < 60:  # a slow machine shows the empty launch screen for a while
            time.sleep(2); sh("xcrun", "simctl", "io", u, "screenshot", "--type=png", p)
            if os.path.exists(p) and os.path.getsize(p) > 130000: break
        time.sleep(12 if "premium" in n else 5); sh("xcrun", "simctl", "io", u, "screenshot", "--type=png", p); log.append(f"{n} {time.time() - t0:.0f}s {os.path.getsize(p)}")
        open(f"{out}/log.txt", "w").write("\n".join(log))
    sh("xcrun", "simctl", "shutdown", u)
run("phone", pick("Pro Max"), ["podkidnoy_en_felt", "podkidnoy_ru_felt", "perevodnoy_en_suzani", "perevodnoy_ru_suzani", "home_en", "home_ru", "home_uk_samarkand", "six_en_samarkand", "six_ru_samarkand", "duel_en_wood", "duel_ru_wood", "perevodnoy_ar_samarkand", "stats_ru", "settings_uk", "rules_en", "premium_ja", "lobby_en", "lobby_ru", "switch_id"])
run("ipad", pick("iPad Pro 13", "iPad Pro (12.9"), ["podkidnoy_en_felt", "podkidnoy_ru_felt", "perevodnoy_en_suzani", "perevodnoy_ru_suzani", "home_en", "home_ru", "six_en_samarkand", "six_ru_samarkand"])
run("small", pick("iPhone SE"), ["home_de", "six_ru", "podkidnoy_uz"])
# pictures
