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

/usr/bin/open "$TARGET_DIR/$APP_NAME"
echo
echo "설치 완료: $TARGET_DIR/$APP_NAME"
echo "1) 시스템 설정 > 개인정보 보호 및 보안 > 화면 기록 에서 LaTeXSnip을 켜세요 (켠 뒤 앱 재실행)."
echo "2) 단축키 ⌃⌥⌘L 로 수식을 캡처하세요. 첫 클릭으로 시작점, 두 번째 클릭으로 영역 확정."
echo "3) 변환된 LaTeX가 클립보드에 복사됩니다."
