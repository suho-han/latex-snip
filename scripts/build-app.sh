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

BUILD_FLAGS=""
VARIANT_SUFFIX=""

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
# Real paper crops used by the recognition-switch examples in settings.
if [ -d "$ROOT/Resources/Demos" ]; then
  cp -R "$ROOT/Resources/Demos" "$APP/Contents/Resources/Demos"
fi
printf 'APPL????' > "$APP/Contents/PkgInfo"

# The installed app remembers which checkout built it, so a bug report can name
# the source. Only HEAD exactly on a release tag makes this a *release* build:
# the update check never replaces a build made from a working checkout.
SOURCE_COMMIT="$(/usr/bin/git -C "$ROOT" rev-parse --short HEAD 2>/dev/null || echo unknown)"
SOURCE_BRANCH="$(/usr/bin/git -C "$ROOT" rev-parse --abbrev-ref HEAD 2>/dev/null || echo unknown)"
RELEASE_TAG=""
if [ -n "$LATEXSNIP_RELEASE_TAG" ]; then
  RELEASE_TAG="$LATEXSNIP_RELEASE_TAG"
else
  RELEASE_TAG="$(/usr/bin/git -C "$ROOT" describe --tags --exact-match --match 'v*' 2>/dev/null || true)"
fi
if [ -n "$RELEASE_TAG" ]; then
  echo "==> release build: $RELEASE_TAG"
else
  echo "==> development build (no release tag: the updater will not replace it)"
fi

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
    <key>NSAppTransportSecurity</key>
    <dict>
        <key>NSAllowsLocalNetworking</key>
        <true/>
    </dict>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSHumanReadableCopyright</key>
    <string>MIT License</string>
    <key>LaTeXSnipRepoPath</key>
    <string>$ROOT</string>
    <key>LaTeXSnipSourceCommit</key>
    <string>$SOURCE_COMMIT</string>
    <key>LaTeXSnipSourceBranch</key>
    <string>$SOURCE_BRANCH</string>
    <key>LaTeXSnipReleaseTag</key>
    <string>$RELEASE_TAG</string>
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

# codesign blocks inside CSSM_SignData when securityd cannot use the private key
# (screen locked / dark wake). Observed as a 50-minute hang with no output, so
# every attempt gets a deadline and a retry instead of waiting forever.
TIMEOUT_BIN="$(command -v timeout || command -v gtimeout || true)"
sign_with_deadline() {
  local secs="$1"
  shift
  if [ -n "$TIMEOUT_BIN" ]; then
    "$TIMEOUT_BIN" "$secs" "$@"
  else
    "$@"
  fi
}

# A killed codesign leaves Contents/MacOS/*.cstemp behind and the half-written
# signature seals that file, so the bundle fails verification afterwards.
clean_signing_debris() {
  /usr/bin/find "$APP" -name "*.cstemp" -delete 2>/dev/null || true
}

if [ -n "$SIGN_IDENTITY" ]; then
  clean_signing_debris
  /usr/bin/codesign --remove-signature "$APP" >/dev/null 2>&1 || true
  echo "==> signing with certificate: $SIGN_IDENTITY"
  signed=0
  attempt=1
  while [ "$attempt" -le 3 ]; do
    if sign_with_deadline 90 /usr/bin/codesign --force --sign "$SIGN_IDENTITY" --identifier "$BUNDLE_ID" "$APP"; then
      signed=1
      break
    fi
    clean_signing_debris
    /usr/bin/codesign --remove-signature "$APP" >/dev/null 2>&1 || true
    echo "==> codesign attempt $attempt did not finish (securityd busy: 화면을 깨우고 다시 시도하세요)"
    attempt=$((attempt + 1))
    sleep 3
  done
  if [ "$signed" -ne 1 ]; then
    echo "error: 코드 서명 실패 — 화면을 깨운 뒤 다시 실행하세요 (ad-hoc으로 대체하지 않습니다: TCC 권한이 초기화됩니다)" >&2
    exit 1
  fi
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

# Homebrew only loads casks from a tap, so the shipped file cannot be installed
# by path; its Ruby syntax is checked here and `scripts/cask-verify.sh` does the
# real install through a throwaway tap.
if /usr/bin/ruby -c "$CASK" >/dev/null 2>&1; then
  echo "cask syntax: ok"
else
  echo "error: cask is not valid Ruby" >&2
  exit 1
fi

echo
echo "bundle: $APP"
echo "signing:  $SIGNING_NOTE"
echo "size:   $(/usr/bin/du -sh "$APP" | /usr/bin/awk '{print $1}')"
