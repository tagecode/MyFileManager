#!/bin/zsh
# Fails when a localization key is missing, when the two languages drift, or
# when user-visible Chinese is hardcoded in Swift. Run by CI.
set -euo pipefail
here=${0:A:h:h}
catalog="$here/Localization/Localizable.xcstrings"
[[ -f "$catalog" ]] || { echo "missing $catalog"; exit 1; }

python3 - "$catalog" "$here" <<'PY'
import json, pathlib, subprocess, sys

catalog = pathlib.Path(sys.argv[1])
root = pathlib.Path(sys.argv[2])
data = json.loads(catalog.read_text(encoding="utf-8"))
if data.get("sourceLanguage") != "en":
    sys.exit("sourceLanguage must be en")

problems = []
for key, entry in data.get("strings", {}).items():
    localizations = entry.get("localizations", {})
    for lang in ("en", "zh-Hans"):
        node = localizations.get(lang)
        if not node:
            problems.append(f"{key}: missing {lang}")
            continue
        if "variations" in node:
            plural = node["variations"].get("plural", {})
            if not plural.get("other"):
                problems.append(f"{key}: {lang} plural has no other form")
        elif not node.get("stringUnit", {}).get("value"):
            problems.append(f"{key}: empty {lang} value")

def strings_keys(path):
    out = subprocess.check_output(["plutil", "-convert", "json", "-o", "-", str(path)])
    return set(json.loads(out))

for lang in ("en", "zh-Hans"):
    info = root / "Localization" / f"{lang}.lproj" / "InfoPlist.strings"
    if not info.exists():
        problems.append(f"missing {info}")
        continue
    if strings_keys(info) != {"CFBundleDisplayName", "CFBundleName", "NSHumanReadableCopyright"}:
        problems.append(f"{info}: unexpected keys")

patterns = ["Sources/**/*.swift", "Tests/**/*.swift"]
for pattern in patterns:
    for path in root.glob(pattern):
        text = path.read_text(encoding="utf-8")
        if any("\u4e00" <= ch <= "\u9fff" for ch in text):
            problems.append(f"{path.relative_to(root)}: hardcoded Chinese text")

if problems:
    print("localization check failed:")
    print("\n".join(f"  - {problem}" for problem in problems))
    sys.exit(1)
print(f"localization OK: {len(data['strings'])} keys, en + zh-Hans, no hardcoded Chinese")
PY
