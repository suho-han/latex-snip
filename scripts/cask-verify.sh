#!/bin/bash
# Verifies the generated cask by installing it through a throwaway local tap
# with a file:// URL (the shipped cask points at a GitHub release, which cannot
# be downloaded before it is published). Leaves the machine installed from
# dist/, exactly as install.sh would.
set -eo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CASK="$ROOT/dist/latexsnip.rb"
VERSION="$(/usr/bin/sed -n 's/^VERSION="\(.*\)"$/\1/p' "$ROOT/scripts/build-app.sh" | head -1)"
ZIP="$ROOT/dist/LaTeXSnip-$VERSION.zip"
TAP="local/latexsnip-test"
export HOMEBREW_NO_AUTO_UPDATE=1

[ -f "$CASK" ] || { echo "cask not built: run ./scripts/build-app.sh" >&2; exit 2; }
[ -f "$ZIP" ] || { echo "zip not built: run ./scripts/build-app.sh" >&2; exit 2; }

SHA="$(/usr/bin/shasum -a 256 "$ZIP" | /usr/bin/awk '{print $1}')"
brew tap-new "$TAP" >/dev/null 2>&1 || true
TAPDIR="$(brew --repository)/Library/Taps/local/homebrew-latexsnip-test"
mkdir -p "$TAPDIR/Casks"
/usr/bin/sed -e "s|https://github.com/suho-han/latex-snip/releases/download/v#{[a-z]*}/LaTeXSnip-#{[a-z]*}.zip|file://$ZIP|" \
             -e "s/__VERSION__/$VERSION/" "$CASK" > "$TAPDIR/Casks/latexsnip.rb"
/usr/bin/sed -i '' -e "s/sha256 \".*\"/sha256 \"$SHA\"/" "$TAPDIR/Casks/latexsnip.rb"

/usr/bin/xattr -cr /Applications/LaTeXSnip.app 2>/dev/null || true
brew uninstall --cask latexsnip >/dev/null 2>&1 || true
echo "==> brew install --cask $TAP/latexsnip"
brew install --cask --force "$TAP/latexsnip" 2>&1 | tail -3
echo "==> verifying the installed app"
/usr/bin/codesign --verify --strict /Applications/LaTeXSnip.app && echo "signature: ok"
/usr/bin/codesign -dvv /Applications/LaTeXSnip.app 2>&1 | /usr/bin/grep -E "Authority=Apple Development" | head -1
if /usr/bin/xattr -p com.apple.quarantine /Applications/LaTeXSnip.app >/dev/null 2>&1; then
  echo "quarantine: PRESENT (the postflight did not run)"; exit 1
fi
echo "quarantine: absent"
if /usr/bin/spctl -a -t exec /Applications/LaTeXSnip.app >/dev/null 2>&1; then
  echo "gatekeeper: accepted"
else
  echo "gatekeeper: rejected (not notarized; quarantine-free copy still launches)"
fi
/Applications/LaTeXSnip.app/Contents/MacOS/LaTeXSnip --selftest | tail -1
echo "==> brew uninstall (leaving the normal install.sh copy behind)"
brew uninstall --cask latexsnip >/dev/null 2>&1 || true
brew untap "$TAP" >/dev/null 2>&1 || true
