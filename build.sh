#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_OUT="$ROOT_DIR/Chrome Remake.app"
TMP_DIR="$(mktemp -d)"
cleanup() {
  hdiutil detach "$TMP_DIR/mnt" 2>/dev/null || true
  rm -rf "$TMP_DIR"
}
trap cleanup EXIT

echo "[1/5] Downloading latest Google Chrome DMG..."
curl -L --progress-bar -o "$TMP_DIR/googlechrome.dmg" \
  "https://dl.google.com/chrome/mac/universal/stable/GGRO/googlechrome.dmg"

echo "[2/5] Extracting Chrome Remake.app..."
mkdir -p "$TMP_DIR/mnt"
hdiutil attach -nobrowse -readonly -mountpoint "$TMP_DIR/mnt" "$TMP_DIR/googlechrome.dmg"
rm -rf "$APP_OUT"
ditto "$TMP_DIR/mnt/Google Chrome.app" "$APP_OUT"
hdiutil detach "$TMP_DIR/mnt"

VER="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP_OUT/Contents/Info.plist")"
echo "Detected Chrome version: $VER"

echo "[3/5] Renaming bundle identifier and Info.plist metadata..."
python3 - <<PY
import os, plistlib
app = "$APP_OUT"
main_plist = os.path.join(app, "Contents/Info.plist")
with open(main_plist, "rb") as f:
    pl = plistlib.load(f)
pl["CFBundleExecutable"] = "Chrome Remake"
pl["CFBundleIdentifier"] = "com.remake.Chrome"
pl["CFBundleName"] = "Chrome Remake"
pl["CFBundleDisplayName"] = "Chrome Remake"
pl["LSMinimumSystemVersion"] = "10.15"
with open(main_plist, "wb") as f:
    plistlib.dump(pl, f)

for root, _, files in os.walk(app):
    for fn in files:
        if fn == "Info.plist":
            p = os.path.join(root, fn)
            if p == main_plist:
                continue
            with open(p, "rb") as f:
                hpl = plistlib.load(f)
            changed = False
            if "LSMinimumSystemVersion" in hpl:
                hpl["LSMinimumSystemVersion"] = "10.15"
                changed = True
            if isinstance(hpl.get("CFBundleIdentifier"), str) and "com.google.Chrome" in hpl["CFBundleIdentifier"]:
                hpl["CFBundleIdentifier"] = hpl["CFBundleIdentifier"].replace("com.google.Chrome", "com.remake.Chrome")
                changed = True
            if changed:
                with open(p, "wb") as f:
                    plistlib.dump(hpl, f)
PY

rm -f "$APP_OUT/Contents/MacOS/Google Chrome"

echo "[4/5] Compiling 10.15 compatibility shim & launcher..."
LIB_DIR="$APP_OUT/Contents/Frameworks/Google Chrome Framework.framework/Versions/$VER/Libraries"
clang++ -arch x86_64 -mmacosx-version-min=10.15 -shared -fobjc-arc \
  -framework Foundation -framework AppKit -framework CoreGraphics \
  -framework CoreText -framework CoreVideo -framework CoreServices -framework Security -framework GameController \
  -Wl,-reexport_framework,ApplicationServices -Wl,-reexport_framework,AVFoundation \
  -install_name "@loader_path/Libraries/libchrome1015shim.dylib" \
  -o "$LIB_DIR/libchrome1015shim.dylib" \
  "$ROOT_DIR/src/chrome1015shim.mm"

sed "s/158.0.8127.108/$VER/g" "$ROOT_DIR/src/launcher.c" > "$TMP_DIR/launcher.c"
clang -arch x86_64 -mmacosx-version-min=10.15 -O2 \
  -o "$APP_OUT/Contents/MacOS/Chrome Remake" \
  "$TMP_DIR/launcher.c"

echo "[5/5] Patching Mach-O binaries (minos 10.15 + LC_DYLD_INFO_ONLY + symbol rebinding)..."
python3 "$ROOT_DIR/src/patch_macho_1015.py" "$APP_OUT" "$VER"
xattr -cr "$APP_OUT"

echo "Done! Built: $APP_OUT ($VER)"
