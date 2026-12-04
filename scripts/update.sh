#!/bin/bash
# git 기반 자체 업데이트: fast-forward → 재빌드 → /Applications 재설치 → 재실행.
#
# 사용:
#   ./scripts/update.sh [저장소경로] [원격] [브랜치]
#   LaTeXSnip --update-apply          (앱 바이너리가 이 스크립트를 부른다)
#
# 설계 원칙
# - 로컬 수정 사항이 있으면 아무것도 하지 않고 exit 3 으로 끝난다(덮어쓰지 않는다).
# - fast-forward 만 한다. 갈라진 이력은 사람이 판단한다.
# - 빌드/서명/설치/재실행은 기존 build-app.sh · install.sh 를 그대로 쓴다.
# - 앱이 백그라운드로 띄우면 출력은 ~/Library/Logs/LaTeXSnip-update.log 로 간다.
set -eo pipefail

ROOT="$1"
if [ -z "$ROOT" ]; then ROOT="$(cd "$(dirname "$0")/.." && pwd)"; fi
REMOTE="$2"
if [ -z "$REMOTE" ]; then REMOTE="origin"; fi
BRANCH="$3"

cd "$ROOT"
LOG_DIR="$HOME/Library/Logs"
mkdir -p "$LOG_DIR"
INTERACTIVE=0
if [ -n "$LATEXSNIP_UPDATE_INTERACTIVE" ]; then INTERACTIVE="$LATEXSNIP_UPDATE_INTERACTIVE"; fi
if [ "$INTERACTIVE" != "1" ]; then
  exec >> "$LOG_DIR/LaTeXSnip-update.log" 2>&1
fi

echo
echo "=== update $(date '+%Y-%m-%d %H:%M:%S') root=$ROOT remote=$REMOTE branch=$BRANCH"

fail() { echo "update: FAILED: $*"; exit 1; }

[ -d "$ROOT/.git" ] || fail "git 저장소가 아닙니다: $ROOT"

CURRENT="$(git -C "$ROOT" rev-parse --abbrev-ref HEAD)"
if [ -z "$BRANCH" ]; then BRANCH="$CURRENT"; fi
if [ "$BRANCH" != "$CURRENT" ]; then
  fail "체크아웃 브랜치($CURRENT)가 업데이트 브랜치($BRANCH)와 다릅니다"
fi

DIRTY="$(git -C "$ROOT" status --porcelain --untracked-files=no || true)"
if [ -n "$DIRTY" ]; then
  echo "$DIRTY"
  echo "update: 로컬 수정 사항이 있어 중단합니다 (덮어쓰지 않습니다)"
  exit 3
fi

echo "update: fetch $REMOTE"
git -C "$ROOT" fetch --quiet --prune "$REMOTE" || fail "fetch 실패 (네트워크/인증 확인)"
echo "update: fast-forward → $REMOTE/$BRANCH"
git -C "$ROOT" merge --ff-only "$REMOTE/$BRANCH" || fail "fast-forward 실패 (원격 이력이 갈라졌습니다)"
NEW="$(git -C "$ROOT" rev-parse --short HEAD)"
echo "update: now at $NEW"

echo "update: build"
"$ROOT/scripts/build-app.sh"
echo "update: install (설치 스크립트가 실행 중인 앱을 종료하고 새 빌드를 띄웁니다)"
"$ROOT/scripts/install.sh"

echo "update: done at $NEW ($(date '+%Y-%m-%d %H:%M:%S'))"
