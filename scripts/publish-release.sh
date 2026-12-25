#!/bin/bash
# Runs inside .github/workflows/release.yml, never by hand: turns the draft that
# scripts/release.sh uploaded into the public release.
#
#   publish-release.sh inspect   승인 전: 초안을 검사하고 무엇을 승인하는지 요약한다
#   publish-release.sh publish   승인 후: main 이동 → 태그 → 공개
#
# Env: GH_TOKEN, GITHUB_REPOSITORY, VERSION, RELEASE_ID, and for publish
# EXPECTED_SHA / EXPECTED_DIGEST, which pin it to exactly what was approved.
set -eo pipefail
cd "$(dirname "$0")/.."

fail() { echo "error: $*" >&2; exit 1; }

[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail "버전 형식이 아닙니다: $VERSION"
[[ "$RELEASE_ID" =~ ^[0-9]+$ ]] || fail "릴리스 id 가 아닙니다: $RELEASE_ID"
TAG="v$VERSION"
ZIP="LaTeXSnip-$VERSION.zip"
API="repos/$GITHUB_REPOSITORY"

# GitHub silently creates a missing environment without any reviewer, and the
# job would then publish unapproved. Refuse instead.
reviewers="$(gh api "$API/environments/release" \
  --jq '[.protection_rules[]? | select(.type == "required_reviewers") | .reviewers[]?] | length' || true)"
[[ "$reviewers" =~ ^[1-9][0-9]*$ ]] || fail "release 환경에 승인자(Required reviewers)가 없습니다 — Settings ▸ Environments ▸ release"

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
gh api "$API/releases/$RELEASE_ID" > "$work/release.json"
field() { jq -r "$1" "$work/release.json"; }

[ "$(field .draft)" = "true" ] || fail "초안이 아닙니다 (이미 공개됐거나 다른 릴리스)"
[ "$(field .tag_name)" = "$TAG" ] || fail "초안의 태그가 $TAG 이 아닙니다"
SHA="$(field .target_commitish)"
[[ "$SHA" =~ ^[0-9a-f]{40}$ ]] || fail "초안이 커밋을 가리키지 않습니다: $SHA"

git fetch -q origin main "refs/heads/release/$TAG"
git merge-base --is-ancestor origin/main "$SHA" || fail "빌드한 뒤 main 이 바뀌었습니다 — release.sh 를 다시 실행하세요"
git show "$SHA:scripts/build-app.sh" | grep -qxF "VERSION=\"$VERSION\"" || fail "커밋의 버전이 $VERSION 이 아닙니다"

for name in "$ZIP" "$ZIP.sha256"; do
  asset="$(jq -r --arg n "$name" '.assets[] | select(.name == $n) | .id' "$work/release.json")"
  [ -n "$asset" ] || fail "자산이 없습니다: $name"
  gh api -H "Accept: application/octet-stream" "$API/releases/assets/$asset" > "$work/$name"
done
DIGEST="$(sha256sum "$work/$ZIP" | cut -d' ' -f1)"
[ "$(cut -d' ' -f1 < "$work/$ZIP.sha256")" = "$DIGEST" ] || fail "zip 과 체크섬이 다릅니다"

case "${1:-}" in
  inspect)
    printf 'sha=%s\ndigest=%s\n' "$SHA" "$DIGEST" >> "$GITHUB_OUTPUT"
    {
      echo "## LaTeXSnip $VERSION 승인 대기"
      echo
      echo "- 커밋: \`$SHA\`"
      echo "- sha256: \`$DIGEST\`"
      echo
      echo "\`\`\`"
      field .body
      echo "\`\`\`"
    } >> "$GITHUB_STEP_SUMMARY"
    ;;
  publish)
    [ "$SHA" = "$EXPECTED_SHA" ] && [ "$DIGEST" = "$EXPECTED_DIGEST" ] || fail "승인한 뒤 초안이 바뀌었습니다"
    # Fast-forward only: if main moved, this fails before anything is public.
    git push origin "$SHA:refs/heads/main"
    # Same number again: the old release goes first, or GitHub would demote it to
    # a draft when its tag moves. Every step can be re-run after a failure.
    old="$(gh api "$API/releases/tags/$TAG" --jq .id 2>/dev/null || true)"
    if [[ "$old" =~ ^[0-9]+$ ]] && [ "$old" != "$RELEASE_ID" ]; then
      gh api -X DELETE "$API/releases/$old"
    fi
    git tag -f -a "$TAG" -m "LaTeXSnip $VERSION" "$SHA"
    git push -f origin "refs/tags/$TAG"
    gh api -X PATCH "$API/releases/$RELEASE_ID" -F draft=false -f make_latest=true --jq .html_url
    git push origin ":refs/heads/release/$TAG" || true
    ;;
  *) fail "usage: publish-release.sh inspect|publish" ;;
esac
