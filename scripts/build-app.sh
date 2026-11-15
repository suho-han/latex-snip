#!/bin/bash
# Builds dist/LaTeXSnip.app: release binary + Info.plist + icon, ad-hoc signed
# (no Developer ID, no notarization) and free of the quarantine attribute.
set -eo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

VERSION="0.1.0"
if [ -n "$LATEXSNIP_VERSION" ]; then VERSION="$LATEXSNIP_VERSION"; fi
BUILD_NUMBER="$(date +%Y%m%d%H%M)"
if [ -n "$LATEXSNIP_BUILD" ]; then BUILD_NUMBER="$LATEXSNIP_BUILD"; fi

BUNDLE_ID="dev.suhohan.LaTeXSnip"
APP="$ROOT/dist/LaTeXSnip.app"
XC="/usr/bin/xcrun"

# LATEXSNIP_NO_AI=1 builds a binary with no AI/network backend at all (only the
# on-device Apple Vision path). A separate scratch dir keeps both variants cached.
NO_AI="0"
if [ -n "$LATEXSNIP_NO_AI" ]; then NO_AI="$LATEXSNIP_NO_AI"; fi
BUILD_FLAGS=""
VARIANT_SUFFIX=""
AI_FLAG="false"
if [ "$NO_AI" = "1" ]; then
  BUILD_FLAGS="-Xswiftc -DLATEXSNIP_NO_AI --scratch-path $ROOT/.build-noai"
  VARIANT_SUFFIX="-noai"
  AI_FLAG="true"
fi
echo "==> variant: ai-free=$AI_FLAG"

echo "==> swift build -c release"
"$XC" swift build -c release --product LaTeXSnip $BUILD_FLAGS
BIN_DIR="$("$XC" swift build -c release --show-bin-path $BUILD_FLAGS)"
BIN="$BIN_DIR/LaTeXSnip"
if [ ! -x "$BIN" ]; then echo "missing binary: $BIN"; exit 1; fi

ICNS="$ROOT/dist/AppIcon.icns"
if [ ! -f "$ICNS" ]; then
  echo "==> generating icon"
  "$ROOT/scripts/make-icon.sh" "$ICNS"
fi

echo "==> assembling bundle"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/LaTeXSnip"
cp "$ICNS" "$APP/Contents/Resources/AppIcon.icns"
printf 'APPL????' > "$APP/Contents/PkgInfo"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>ko</string>
    <key>CFBundleExecutable</key>
    <string>LaTeXSnip</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>$BUNDLE_ID</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>LaTeXSnip</string>
    <key>CFBundleDisplayName</key>
    <string>LaTeXSnip</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>$VERSION</string>
    <key>CFBundleVersion</key>
    <string>$BUILD_NUMBER</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSApplicationCategoryType</key>
    <string>public.app-category.productivity</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSHumanReadableCopyright</key>
    <string>MIT License</string>
    <key>LaTeXSnipAIFree</key>
    <$AI_FLAG/>
</dict>
</plist>
PLIST

echo "==> clearing quarantine"
/usr/bin/xattr -cr "$APP"

# Why this matters: an ad-hoc signature makes the designated requirement
# "cdhash H<...>", so macOS drops the screen-recording grant on every rebuild.
# With a real (even self/Apple-Development) certificate the requirement becomes
# identifier + certificate, which survives rebuilds.
SIGN_IDENTITY=""
if [ -n "$LATEXSNIP_SIGN_IDENTITY" ]; then
  SIGN_IDENTITY="$LATEXSNIP_SIGN_IDENTITY"
else
  SIGN_IDENTITY="$(/usr/bin/security find-identity -v -p codesigning 2>/dev/null | /usr/bin/sed -n 's/.*"\(Apple Development:[^"]*\)".*/\1/p' | /usr/bin/head -1)"
fi

if [ -n "$SIGN_IDENTITY" ]; then
  echo "==> signing with certificate: $SIGN_IDENTITY"
  /usr/bin/codesign --force --sign "$SIGN_IDENTITY" --identifier "$BUNDLE_ID" "$APP"
  SIGNING_NOTE="certificate: $SIGN_IDENTITY (TCC grant survives rebuilds)"
else
  echo "==> no signing certificate found, falling back to ad-hoc"
  /usr/bin/codesign --force --sign - --identifier "$BUNDLE_ID" "$APP"
  SIGNING_NOTE="ad-hoc (macOS forgets the screen-recording grant after every rebuild)"
fi

echo "==> verifying signature"
/usr/bin/codesign --verify --strict --verbose=2 "$APP"
/usr/bin/codesign -dv "$APP" 2>&1 | /usr/bin/grep -E "Identifier|Format|CodeDirectory|Signature|TeamIdentifier|Authority" || true
echo "designated requirement: $(/usr/bin/codesign -d -r- "$APP" 2>&1 | /usr/bin/tail -1)"

if /usr/bin/xattr -p com.apple.quarantine "$APP" >/dev/null 2>&1; then
  echo "ERROR: quarantine attribute still present"; exit 1
fi
echo "quarantine: absent"

if /usr/bin/spctl -a -t exec "$APP" >/dev/null 2>&1; then
  echo "gatekeeper: accepted"
else
  echo "gatekeeper: rejected (expected for ad-hoc signatures; quarantine-free installs still launch)"
fi

ZIP="$ROOT/dist/LaTeXSnip-$VERSION$VARIANT_SUFFIX.zip"
rm -f "$ZIP"
/usr/bin/ditto -c -k --sequesterRsrc --keepParent "$APP" "$ZIP"
SHA="$(/usr/bin/shasum -a 256 "$ZIP" | /usr/bin/awk '{print $1}')"
echo "zip: $ZIP"
echo "sha256: $SHA"

CASK="$ROOT/dist/latexsnip.rb"
/usr/bin/sed -e "s/__VERSION__/$VERSION/" -e "s/__SHA__/$SHA/" \
  "$ROOT/packaging/latexsnip.rb.template" > "$CASK"
echo "cask: $CASK"

echo
echo "bundle: $APP"
echo "variant: ai-free=$AI_FLAG"
echo "signing:  $SIGNING_NOTE"
echo "size:   $(/usr/bin/du -sh "$APP" | /usr/bin/awk '{print $1}')"
