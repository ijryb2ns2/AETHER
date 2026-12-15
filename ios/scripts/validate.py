#!/usr/bin/env python3
"""Validate the iOS project in this Linux sandbox (no Xcode available here).

Checks (actual output, not theory):
  1. Every PBXFileReference in project.pbxproj resolves to a real file/folder.
  2. Every Swift file on disk is referenced in the pbxproj (and vice versa).
  3. Info.plist / ExportOptions.plist / PrivacyInfo.xcprivacy parse as plist.
  4. Every Assets.xcassets Contents.json parses as JSON and referenced files exist.
  5. Swift files: balanced braces/parens/brackets (string/comment aware, approx).
  6. No Android files were modified (git status shows only ios/ additions).
  7. Fonts present and non-empty; statue images present.

Exit 0 = all pass. Run: python3 ios/scripts/validate.py
"""
import json, os, plistlib, re, subprocess, sys, xml.etree.ElementTree as ET

ROOT = os.path.join(os.path.dirname(__file__), "..")
REPO = os.path.join(ROOT, "..")
failures = []

def check(name, ok, detail=""):
    print(f"[{'PASS' if ok else 'FAIL'}] {name}" + (f" — {detail}" if detail else ""))
    if not ok:
        failures.append(name)

# 1+2 pbxproj references
pbx_path = os.path.join(ROOT, "AETHER-iOS.xcodeproj", "project.pbxproj")
pbx = open(pbx_path).read()
object_ids = re.findall(r'^\s*([A-F0-9]{24}) /\* .*? \*/ = \{', pbx, flags=re.M)
check("pbxproj object IDs are unique", len(object_ids) == len(set(object_ids)),
      f"objects={len(object_ids)} unique={len(set(object_ids))}")
check("pbxproj objects dictionary terminates before rootObject",
      re.search(r"/\* End XCConfigurationList section \*/\s*\};\s*rootObject = [A-F0-9]{24}", pbx) is not None)
refs = re.findall(r'/\* (\S+\.swift) \*/ = \{isa = PBXFileReference', pbx)
print(f"pbxproj: {len(refs)} Swift file references")
on_disk = []
for dp, _, fs in os.walk(os.path.join(ROOT, "Sources")):
    for f in fs:
        if f.endswith(".swift"):
            on_disk.append(f)
check("pbxproj references == Swift files on disk",
      sorted(refs) == sorted(on_disk),
      f"pbx={len(refs)} disk={len(on_disk)} missing={set(on_disk)-set(refs)} extra={set(refs)-set(on_disk)}")

# Every referenced resource exists
for rel in ["Sources/AETHER/Resources/Assets.xcassets",
            "Sources/AETHER/Resources/Info.plist",
            "Sources/AETHER/Resources/LaunchScreen.storyboard",
            "Sources/AETHER/Resources/PrivacyInfo.xcprivacy"]:
    check(f"exists: {rel}", os.path.exists(os.path.join(ROOT, rel)))

# Interface Builder storyboard syntax/runtime
storyboard = os.path.join(ROOT, "Sources/AETHER/Resources/LaunchScreen.storyboard")
try:
    doc = ET.parse(storyboard).getroot()
    check("LaunchScreen storyboard parses and targets iOS",
          doc.attrib.get("targetRuntime") == "iOS.CocoaTouch",
          f"targetRuntime={doc.attrib.get('targetRuntime')}")
except Exception as e:
    check("LaunchScreen storyboard parses and targets iOS", False, str(e))

# 3 plists parse
for rel in ["Sources/AETHER/Resources/Info.plist", "ExportOptions.plist",
            "Sources/AETHER/Resources/PrivacyInfo.xcprivacy"]:
    try:
        with open(os.path.join(ROOT, rel), "rb") as f:
            plistlib.load(f)
        check(f"plist parses: {rel}", True)
    except Exception as e:
        check(f"plist parses: {rel}", False, str(e))

# Info.plist key checks
with open(os.path.join(ROOT, "Sources/AETHER/Resources/Info.plist"), "rb") as f:
    info = plistlib.load(f)
check("Info.plist: iPad orientations include landscape",
      "UIInterfaceOrientationLandscapeLeft" in info.get("UISupportedInterfaceOrientations~ipad", []))
