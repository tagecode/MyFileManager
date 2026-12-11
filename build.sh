#!/bin/zsh
# Builds MyFileManager and installs it to ~/Applications/MyFileManager.app.
# Build products live in ~/Library/Developer/MyFileManager, outside the repo.
#
# Usage: ./build.sh              release build, install
#        ./build.sh --debug      debug build, install
#        ./build.sh --open       install, then quit the running copy and open the new one
#        ./build.sh --universal  release build for arm64 and x86_64
set -euo pipefail
here=${0:A:h}
name="MyFileManager"
config="release"
open_after=0
universal=0
for arg in "$@"; do
  case "$arg" in
    --debug) config="debug" ;;
    --open) open_after=1 ;;
    --universal) universal=1 ;;
    *) echo "unknown option: $arg"; exit 1 ;;
  esac
done

scratch="$HOME/Library/Developer/$name/build"
args=(-c "$config" --package-path "$here" --scratch-path "$scratch")
if (( universal )); then
  args+=(--arch arm64 --arch x86_64)
fi

swift build "${args[@]}" 2>&1 | grep -E "error|warning|Build complete" | grep -v "^\[" || true

if (( universal )); then
  bin="$scratch/apple/Products/${(C)config}/$name"
else
  bin="$scratch/$config/$name"
fi
[[ -x "$bin" ]] || { echo "build failed: $bin missing"; exit 1; }

# swift build can report success while an edited file failed to compile. Catch that.
stale=$(find "$here/Sources" -name '*.swift' -newer "$bin" | head -1)
if [[ -n "$stale" ]]; then
  echo "build failed: binary is older than $stale"
  swift build "${args[@]}" 2>&1 | grep -E "error|warning" | head -20
  exit 1
fi

# Sign with an Apple Development certificate when one exists (keeps TCC
# permissions across rebuilds). Otherwise sign ad hoc, which is fine for a
# local build and for the unsigned release zip.
identity="${SIGN_IDENTITY:-}"
if [[ -z "$identity" ]]; then
  identity=$(security find-identity -v -p codesigning 2>/dev/null | grep -m1 -o '"Apple Development: [^"]*"' | tr -d '"' || true)
fi
[[ -n "$identity" ]] || identity=-

app="$HOME/Applications/$name.app"
mkdir -p "$HOME/Applications"
# A running copy keeps the old bundle open; quit it before replacing the app.
osascript -e 'quit app id "com.tagecode.MyFileManager"' 2>/dev/null || true
sleep 0.4
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin" "$app/Contents/MacOS/$name"
sed -e "s/__BUILD__/$(date +%Y%m%d%H%M)/" "$here/Info.plist.in" > "$app/Contents/Info.plist"

# Icon/AppIcon.icon -> Resources/Assets.car + AppIcon.icns, rebuilt when changed.
if [[ -d "$here/Icon/AppIcon.icon" ]]; then
  car="$here/Resources/Assets.car"
  if [[ ! -f "$car" || -n "$(find "$here/Icon/AppIcon.icon" -newer "$car" | head -1)" ]]; then
    "$here/tools/make_icon.sh"
  fi
  if [[ -f "$car" ]]; then
    cp -X "$car" "$app/Contents/Resources/"
    cp -X "$here/Resources/AppIcon.icns" "$app/Contents/Resources/"
  fi
fi

# Localizations: compile the string catalog into en/zh-Hans .strings, then
# merge them with InfoPlist.strings in the app bundle.
if [[ -f "$here/Localization/Localizable.xcstrings" ]]; then
  loc="$scratch/localization"
  rm -rf "$loc"
  xcrun xcstringstool compile "$here/Localization/Localizable.xcstrings" \
    --output-directory "$loc" --language en --language zh-Hans
  for lang in en zh-Hans; do
    mkdir -p "$app/Contents/Resources/$lang.lproj"
    cp -X "$loc/$lang.lproj/"* "$app/Contents/Resources/$lang.lproj/"
    cp -X "$here/Localization/$lang.lproj/InfoPlist.strings" "$app/Contents/Resources/$lang.lproj/"
  done
fi

xattr -cr "$app"
codesign --force --sign "$identity" "$app" 2>&1 | grep -v "replacing existing signature" || true
echo "installed $app (signed: ${identity})"

if (( open_after )); then
  open "$app"
fi
