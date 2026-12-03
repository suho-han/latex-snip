#!/bin/bash
# Regression gate: run the fixed corpus through the installed app.
set -eo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PYTHON="$(command -v python3 || true)"
if [ -z "$PYTHON" ]; then
  echo "python3 가 필요합니다" >&2
  exit 2
fi
VERSION="$("$PYTHON" -c 'import sys; print(sys.version_info[0] * 100 + sys.version_info[1])')"
if [ "$VERSION" -lt 310 ]; then
  echo "python 3.10 이상이 필요합니다 ($("$PYTHON" -V 2>&1))" >&2
  exit 2
fi
exec "$PYTHON" "$ROOT/scripts/regress.py" "$@"
