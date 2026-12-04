#!/bin/bash
# Regression gate: run the fixed corpus through the installed app.
set -eo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# PATH can be minimal (menu-bar apps and some automation get /usr/bin only,
# where python3 is 3.9), so look for a new enough interpreter explicitly.
PYTHON=""
for candidate in "${PYTHON_BIN:-}" "$(command -v python3 || true)" /opt/homebrew/bin/python3 /usr/local/bin/python3; do
  [ -n "$candidate" ] || continue
  [ -x "$candidate" ] || continue
  VERSION="$("$candidate" -c 'import sys; print(sys.version_info[0] * 100 + sys.version_info[1])' 2>/dev/null || echo 0)"
  if [ "$VERSION" -ge 310 ] 2>/dev/null; then PYTHON="$candidate"; break; fi
done
if [ -z "$PYTHON" ]; then
  echo "python 3.10 이상이 필요합니다 (brew install python3)" >&2
  exit 2
fi
echo "python: $PYTHON ($("$PYTHON" -V 2>&1))"
exec "$PYTHON" "$ROOT/scripts/regress.py" "$@"
