#!/bin/bash
# Publishes a release: version bump → build/sign → zip → tag → GitHub release.
#
# 사용:
#   ./scripts/release.sh 0.2.0            # 실제로 릴리스한다
#   ./scripts/release.sh 0.2.0 --dry-run  # 무엇을 할지 출력만 한다
#
# 릴리스가 곧 업데이트 채널이다. 앱은 공개 릴리스 피드
# (api.github.com/.../releases/latest)만 익명으로 확인하고, 태그가 없는 빌드
# (개발 체크아웃 빌드)는 스스로를 교체하지 않는다. 그래서 릴리스는 반드시
# ① 버전이 올라간 커밋 ② 그 커밋에 붙은 v<버전> 태그 ③ zip 자산 셋이 함께 있어야 한다.
set -eo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

VERSION="$1"
if [ -z "$VERSION" ]; then
  echo "usage: scripts/release.sh <version> [--dry-run]   예: scripts/release.sh 0.2.0" >&2
  exit 2
fi
DRY_RUN=0
if [ "${2:-}" = "--dry-run" ]; then DRY_RUN=1; fi

TAG="v$VERSION"
ZIP="dist/LaTeXSnip-$VERSION.zip"
NOTES="dist/release-notes-$VERSION.md"

step() { echo; echo "=== $*"; }
run() {
  if [ "$DRY_RUN" = "1" ]; then echo "  (dry-run) $*"; else "$@"; fi
}

step "사전 확인"
BRANCH="$(git rev-parse --abbrev-ref HEAD)"
if [ "$BRANCH" != "main" ]; then
  echo "릴리스는 main 에서만 만듭니다 (지금: $BRANCH)" >&2
  exit 3
fi
if [ -n "$(git status --porcelain --untracked-files=no)" ]; then
  echo "커밋하지 않은 수정이 있습니다 — 릴리스에 섞이지 않도록 먼저 정리하세요" >&2
  git status --short
  exit 3
fi
if git rev-parse -q --verify "refs/tags/$TAG" >/dev/null; then
  echo "태그 $TAG 이 이미 있습니다" >&2
  exit 3
fi
CURRENT_VERSION="$(/usr/bin/sed -n 's/^VERSION="\(.*\)"$/\1/p' scripts/build-app.sh | head -1)"
echo "  체크아웃: $(git rev-parse --short HEAD) ($BRANCH)"
echo "  지금 버전: $CURRENT_VERSION → 릴리스 버전: $VERSION"
if [ "$CURRENT_VERSION" = "$VERSION" ] && git rev-parse -q --verify "refs/tags/v$CURRENT_VERSION" >/dev/null; then
  echo "이미 $CURRENT_VERSION 릴리스가 있습니다 — scripts/build-app.sh 의 VERSION 을 올린 커밋을 먼저 만드세요" >&2
  exit 3
fi
if [ -n "$(git log --oneline "origin/main..HEAD" 2>/dev/null)" ]; then
  echo "  원격에 없는 커밋이 있습니다 — 릴리스 전에 push 하세요:"
  git log --oneline "origin/main..HEAD" | head -5
fi

step "버전 고정: $VERSION"
if [ "$CURRENT_VERSION" = "$VERSION" ]; then
  echo "  이미 $VERSION 이라 버전 커밋은 건너뜁니다 (첫 릴리스)"
else
  run /usr/bin/sed -i '' "s/^VERSION=\".*\"$/VERSION=\"$VERSION\"/" scripts/build-app.sh
  run /usr/bin/git -c commit.gpgsign=false add scripts/build-app.sh
  run /usr/bin/git -c commit.gpgsign=false commit -m "release: $VERSION"
fi

step "빌드·서명"
if [ "$DRY_RUN" = "1" ]; then
  echo "  (dry-run) LATEXSNIP_VERSION=$VERSION LATEXSNIP_RELEASE_TAG=$TAG scripts/build-app.sh"
else
  LATEXSNIP_VERSION="$VERSION" LATEXSNIP_RELEASE_TAG="$TAG" "$ROOT/scripts/build-app.sh"
fi

step "서명 확인"
if [ "$DRY_RUN" = "1" ]; then
  echo "  (dry-run) codesign --verify --deep --strict dist/LaTeXSnip.app"
else
  /usr/bin/codesign --verify --deep --strict dist/LaTeXSnip.app
  /usr/bin/codesign -dv --verbose=4 dist/LaTeXSnip.app 2>&1 | /usr/bin/grep -E "Authority|TeamIdentifier" | head -2
fi

step "zip 만들기: $ZIP"
run /bin/rm -f "$ZIP"
if [ "$DRY_RUN" = "1" ]; then
  echo "  (dry-run) ditto -c -k --keepParent dist/LaTeXSnip.app $ZIP"
else
  /usr/bin/ditto -c -k --keepParent dist/LaTeXSnip.app "$ZIP"
  /usr/bin/shasum -a 256 "$ZIP" | /usr/bin/tee "$ZIP.sha256"
fi

step "릴리스 노트"
SINCE="$(git describe --tags --abbrev=0 2>/dev/null || git rev-list --max-parents=0 HEAD)"
if [ "$DRY_RUN" = "1" ]; then
  echo "  (dry-run) git log --oneline $SINCE..HEAD > $NOTES"
else
  /usr/bin/git log --oneline "$SINCE..HEAD" > "$NOTES"
  echo "  $NOTES ($(wc -l < "$NOTES" | tr -d ' ') 줄)"
fi

step "태그·푸시"
run /usr/bin/git tag -a "$TAG" -m "LaTeXSnip $VERSION"
run /usr/bin/git push origin main
run /usr/bin/git push origin "$TAG"

step "GitHub 릴리스"
if [ "$DRY_RUN" = "1" ]; then
  echo "  (dry-run) gh release create $TAG $ZIP $ZIP.sha256 --title \"LaTeXSnip $VERSION\" --notes-file $NOTES"
  echo
  echo "dry-run 끝. 실제로 만들려면 --dry-run 없이 다시 실행하세요."
  exit 0
fi
gh release create "$TAG" "$ZIP" "$ZIP.sha256" \
  --title "LaTeXSnip $VERSION" \
  --notes-file "$NOTES"
echo
echo "릴리스 완료: $TAG (자산 $ZIP)"
echo "설치: brew upgrade --cask latexsnip  또는  앱 메뉴 ▸ 업데이트 확인"