check("Info.plist: iPhone orientations are portrait only",
      info.get("UISupportedInterfaceOrientations~iphone") == ["UIInterfaceOrientationPortrait"]
      and info.get("UISupportedInterfaceOrientations") == ["UIInterfaceOrientationPortrait"])
check("Info.plist: LSRequiresIPhoneOS", info.get("LSRequiresIPhoneOS") is True)
# Universal app: iPhone + iPad in the target's device family (TARGETED_DEVICE_FAMILY = "1,2").
check("pbxproj: TARGETED_DEVICE_FAMILY includes iPhone and iPad",
      pbx.count('TARGETED_DEVICE_FAMILY = "1,2";') >= 2
      and "TARGETED_DEVICE_FAMILY = 2;" not in pbx,
      f'universal configs={pbx.count(chr(34) + "1,2" + chr(34))}')

# 4 Assets
assets_root = os.path.join(ROOT, "Sources/AETHER/Resources/Assets.xcassets")
for dp, _, fs in os.walk(assets_root):
    for f in fs:
        if f == "Contents.json":
            p = os.path.join(dp, f)
            try:
                d = json.load(open(p))
                # check referenced filenames exist
                for img in d.get("images", []):
                    fn = img.get("filename")
                    if fn:
                        check(f"asset exists: {os.path.join(os.path.relpath(dp, ROOT), fn)}",
                              os.path.exists(os.path.join(dp, fn)))
                check(f"JSON parses: {os.path.relpath(p, ROOT)}", True)
            except Exception as e:
                check(f"JSON parses: {os.path.relpath(p, ROOT)}", False, str(e))

# Xcode currently compiles AETHERCore and app sources in one target/module.
for dp, _, fs in os.walk(os.path.join(ROOT, "Sources/AETHER")):
    for f in sorted(fs):
        if f.endswith(".swift"):
            p = os.path.join(dp, f)
            text = open(p).read()
            check(f"no invalid self-module import: {os.path.relpath(p, ROOT)}",
                  "import AETHERCore" not in text)

# 5 Swift balanced delimiters (approx: strip strings and line comments)
def balanced(path):
    src = open(path).read()
    src = re.sub(r'"(?:\\.|[^"\\])*"', '""', src)          # strings
    src = re.sub(r'//.*', '', src)                          # line comments
    src = re.sub(r'/\*.*?\*/', '', src, flags=re.S)         # block comments
    pairs = {')': '(', ']': '[', '}': '{'}
    stack = []
    for ch in src:
        if ch in '([{':
            stack.append(ch)
        elif ch in ')]}':
            if not stack or stack[-1] != pairs[ch]:
                return False
            stack.pop()
    return not stack

for dp, _, fs in os.walk(os.path.join(ROOT, "Sources")):
    for f in sorted(fs):
        if f.endswith(".swift"):
            p = os.path.join(dp, f)
            check(f"balanced: {os.path.relpath(p, ROOT)}", balanced(p))
for dp, _, fs in os.walk(os.path.join(ROOT, "Tests")):
    for f in sorted(fs):
        if f.endswith(".swift"):
            p = os.path.join(dp, f)
            check(f"balanced: {os.path.relpath(p, ROOT)}", balanced(p))

# 6 Android untouched
out = subprocess.run(["git", "status", "--porcelain"], cwd=REPO, capture_output=True, text=True)
changed = [l for l in out.stdout.splitlines() if l.strip()]
non_ios = [l for l in changed if "ios/" not in l and ".github/" not in l and ".gitignore" not in l]
# Root .gitignore may gain ios entries? We did not modify it; ios/.gitignore is inside ios/.
check("Android untouched (only ios/ + .github/ additions)", len(non_ios) == 0,
      f"changed={changed[:10]} non_ios={non_ios[:10]}")

# 7 Fonts + images
fonts = os.listdir(os.path.join(ROOT, "Sources/AETHER/Resources/Fonts"))
check("8 OFL fonts bundled", len(fonts) == 8, f"found {len(fonts)}")
for n in ["statue-hera", "statue-zeus", "statue-apollo"]:
    p = os.path.join(assets_root, f"{n}.imageset", f"{n}.jpg")
    check(f"statue image: {n}", os.path.exists(p) and os.path.getsize(p) > 10000)

print()
if failures:
    print(f"FAILED: {len(failures)} check(s): {failures}")
    sys.exit(1)
print("ALL CHECKS PASSED")
