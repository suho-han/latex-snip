#!/bin/bash
# Installs LaTeXSnip.app into /Applications and launches it.
#
# No Developer ID is needed: the bundle is installed without the
# com.apple.quarantine attribute, which is the only thing Gatekeeper inspects
# for launch. Same mechanism Homebrew casks use.
set -eo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TARGET_DIR="/Applications"
APP_NAME="LaTeXSnip.app"
BUNDLE_ID="dev.suhohan.LaTeXSnip"
# 앱의 설정은 번들 도메인이 아니라 이 suite 에 저장된다(SettingsStore.suiteName).
SETTINGS_SUITE="LaTeXSnip.settings"

SOURCE=""
if [ "$1" = "--app" ]; then SOURCE="$2"; fi
if [ "$1" = "--zip" ]; then SOURCE="$2"; fi

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

if [ -z "$SOURCE" ]; then
  if [ -d "$ROOT/dist/LaTeXSnip.app" ]; then
    echo "==> using local build: $ROOT/dist/LaTeXSnip.app"
    SOURCE="$ROOT/dist/LaTeXSnip.app"
  else
    ZIP_URL="https://github.com/suho-han/latex-snip/releases/latest/download/LaTeXSnip-0.1.0.zip"
    echo "==> downloading $ZIP_URL"
    if ! /usr/bin/curl -fL "$ZIP_URL" -o "$WORK/LaTeXSnip.zip"; then
      echo "릴리스 zip 을 받을 수 없습니다: $ZIP_URL" >&2
      echo "저장소를 클론한 뒤 ./scripts/build-app.sh 로 먼저 빌드하세요." >&2
      exit 1
    fi
    SOURCE="$WORK/LaTeXSnip.zip"
  fi
fi

if [ -d "$SOURCE" ]; then
  /usr/bin/ditto "$SOURCE" "$WORK/$APP_NAME"
else
  /usr/bin/ditto -x -k "$SOURCE" "$WORK"
fi
if [ ! -d "$WORK/$APP_NAME" ]; then
  echo "bundle not found in $SOURCE"
  exit 1
fi

echo "==> installing to $TARGET_DIR"
# 설치한 zip 의 sha256 을 앱의 '설치된 자산 digest' 로 기록한다. 업데이터가
# 설치할 때와 같은 상태가 되어, 수동 설치와 재발행이 겹칠 때 --update-check 가
# 이미 설치한 빌드를 '새 빌드'로 다시 알리지 않는다(유령 업데이트 방지).
SOURCE_DIGEST=""
if [ -f "$SOURCE" ]; then
  SOURCE_DIGEST="$(/usr/bin/shasum -a 256 "$SOURCE" | /usr/bin/awk '{print $1}')"
fi
/usr/bin/osascript -e "quit app id \"$BUNDLE_ID\"" >/dev/null 2>&1 || true
/usr/bin/pkill -f "$TARGET_DIR/$APP_NAME/Contents/MacOS/LaTeXSnip" >/dev/null 2>&1 || true
sleep 0.3
if [ -d "$TARGET_DIR/$APP_NAME" ]; then rm -rf "$TARGET_DIR/$APP_NAME"; fi
/usr/bin/ditto "$WORK/$APP_NAME" "$TARGET_DIR/$APP_NAME"
/usr/bin/xattr -dr com.apple.quarantine "$TARGET_DIR/$APP_NAME" >/dev/null 2>&1 || true
/usr/bin/codesign --verify --strict "$TARGET_DIR/$APP_NAME"

if /usr/bin/xattr -p com.apple.quarantine "$TARGET_DIR/$APP_NAME" >/dev/null 2>&1; then
  echo "WARNING: quarantine still set"
else
  echo "==> quarantine cleared"
fi

if [ -n "$SOURCE_DIGEST" ]; then
  /usr/bin/defaults write "$SETTINGS_SUITE" updateInstalledDigest "$SOURCE_DIGEST"
  echo "==> recorded installed asset digest: $(echo "$SOURCE_DIGEST" | /usr/bin/cut -c1-12)…"
fi

/usr/bin/open "$TARGET_DIR/$APP_NAME"
echo
echo "설치 완료: $TARGET_DIR/$APP_NAME"
echo "1) 시스템 설정 > 개인정보 보호 및 보안 > 화면 기록 에서 LaTeXSnip을 켜세요 (켠 뒤 앱 재실행)."
echo "2) 단축키 ⌘⇧X 로 수식을 캡처하세요. 첫 클릭으로 시작점, 두 번째 클릭으로 영역 확정."
echo "3) 변환된 LaTeX가 클립보드에 복사됩니다."
