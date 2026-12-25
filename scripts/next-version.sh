#!/bin/bash
# Decides whether the commits in a range are worth shipping, and what the next
# version is. The version goes to stdout, the reasoning to stderr.
#
# 사용:
#   ./scripts/next-version.sh                          # 마지막 릴리스 태그 이후로 다음 버전 계산
#   ./scripts/next-version.sh --check origin/main..dev # 올릴 변경이 있는지만 확인 (dev → main 검사)
#
# 올릴 변경 = Conventional Commits 의 feat, fix, perf, 호환이 깨지는 변경(`!`, `BREAKING CHANGE:`).
# docs/chore/refactor/test 등만 있으면 1 로 끝난다 — dev 에 모아 둔다.
# 계산하는 것은 항상 세 번째 숫자다. 두 번째 숫자는 중요한 기능 변경일 때만
# 사람이 정해서 release.sh 에 직접 적는다(예: 0.2.0).
set -eo pipefail
cd "$(dirname "$0")/.."

CHECK_ONLY=0
if [ "${1:-}" = "--check" ]; then
  CHECK_ONLY=1
  RANGE="${2:?usage: scripts/next-version.sh [--check <range>]}"
else
  BASELINE="$(git tag --list 'v*' --sort=-version:refname | grep -E '^v[0-9]+\.[0-9]+\.[0-9]+$' | head -1 || true)"
  if [ -z "$BASELINE" ]; then
    echo "vX.Y.Z 태그가 없습니다 — 첫 버전은 직접 정하세요" >&2
    exit 2
  fi
  RANGE="$BASELINE..HEAD"
fi

# Patterns stay in variables: bash cannot parse the parentheses inline.
breaking_subject='^[a-zA-Z]+(\([^)]*\))?!: '
breaking_footer='(^|
)BREAKING[ -]CHANGE: '
ship_subject='^(feat|fix|perf)(\([^)]*\))?: '

ship=0; other=0
shas="$(git rev-list --no-merges "$RANGE")"
for sha in $shas; do
  subject="$(git show -s --format=%s "$sha")"
  body="$(git show -s --format=%b "$sha")"
  if [[ "$subject" =~ $ship_subject ]] || [[ "$subject" =~ $breaking_subject ]] || [[ "$body" =~ $breaking_footer ]]; then
    ship=$((ship + 1))
  else
    other=$((other + 1))
  fi
done

echo "$RANGE: feat/fix/perf/호환 깨짐=$ship 그 외=$other" >&2
if [ "$ship" -eq 0 ]; then
  echo "올릴 변경(feat, fix, perf, 호환이 깨지는 변경)이 없습니다 — dev 에 모아 두세요" >&2
  exit 1
fi
if [ "$CHECK_ONLY" = "1" ]; then exit 0; fi

IFS=. read -r major minor patch <<< "${BASELINE#v}"
echo "$major.$minor.$((patch + 1))"
