#!/usr/bin/env python3
"""Colour theme screenshots (2026-12-13): Rainbow (style 4) / Aurora (style 5) x light / dark x layouts.

Shared by the Wubi, Pinyin and Cangjie repos (same file). Runs on a macOS CI runner after
"Build Debug for simulator" (dd/Build/Products/Debug-iphonesimulator/*.app), see .github/workflows/theme-check.yml.

  python3 tools/shots/shot_theme.py [--device NAME] [--layouts 26,t9] [--type KEYS] [--out DIR]

Settings reach the keyboard through /tmp/nqshot.json (read by the Debug simulator build in
KeyboardViewController.viewDidLoad; not compiled into Release): skin = style value, skinPack = "" (no skin pack,
otherwise the skin would win), t9 = layout, shotChinese = true, shotType = keys tapped 4 s after the keyboard appears
(26-key only; matched against the key cap labels). The app is launched with -NQShotFocus YES (focuses the test field).
Light / dark: simctl ui appearance. Output: <out>/<NN>_<theme>_<light|dark>_<26|t9>.png + info.txt + log.txt.
"""
import subprocess, sys, os, json, time, glob, argparse

ap = argparse.ArgumentParser()
ap.add_argument("--device", default="iPhone 16 Pro")
ap.add_argument("--layouts", default="26")
ap.add_argument("--type", default="")
ap.add_argument("--out", default="shots-theme")
ap.add_argument("--skins", action="store_true", help="also shoot the store composite set: every style + built-in skins, no typing")
ap.add_argument("--skins-only", action="store_true", help="only the store composite set (e.g. the iPad run)")
a = ap.parse_args()
OUT = a.out; os.makedirs(OUT, exist_ok=True)
log = open(f"{OUT}/log.txt", "w")

def sh(*cmd, check=True):
    r = subprocess.run(cmd, capture_output=True, text=True)
    log.write("$ " + " ".join(cmd) + f"\n{r.stdout}{r.stderr}\n"); log.flush()
    if check and r.returncode:
        print(r.stdout, r.stderr); raise SystemExit("failed: " + " ".join(cmd))
    return r.stdout

dt = json.loads(sh("xcrun", "simctl", "list", "devicetypes", "-j"))["devicetypes"]
rt = [r for r in json.loads(sh("xcrun", "simctl", "list", "runtimes", "-j"))["runtimes"] if r["isAvailable"] and r["platform"] == "iOS"]
rt.sort(key=lambda r: [int(x) for x in r["version"].split(".")])
want = a.device.lower()
cands = [d for d in dt if want in d["name"].lower()]
if not cands:   # newest plain "iPhone NN Pro" the image has
    cands = [d for d in dt if d["name"].startswith("iPhone") and d["name"].endswith(" Pro")] or [d for d in dt if d["name"].startswith("iPhone")]
dev = cands[-1]
ok = [r for r in rt if dev["identifier"] in {d["identifier"] for d in r.get("supportedDeviceTypes", [])}]
runtime = (ok or rt)[-1]
print("device", dev["name"], "runtime", runtime["name"])
sh("defaults", "write", "com.apple.iphonesimulator", "ConnectHardwareKeyboard", "-bool", "false", check=False)
U = sh("xcrun", "simctl", "create", "nqtheme", dev["identifier"], runtime["identifier"]).strip()
sh("xcrun", "simctl", "boot", U); sh("xcrun", "simctl", "bootstatus", U, "-b")
app = glob.glob("dd/Build/Products/Debug-iphonesimulator/*.app")[0]
bid = sh("/usr/libexec/PlistBuddy", "-c", "Print :CFBundleIdentifier", f"{app}/Info.plist").strip()
kb = bid + ".keyboard"
ext = glob.glob(f"{app}/PlugIns/*.appex")
if ext:
    kb = sh("/usr/libexec/PlistBuddy", "-c", "Print :CFBundleIdentifier", f"{ext[0]}/Info.plist").strip()
