#!/bin/bash
# Prepares a release: version bump → build/sign → zip → draft → approval request.
#
# 사용:
#   ./scripts/release.sh auto             # 다음 버전을 커밋에서 계산한다 (scripts/next-version.sh)
#   ./scripts/release.sh 0.2.0            # 버전을 직접 정한다
#   ./scripts/release.sh 0.2.0 --dry-run  # 무엇을 할지 출력만 한다
#
# 서명 인증서가 이 Mac 에만 있어서 빌드는 여기서 하고, 공개는 GitHub 에서 한다.
# 이 스크립트는 초안만 올린다. main 의 버전 커밋·v<버전> 태그·공개 릴리스는
# Actions 의 release 워크플로를 승인해야 만들어진다(scripts/publish-release.sh).
# 앱은 공개 릴리스만 보므로 승인 전에는 아무도 새 빌드를 받지 않는다.
set -eo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

VERSION="$1"
if [ -z "$VERSION" ]; then
  echo "usage: scripts/release.sh <version|auto> [--dry-run]   예: scripts/release.sh 0.2.0" >&2
  exit 2
fi
DRY_RUN=0
if [ "${2:-}" = "--dry-run" ]; then DRY_RUN=1; fi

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
/usr/bin/git fetch -q --tags --force origin main
if [ "$(git rev-parse HEAD)" != "$(git rev-parse origin/main)" ]; then
  echo "main 이 원격과 다릅니다 — pull/push 로 맞춘 뒤 다시 실행하세요" >&2
  exit 3
fi
REVIEWERS="$(gh api 'repos/{owner}/{repo}/environments/release' \
  --jq '[.protection_rules[]? | select(.type == "required_reviewers") | .reviewers[]?] | length' 2>/dev/null || true)"
if ! [[ "$REVIEWERS" =~ ^[1-9][0-9]*$ ]]; then
  echo "GitHub 의 release 환경에 승인자가 없습니다 — Settings ▸ Environments ▸ release ▸ Required reviewers" >&2
  exit 3
fi

if [ "$VERSION" = "auto" ]; then VERSION="$("$ROOT/scripts/next-version.sh")"; fi
if ! [[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "버전은 X.Y.Z 로 적으세요: $VERSION" >&2
  exit 2
fi
TAG="v$VERSION"
RELEASE_BRANCH="release/$TAG"
ZIP="dist/LaTeXSnip-$VERSION.zip"
NOTES="dist/release-notes-$VERSION.md"
CURRENT_VERSION="$(/usr/bin/sed -n 's/^VERSION="\(.*\)"$/\1/p' scripts/build-app.sh | head -1)"
# 같은 번호로 다시 올리는 것은 버전이 넘어가지 않으므로 커밋 종류를 따지지 않는다.
if git rev-parse -q --verify "refs/tags/$TAG" >/dev/null; then
  if [ "$CURRENT_VERSION" != "$VERSION" ]; then
    echo "태그 $TAG 이 이미 있습니다 (지금 버전 $CURRENT_VERSION)" >&2
    exit 3
  fi
  echo "  이미 $TAG 이 있습니다 — 승인하면 같은 번호의 릴리스·태그를 교체합니다"
else
  "$ROOT/scripts/next-version.sh" >/dev/null
fi
echo "  체크아웃: $(git rev-parse --short HEAD) ($BRANCH)"
echo "  지금 버전: $CURRENT_VERSION → 릴리스 버전: $VERSION"

step "버전 고정: $VERSION ($RELEASE_BRANCH)"
# The bump stays off main until the release is approved.
if [ "$DRY_RUN" = "0" ]; then trap '/usr/bin/git checkout -q main' EXIT; fi
run /usr/bin/git checkout -q -B "$RELEASE_BRANCH"
if [ "$CURRENT_VERSION" = "$VERSION" ]; then
  echo "  이미 $VERSION 이라 버전 커밋은 건너뜁니다"
else
  # The install links name the zip, so they move with the version.
  for file in scripts/build-app.sh scripts/install.sh Sources/LaTeXSnip/Settings.swift \
              README.md README.en.md docs/install.md docs/install.en.md; do
    if [ "$DRY_RUN" = "1" ]; then echo "  (dry-run) $file: $CURRENT_VERSION → $VERSION"; continue; fi
    TEXT="$(/usr/bin/sed -e "s/^VERSION=\".*\"\$/VERSION=\"$VERSION\"/" \
      -e "s/static let version = \".*\"\$/static let version = \"$VERSION\"/" \
      -e "s/LaTeXSnip-$CURRENT_VERSION\.zip/LaTeXSnip-$VERSION.zip/g" "$file")"
    printf '%s\n' "$TEXT" > "$file"
  done
  run /usr/bin/git -c commit.gpgsign=false commit -qam "chore(release): $VERSION"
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

step "초안 올리기"
if [ "$DRY_RUN" = "1" ]; then
  echo "  (dry-run) git push -f origin $RELEASE_BRANCH"
  echo "  (dry-run) gh release create $TAG $ZIP $ZIP.sha256 --draft"
  echo "  (dry-run) gh workflow run release.yml -f version=$VERSION"
  echo
  echo "dry-run 끝. 실제로 만들려면 --dry-run 없이 다시 실행하세요."
  exit 0
fi
SHA="$(git rev-parse HEAD)"
/usr/bin/git push -q -f origin "$RELEASE_BRANCH"
draft_ids() {
  gh api 'repos/{owner}/{repo}/releases?per_page=100' \
    --jq ".[] | select(.draft and .tag_name == \"$TAG\") | .id"
}
# 승인되지 않은 같은 번호의 예전 초안은 버린다(공개된 릴리스는 건드리지 않는다).
for id in $(draft_ids); do gh api -X DELETE "repos/{owner}/{repo}/releases/$id"; done
gh release create "$TAG" "$ZIP" "$ZIP.sha256" --draft --target "$SHA" \
  --title "LaTeXSnip $VERSION" \
  --notes-file "$NOTES"
RELEASE_ID="$(draft_ids)"

step "승인 요청"
gh workflow run release.yml --ref main -f version="$VERSION" -f release_id="$RELEASE_ID"
echo "  아직 공개되지 않았습니다. 아래에서 'release $VERSION' ▸ Review deployments ▸ Approve and deploy 를 누르세요."
echo "  $(gh repo view --json url --jq .url)/actions/workflows/release.yml"
echo "  공개된 뒤: git pull  (버전 커밋이 main 에 들어옵니다)"