proc = os.path.splitext(os.path.basename(ext[0]))[0] if ext else "Keyboard"
sp = lambda *x: sh("xcrun", "simctl", "spawn", U, *x, check=False)
sp("defaults", "write", "-g", "AppleLanguages", "-array", "zh-Hans-CN", "en-US")
sp("defaults", "write", "-g", "AppleLocale", "zh_CN")
sp("defaults", "write", "-g", "AppleKeyboards", "-array", kb, "en_US@sw=QWERTY;hw=Automatic")
sp("defaults", "write", "-g", "AppleKeyboardsExpanded", "-int", "1")
sp("defaults", "write", "-g", "KeyboardLastUsed", "-string", kb)
sp("defaults", "write", "com.apple.Preferences", "KeyboardLastUsed", "-string", kb)
sp("defaults", "write", "com.apple.keyboard.preferences", "DidShowContinuousPathIntroduction", "-bool", "true")
sh("xcrun", "simctl", "shutdown", U); sh("xcrun", "simctl", "boot", U); sh("xcrun", "simctl", "bootstatus", U, "-b")
sh("xcrun", "simctl", "status_bar", U, "override", "--time", "9:41", "--batteryState", "charged", "--batteryLevel", "100", check=False)
sh("xcrun", "simctl", "install", U, app)

layouts = [] if a.skins_only else [x.strip() for x in a.layouts.split(",") if x.strip()]
n = 0
for style, tname in ((4, "rainbow"), (5, "aurora")):
    for mode in ("light", "dark"):
        for lay in layouts:
            t9 = lay == "t9"
            cfg = {"skin": style, "skinPack": "", "t9": t9, "shotChinese": True}
            if a.type and not t9:
                cfg["shotType"] = a.type
            open("/tmp/nqshot.json", "w").write(json.dumps(cfg, ensure_ascii=False))
            sh("xcrun", "simctl", "ui", U, "appearance", mode, check=False)
            sh("xcrun", "simctl", "terminate", U, bid, check=False)
            subprocess.run(["pkill", "-f", proc], capture_output=True)       # keyboard process restarts and re-reads /tmp/nqshot.json
            sh("xcrun", "simctl", "launch", U, bid, "-NQShotFocus", "YES")
            time.sleep(11 + 0.3 * len(cfg.get("shotType", "")))
            n += 1
            sh("xcrun", "simctl", "io", U, "screenshot", f"{OUT}/{n:02d}_{tname}_{mode}_{lay}.png", check=False)
if a.skins or a.skins_only:   # 2026-12-13 store composite (tools/shots/compose_skins.py): no typing, 26-key
    SK = (("s0_classic", 0, "", "light", False), ("s1_pink", 1, "", "light", False), ("s2_ocean", 2, "", "light", False),
          ("s4_rainbow", 4, "", "light", False), ("s5_aurora", 5, "", "dark", False),
          ("s0_classic", 0, "", "dark", False), ("s1_pink", 1, "", "dark", False), ("s2_ocean", 2, "", "dark", False),
          ("s4_rainbow", 4, "", "dark", False), ("s5_aurora", 5, "", "light", False), ("s5_aurora_t9", 5, "", "light", True),
          ("s4_rainbow_t9", 4, "", "dark", True),
          ("p_zhuxiong", 0, "zhuxiong", "light", False), ("p_mumian", 0, "mumian", "light", False),
          ("p_photo_snow", 0, "photo_snow", "light", False), ("p_photo_sunset", 0, "photo_sunset", "dark", False))
    os.makedirs(f"{OUT}/skins", exist_ok=True)
    for name, style, pack, mode, t9 in SK:
        open("/tmp/nqshot.json", "w").write(json.dumps({"skin": style, "skinPack": pack, "t9": t9, "shotChinese": True, "shotType": ""}))
        sh("xcrun", "simctl", "ui", U, "appearance", mode, check=False)
        sh("xcrun", "simctl", "terminate", U, bid, check=False)
        subprocess.run(["pkill", "-f", proc], capture_output=True)
        sh("xcrun", "simctl", "launch", U, bid, "-NQShotFocus", "YES")
        time.sleep(13 if pack.startswith("photo") else 11)
        sh("xcrun", "simctl", "io", U, "screenshot", f"{OUT}/skins/{name}_{mode}.png", check=False)
open(f"{OUT}/info.txt", "w").write(f"device {dev['name']}\nruntime {runtime['name']}\nbundle {bid}\nkeyboard {kb}\nshots {n}\n")
print(open(f"{OUT}/info.txt").read())
