# LaTeXSnip

<https://github.com/suho-han/latex-snip> · [한국어 README](README.md)

Turns a formula on screen into LaTeX on the clipboard with **one hotkey and two clicks**.
It installs and runs without a Developer ID signature, notarization or a DMG.

    ⌘⇧X  →  the screen freezes  →  first click (one corner) + second click (the other)  →  LaTeX is on the clipboard

## Screenshots

Every image below is a PNG saved by the app's own demo modes (`--snapshot` on `--demo-menu` · `--demo-settings` · `--demo-ui` · `--demo-first-run`). They need no screen-recording permission and show exactly what the app draws. The red `화면 기록 꺼짐` (screen recording off) pill in the settings footer is there because the snapshotting process has no permission; in an installed copy it turns green (`화면 기록 허용됨`) once you grant it.

<img src="docs/images/menu.png" width="240" alt="Menu bar panel">

**Menu bar panel** (`∫`) — capture · copy/preview the last result · recent conversions · check for updates · settings. This is not an `NSMenu`: the app draws the panel itself.

<img src="docs/images/action-bar.png" width="420" alt="Action bar after the selection">

**Action bar** — after the two clicks: `✅ Convert ⏎` · `🔄 Select again R` · `❌ Cancel Esc`.

<img src="docs/images/preview.png" width="360" alt="Preview after copying">

**Preview after copying** — the result rendered by the mini LaTeX renderer, with a badge that reports the real clipboard state (`Copy again` = ⌘C).

<img src="docs/images/settings.png" width="520" alt="Settings window">

**Settings** — three groups by default: recognition engine · shortcut · updates.

<img src="docs/images/settings-advanced.png" width="520" alt="Settings, advanced section with the behavior cards">

**Settings ▸ Advanced ▸ Recognition behaviors** — each behavior carries an example card: the input (a real paper crop) on the left, what the model actually returned on the right. The card alternates every 2.6 s between `지금` (read with the behavior) and `빼면` (read without it).

<img src="docs/images/first-run.png" width="420" alt="First-run guide">

**First-run guide** — shown once, as a non-modal window (shortcut · engine · permission state).

## How it works

1. **Hotkey**: Carbon `RegisterEventHotKey`. No Accessibility permission needed.
2. **Capture**: `SCScreenshotManager` from ScreenCaptureKit captures every display at native resolution. The capture finishes *before* the selection overlay appears on top of that screenshot, so a screen that changes mid-selection cannot skew the result.
3. **Selection**: one line at the top of the screen says what to do ("double-click the part that shows the formula · Esc to cancel"). The first click is one corner, the second click the opposite corner (drag selection works too). After the first click the line changes to "click once more to confirm". `Esc` cancels. `CropGeometry` maps click points to captured pixels and is pinned by unit tests.
4. **Recognition**: one line of LaTeX comes out of the cropped PNG. The default is the **Apple on-device model** (FoundationModels, runs on the machine) — nothing goes over the network. Only when you explicitly pick `codex`/`openai` does the image leave the machine.
5. **Confirm / retake**: when the selection ends, a bar appears under it with `✅ Convert ⏎` / `🔄 Select again R` / `❌ Cancel Esc` (Enter / R / Esc). The labels are drawn white on the dark HUD, so they stay readable on any wallpaper.
6. **Copy**: `LatexSanitizer` strips the wrapping (code fences, `$`, `\documentclass`) and writes to `NSPasteboard`.
7. **Verify**: right after copying, the app draws the resulting LaTeX with its mini LaTeX renderer. A badge reports the actual clipboard state (`✅ Copied to clipboard` / `⚠️ Could not copy`), and **Copy again** (or ⌘C) writes the same value once more. Hovering over the preview keeps it from closing on its own (10 s by default).

## Install

### A. Build from this repository (most reliable)

    ./scripts/build-app.sh          # dist/LaTeXSnip.app + dist/LaTeXSnip-0.1.0.zip + cask
    ./scripts/install.sh            # installs into /Applications, removes quarantine, launches

`build-app.sh` signs with the Apple Development certificate from the keychain and falls back to ad-hoc (`codesign -s -`) when there is none. It does not notarize.

### B. Download a public release

Grab `LaTeXSnip-<version>.zip` from https://github.com/suho-han/latex-snip/releases/latest and then:

    unzip LaTeXSnip-0.1.0.zip -d /Applications
    xattr -dr com.apple.quarantine /Applications/LaTeXSnip.app
    open /Applications/LaTeXSnip.app

An app installed from a release **follows new releases by itself** (see "Releases and auto-update" below). An app built from a checkout is not a release build, so instead of updating itself it is reinstalled with `./scripts/install.sh`.

### C. Homebrew cask (recommended for sharing with friends)

Put the `dist/latexsnip.rb` that `./scripts/build-app.sh` produces into the `Casks/` of a tap, upload the release zip, and then:

    brew install --cask suho-han/tap/latexsnip

Homebrew downloads with `curl`, so **the quarantine attribute is never attached**. Gatekeeper only inspects quarantined apps, which is why this path runs an unsigned app without complaint.

### D. Testing on another Mac (git clone)

The repository is public: <https://github.com/suho-han/latex-snip>. On another Mac, clone it and **build on that machine**.

    git clone https://github.com/suho-han/latex-snip.git ~/Projects/latex-snip
    cd ~/Projects/latex-snip
    ./scripts/build-app.sh
    ./scripts/install.sh

To work without the internet you can use a local bare repository as the remote.

    # on the Mac that has the original checkout
    git init --bare ~/git/latex-snip.git
    git remote add mirror ~/git/latex-snip.git
    git push -u mirror main

    # on the other Mac (tailscale status shows the address)
    git clone ssh://<user>@<this Mac's tailscale IP>/Users/<user>/git/latex-snip.git ~/Projects/latex-snip

What that machine needs: macOS 14+ and a Swift toolchain (`xcode-select --install` or Xcode), plus Apple Intelligence switched on if you want the default engine (the on-device model). Measured: a MacBook Air (macOS 27.2, Apple Development certificate) and a Mac mini M4 (macOS 27.2, CommandLineTools only) both build, install and run from the same clone (29 s build).

On a machine without a signing certificate the build falls back to ad-hoc, and then **the screen-recording permission has to be granted again after every rebuild** (see "Screen-recording permission" below). Installing the certificate on that machine removes the problem.

## Releases and auto-update

The app follows **releases only**. An app built from a development checkout never replaces itself — during development you reinstall with `./scripts/install.sh`.

    LaTeXSnip --update-check                 # check now (for humans)
    LaTeXSnip --update-check --json          # for machines: state/latestTag/asset/assetDigest/feedSource …
    LaTeXSnip --update-apply                 # download → verify signature, version, checksum → replace /Applications → relaunch
    LaTeXSnip --update-check --release-feed http://127.0.0.1:28471/latest.json   # try another feed (testing)
    LaTeXSnip --update-check --release-feed https://github.com/suho-han/latex-snip/releases.atom   # Atom path only

`--update-check` answers with exactly five states.

| state | meaning | installs itself |
|---|---|---|
| `up-to-date` | the installed copy is the newest release | – |
| `available` | a newer release exists and ships a zip asset | yes |
| `development` | built from a checkout without a release tag | no |
| `blocked` | newer release, but no zip asset | no |
| `failed` | the feed could not be read (private, missing, network) | no |

Rules of the road:

- **Checks are on by default every 6 hours** (first check 20 s after launch). It makes **one anonymous** request to `https://api.github.com/repos/suho-han/latex-snip/releases/latest` — the app stores no GitHub token. That is why the repository has to stay public; if it is private the check ends honestly as `failed` ("no release, or the repository is private").
- **If the API is blocked, it asks the Atom feed once more.** GitHub's anonymous API allows **60 requests/hour/IP**, so frequent checks or a shared address produce a `403`. The app then retries against `https://github.com/suho-han/latex-snip/releases.atom` (outside the API quota). Atom does not list assets, so the asset path is built from the release naming rule (`releases/download/<tag>/LaTeXSnip-<version>.zip`) and the **checksum is verified against the `…zip.sha256` asset** uploaded alongside it. `feedSource` in `--update-check --json` tells you whether `api` or `atom` answered.
- **Applying is on by default.** When a newer release exists, the zip is downloaded to a temporary folder and only after ① `CFBundleIdentifier` ② `CFBundleShortVersionString` ③ the `sha256` checksum the release declares ④ `codesign --verify --deep --strict` ⑤ the signing team (`XFC9GKL27H`) all check out is `/Applications/LaTeXSnip.app` replaced and relaunched. If anything disagrees, nothing changes and the reason goes to the log. You can turn it off in Settings, and a capture in progress postpones it.
- **A download that does not match the checksum is never installed.** When a release is re-uploaded under the same number, GitHub's CDN can keep serving the previous zip for a few minutes. The app then stops with "the downloaded file does not match the release checksum" and tries again on the next check (the old file is never installed).
- **Whether the swap really happened is checked on the next launch.** The digest of the downloaded asset is written to `updatePendingDigest`; if the build stamp changed on the next launch it is confirmed as `updateInstalledDigest`. If the stamp is unchanged the swap failed, so the record is dropped and the same release is offered again on the next check.
- **A check that got no answer is retried 10 minutes later** (20, 30 … minutes after consecutive failures, at most 1 hour). Transient trouble — a 404 during a release swap, a GitHub hiccup, the anonymous API limit — does not cost a 6-hour wait.
- **A new build under the same version number is noticed too.** If the digest of the installed asset is known it is compared directly; otherwise the installed build time (`CFBundleVersion`, `yyyyMMddHHmm`) is compared with the release publication time (90 s of slack). So a CDN that keeps serving the same zip does not cause reinstall loops.
- **A development build is never replaced.** `scripts/build-app.sh` fills `LaTeXSnipReleaseTag` in `Info.plist` only when HEAD sits exactly on a `v*` tag. Without a tag the app reports `development` and refuses both auto-install and `--update-apply`.
- An installed copy carries the commit it was built from (`LaTeXSnipSourceCommit`) and the release tag (`LaTeXSnipReleaseTag`); `--update-check` shows both.
- Log: one line `update: check state=… current=… latest=… canApply=…` plus the path of the swap script in `~/Library/Logs/LaTeXSnip.log`. Open it with Settings ▸ **Advanced** ▸ **Open log**.
- Menu bar: when a newer release exists, an item "Install update — version 0.2.0 is available" appears; otherwise "Check for updates" carries the last result.

### Making a release

    ./scripts/release.sh 0.2.0 --dry-run   # see what it would do
    ./scripts/release.sh 0.2.0             # version commit → build+sign → zip → tag → gh release create

A release exists only when three things agree: **① a commit with the bumped version ② a `v<version>` tag on that commit ③ a `LaTeXSnip-<version>.zip` asset**. The script creates all three at once (and refuses to start unless you are on main with no uncommitted changes). The Homebrew cask points at the same zip, so only `version`/`sha256` in `packaging/latexsnip.rb.template` need updating.

### Re-publishing under the same number (the current practice)

The app is still 0.1.0. Development ships by **re-uploading the same release number** instead of bumping versions.

    ./scripts/release.sh 0.1.0      # move the tag to HEAD and re-upload the release and assets

- If a `v0.1.0` release already exists the script **uploads again under the same number** — it deletes the existing release and tag, retags the current commit and rebuilds the assets (`REPLACE=1`).
- An installed copy treats the same version as "a new build" when the asset checksum (or the build time) differs, and updates itself.
- **Careful: commits after a release turn checkout builds into development builds.** If HEAD is not on the `v0.1.0` tag the app is not eligible for auto-update (development builds are never replaced). To put it back on the release, move the tag with `./scripts/release.sh 0.1.0`, or hand the tag to the build: `LATEXSNIP_RELEASE_TAG=v0.1.0 ./scripts/build-app.sh`.

## Why it runs without notarization (important)

| item | state |
| --- | --- |
| code signature | `build-app.sh` uses the keychain **Apple Development certificate automatically**, ad-hoc otherwise |
| notarization | none (`spctl` refuses — expected) |
| quarantine | never set on the bundle → not a Gatekeeper subject |
| install path | `/Applications/LaTeXSnip.app` |

### Screen-recording permission that "keeps asking even though it is on"

An ad-hoc signature pins the designated requirement to `cdhash H"<binary hash>"`. That means **every rebuild invalidates the permission**, and System Settings keeps the entry for the old binary switched on — the "it is on but it keeps asking" state.

So `build-app.sh` now prefers a certificate signature, which makes the designated requirement independent of the binary hash:

    designated => identifier "dev.suhohan.LaTeXSnip" and anchor apple generic and certificate leaf[subject.CN] = "Apple Development: ..."

Cleaning up (once):

1. Settings ▸ **Advanced** ▸ **Reset permissions** — removes the old cdhash entries and relaunches the app
2. System Settings > Privacy & Security > Screen Recording: switch LaTeXSnip ON
3. Menu ▸ **Restart** — the permission does not reach a running process immediately (this item only appears while the permission is off)

- To use another certificate: `LATEXSNIP_SIGN_IDENTITY="..." ./scripts/build-app.sh`
- Inspect signature/permission from the app's own identity: `open -na /Applications/LaTeXSnip.app --args --permission`
- Log: the launch line in `~/Library/Logs/LaTeXSnip.log` carries `cdhash`, `requirement` and `adhoc-pinned`

## Using it

Clicking the `∫` icon in the menu bar opens a **panel the app draws itself** (not an `NSMenu` — a navy glass panel with mint highlights, supporting hover, ↑↓, Enter and Esc):

- **Capture formula** — the same action as the hotkey
- **Copy last result / Preview (⌘P)** — write the last result again, or render it
- **Recent conversions** — copy an earlier result again
- **Check for updates** — becomes **Install update** in the same place when a new build exists
- **Settings (⌘,)**, **Quit (⌘Q)** — "Turn on screen recording / Restart" appear alongside only while the permission is off

The menu only holds what a user actually uses. Developer items (prompt, codex path/model/Base URL, update repository/remote, auto-apply, log and permission reset) unfold only when you press **Advanced** at the bottom of the settings window.

The default settings screen is three groups: **engine** (engine choice, plus an API key only for OpenAI) · **shortcut** · **updates** (periodic check, interval, check now). The **recognition behaviors** (cross-check, 2× upscale, subscript re-read, nested fraction reassembly, bold recovery, accent check, warmup) have **no on/off switches and are always on**; the screen only explains what they do, so they are folded into **Advanced** to keep the default screen short. Open **Advanced** and the first group is "Recognition behaviors", with "Developer settings" under it.

**Every recognition behavior comes with one measured example card** (Settings ▸ **Advanced**). All seven run by default, so there is no switch; the card only shows what the behavior changes. The card is **split in half**: the input (a real paper crop, or a render of the input formula when none exists) on the left, **what the model actually returned** on the right, drawn with the same renderer as the app preview. `입력` (input) and `출력` (output) are written into the corners of the picture, and a chip above the card tells you which reading you are looking at — **`지금` = read with the behavior (green ✓), `빼면` = read without it (red ✕)**. The two alternate every 2.6 s, and clicking the card replays them immediately. When the state changes the whole formula does not slide; **identical parts stay put and only the characters that differ change in place** — the missing `\forall` appears in the subscript slot, an `x` that should be bold becomes bold right there, and the characters that follow shift to the new width (32 ms × 11 steps, every 2.6 s, and on click). The example values are the measurements in the sections below, and the number of runs is printed on the card. A behavior that changes speed rather than the formula (warmup) shows a single line instead of an animation: `first capture 2.4 s → 1.3 s`.

| behavior | without it | now |
|---|---|---|
| 2× upscale before reading | `\sum_{\mathbf{j}, \mathbf{j}}` (loses the small ∀j) | `\sum_{\forall j}` |
| bold recovery | `Ax = λx` | `\mathbf{A}\mathbf{x} = \lambda\mathbf{x}` |
| remove accents that are not in the picture | `\hat{\mathbf{\dot{y}}}` | `\hat{\mathbf{y}}` |
| warm the model up at launch | first capture 2.4 s | first capture 1.3 s |

All examples come from the measurements in this document (run counts included).

Leaving the recognition prompt at its default is recommended. Changing the prompt did not change the on-device model's output statistically (4 variants × 4 formulas, repeated), and most "failures" turned out to be unsupported commands in the preview renderer, not the model's output.

After the first click a yellow crosshair appears; once a region is captured a size badge is shown.

- **Convert** (Enter): recognise → copy to clipboard → render preview
- **Select again** (R): drop the selection, capture the screen again
- **Cancel** (Esc): do nothing and quit
- Preview ▸ **Copy again** (⌘C): write the same value to the clipboard again
- Menu ▸ **Preview last result** (⌘P): render the last result again
- Errors go to the HUD at the bottom of the screen and to `~/Library/Logs/LaTeXSnip.log`. The log keeps only the **first 60 characters** of a result (never the whole formula) and rolls over to `.1.log` past 1 MB.

**style bold corpus, 5 repetitions, including attached bold characters**: 47/50 before → **50/50 after** (all 10 cases always correct).
The scorer normalises two things as well — script order (`x^{t}_{i}` = `x_{i}^{t}`) and overlapping boldness (`\mathbf{\boldsymbol{\beta}}` = `\boldsymbol{\beta}`). Both used to count a correct reading as wrong, so it was not the verdict that wavered.

## Upright detection — `\mathrm` on the differential `d` (on by default)

`\frac{dy}{dx}` and `\frac{\mathrm{d}y}{\mathrm{d}x}` are different formulas: the differential `d` is upright, the variable that follows is italic.
The model always gets the italic side right and loses the upright `d` about half the time (measured: `\frac{\mathrm{d} y}{\mathrm{d} x} = f(x)` came back wrong in 2 of 5 runs).

The picture holds the answer. Math italics lean right (centre-line slope **0.15–0.28**) and upright glyphs stand up (**0.01–0.09**).
`BoldInk` measures how far each glyph's centre line moves per row and judges only the **first glyph of the numerator and of the denominator** (where a differential sits).

Conditions for a change (any failure leaves the reading alone):

1. the first `\frac{…}{…}` of the reading **starts with the same single lowercase letter** in numerator and denominator, and that letter carries no style yet
2. in the picture the first glyphs of both regions around that fraction's bar have **slope ≤ 0.12**
3. **one of the other glyphs in those regions has slope ≥ 0.20** — evidence that this is a formula with italics (as opposed to upright running text)

Measured (same conditions, 5 runs each · failures pass through unchanged):

| case | before | after |
|---|---|---|
| `\frac{\mathrm{d}y}{\mathrm{d}x}` (genuinely upright) | 4/5 | **5/5** |
| `\frac{\mathrm{d} y}{\mathrm{d} x} = f(x)` | 3/5 | **5/5** |
| `\frac{\mathrm{d}p}{\mathrm{d}t}` | 5/5 | 5/5 (the model already got it) |
| `\frac{d y}{d x}` (the author wrote it italic) | 5/5 | **5/5 — untouched** |

`--no-upright-fix` turns it off for one run, and `--upright-stats <png>` prints the slopes of the numerator/denominator glyphs.

## Automatic square-root scope repair

The on-device model systematically gets the scope of a radical wrong (`\sqrt{1-\beta_t}\,x_{t-1}` → `\sqrt{1-\beta_t x_{t-1}}`). Prompting, resolution and multi-sampling do not fix it, so the app **finds the radical bar in the image** and repairs the reading.

1. `RadicalDetector` picks thin, long horizontal rules in the crop whose ① top is empty ② no parallel rule sits directly below ③ the radical's diagonal attaches under the left end ④ content lies beneath — those are radical bars (fraction bars, equals signs and the top of ∑ are excluded).
2. It cuts only the part directly under that bar (2 px of slack each side) and **re-reads just that piece** — with no neighbouring terms the radical scope is no longer ambiguous.
3. `RadicalFixer` compares the two readings **by boundary** and pulls only the tail outside the root. It does not compare them character by character — the second reading comes from a narrow crop, so accents can come back as `\ddot`, the body can be wrapped in parentheses, or neighbouring punctuation can come along. So it ① ignores accent commands (`\bar \overline \hat \tilde \ddot …`), braces and spaces ② strips one layer of parentheses the crop added ③ takes **the point where the atoms match as a prefix** as the boundary, and ④ keeps the first reading's notation. When it cannot be sure (several radicals, prefix mismatch, a tail longer than the body, a cut in the middle of a group) it changes nothing and only shows a "check the square-root scope" warning in the preview.

Measured (`scripts/sqrt-benchmark.py`, 20 formulas rendered by real TeX, scored on radical scope at atom level):

| | radical scope correct |
|---|---|
| without the repair | 16/20 |
| with the repair | **20/20** |
| broken by the repair | 0 |
| repaired | `\sqrt{a+b}c`, `\sqrt{1-\beta_t}x_{t-1}`, `\sqrt{1-\bar{\alpha}_t}x_t`, a long multi-term radical + `w` |

Identical over 3 repetitions. On the 10 real-world examples only `diffusion-step` changed; the other nine were unchanged and warning-free (the eight without radicals are never detected, and the already-correct posterior is judged to have the same radical). The cost is one extra recognition only when a radical is detected (about 0.4 s, 0.9 → 1.3 s overall).

## Examples and measurements

`Examples/equations/` holds **10 formulas cropped from real papers (a Zotero library)** together with the on-device model's readings and a check against the ground truth (`Examples/equations/README.md`). Summary: 9/10 exactly right, one missing token (`\mathcal{C}`). Radical-scope errors are handled by the repair described above.

- Formula-crop extractor: `xcrun swift scripts/extract-equations.swift <out-dir> <pdf>...`
  (200 DPI raster → Vision OCR fragment detection → vertical merging → display-formula decision from indentation. Not part of the app runtime; a development script used only when rebuilding the example set)
- The preview **distinguishes upright from italic**: math variables are italic (STIX Two Text Italic, the same family as the math font), `\mathrm`/`\operatorname`/`\text` upright, `\mathit` italic, `\boldsymbol` bold italic, `\mathbf` bold upright. Everything used to be upright, so `dy` and `\mathrm{d}y` were the same picture and a reading that lost the upright mark could not be caught by eye.
- The preview renderer draws all 10 without an `unknown` warning (`\left...\right` scales with the content height). It also supports symbols that papers use often — `\mathbb` (ℝ·ℕ·ℤ·ℂ), `\ell`, `\prime`, `\varphi`, `\top`, `\circ` — so a reading is drawn without red error marks.

## Recognition engines

| backend | requirements | measured latency | network | measured accuracy (3 formulas) |
| --- | --- | --- | --- | --- |
| `applemodel` (**default**) | Apple Intelligence on (macOS 27) | 1.3–3.0 s | none | **3/3** |
| `openai` | API key | 2–4 s | yes | not measured (no key) |
| `codex` | `codex` CLI login | 6–8 s | yes | **3/3** |

The default is `applemodel` (the Apple Intelligence model that runs on the machine). `openai`/`codex` are external AIs that are called **only when you pick them in Settings**.

The `codex` backend calls `codex exec --skip-git-repo-check --ephemeral -C <tmp> -s read-only -i <png> -o <out> -` (image → text only, no agent tool use).

## CLI

The executable inside the app bundle is also a CLI (for tests and automation):

    LaTeXSnip --recognize formula.png --copy        # file → LaTeX → clipboard
    LaTeXSnip --simulate-snip screen.png --rect 300,190,900,280 --scale 2 --copy
    LaTeXSnip --compose-screen formula.png out.png --canvas 2880x1800 --place 640,420
    LaTeXSnip --capture screen.png [--display <id>]
    LaTeXSnip --demo-overlay formula.png --timeout 3
    LaTeXSnip --render out.png --latex "\frac{1}{2}"   # PNG from the preview renderer
    LaTeXSnip --demo-ui                              # action bar / preview panel smoke test
    LaTeXSnip --demo-menu --snapshot menu.png        # render the menu panel to a PNG
    LaTeXSnip --demo-settings --snapshot s.png       # render the settings window to a PNG
    LaTeXSnip --demo-settings --scroll-bottom --snapshot s2.png   # down to the updates group
    LaTeXSnip --demo-settings --scroll-bottom
    LaTeXSnip --permission | --selftest | --version | --help
    LaTeXSnip --backend applemodel|openai|codex --prompt "..."
    LaTeXSnip --recognize f.png --no-fix             # no radical repair, raw reading
    LaTeXSnip --recognize f.png --no-verify          # no second read (cross-check)
    LaTeXSnip --recognize f.png --scale 1            # change the upscale factor (default 2)
    LaTeXSnip --recognize f.png --tail-fix --nest-fix # tail/superscript re-read (on by default)
    LaTeXSnip --recognize f.png --frac-fix            # nested fraction reassembly (on by default)
    LaTeXSnip --warmup --deadline 15                 # cold/warm measurement, model deadline
    LaTeXSnip --no-warmup                            # skip the warmup for this run
    LaTeXSnip --show-alt                             # print the second reading even when it agrees
    LaTeXSnip --ink-stats f.png                      # per-glyph stroke thickness diagnostics
    LaTeXSnip --bold-stats f.png [--latex "..."]    # per-band bold metrics (bold verdict)
    LaTeXSnip --accent-stats f.png [--latex "..."]  # ink components and accent candidates
    LaTeXSnip --upright-stats f.png                  # numerator/denominator glyph slopes (\mathrm verdict)
    LaTeXSnip --radical-stats f.png                  # radical-bar candidates and lengths
    LaTeXSnip --style-stats f.png [--latex "..."]   # glyph style verdict (\mathcal/\mathbb)
    LaTeXSnip --bold-debug f.png                     # print the bold-recovery decision path
    LaTeXSnip --sanitize "\\frac{1}{2}"              # run only the output cleaner
    LaTeXSnip --no-bold-fix --recognize f.png        # bold recovery off
    LaTeXSnip --no-upright-fix --recognize f.png     # \mathrm recovery off
    LaTeXSnip --no-accent-fix --recognize f.png      # accent check/restore off
    LaTeXSnip --no-delim-fix --recognize f.png       # no removal of bars that are not in the picture
    LaTeXSnip --no-style-fix --recognize f.png       # no \mathcal/\mathbb style recovery
    LaTeXSnip --upscale f.png --scale 2 --out up.png # save only the upscaled image sent to the model
    LaTeXSnip --backends                            # engines this build provides
    LaTeXSnip --permission                          # signature / screen-recording diagnostics
    LaTeXSnip --selftest                            # built-in self test
    LaTeXSnip --version | --help
    LaTeXSnip --update-check [--json]               # is there a newer public release
    LaTeXSnip --update-apply                        # verify the release zip, install, relaunch
    LaTeXSnip --release-feed <url>                  # use another feed for this run (a file path works)
    LaTeXSnip --install-dir <dir>                   # install location for --update-apply (default /Applications)
    LaTeXSnip --relaunch                            # relaunch after install (off by default with --install-dir)
    LaTeXSnip --demo-settings --advanced --focus bold --snapshot s.png  # a specific card in the advanced section
    LaTeXSnip --demo-first-run --snapshot guide.png      # first-run guide snapshot (--trusted: permission granted)
    LaTeXSnip --demo-permission-help --snapshot help.png # permission helper window snapshot
    LaTeXSnip --demo-menu --submenu --snapshot sub.png   # render only the recent-conversions subpanel

`--recognize` reports `verify=same|diff|off`, `tail=flipped<n>|none`, `note=`, `raw=` and `prose=` on stderr.

`--simulate-snip` runs the **same** `SnipPipeline` as the app (crop → recognise → clean up), so the whole pipeline can be verified without screen-recording permission. With `--copy` it fills the clipboard using the app's own rule (always write, then read back to confirm) and reports `copy=true|false prose=…` on stderr.

## Layout

    Sources/LaTeXSnip/        49 files
      main.swift              CLI entry point + app bootstrap + --help
      AppBootstrap.swift      menu bar icon, menu state model, permission guidance
      Brand.swift             design tokens (colour, type, panel, icons) + cards/dividers
      BrandControls.swift     custom controls (switch, segmented, field, popup, button, key cap)
      StatusMenu.swift        the dropdown panel (rows, hover, keyboard, subpanels)
      SelectionOverlay.swift  one overlay window per display + two-click rubber band
      SelectionActionBar.swift ✅ Convert / 🔄 Select again / ❌ Cancel bar
      PreviewPanel.swift      the rendered preview shown after copying
      SnipController.swift    orchestration of one snip (hotkey→capture→select→recognise→copy→preview) + HUD
      SnipPipeline.swift      shared crop→recognise path (the app and --simulate-snip run the same code)
      Geometry.swift          points↔pixels (pure functions, unit-tested)
      Capture.swift           ScreenCaptureKit capture, PNG encoding/cropping
      Clipboard.swift         the single place that writes the general pasteboard (and reads back)
      HotKey.swift            Carbon global hotkey
      HUD.swift               status bubble
      Recognizer.swift        applemodel / openai / codex backends
      AppleModelStatus.swift  Apple Intelligence availability + wording
      AsyncDeadline.swift     model-call deadline (a stalled call must not hold the HUD)
      Warmup.swift            warm the model up at launch
      LatexSanitizer.swift    output cleanup + unicode fallback (pure functions)
      Settings.swift          UserDefaults settings + CLI overrides
      SettingsWindow.swift    settings window (own chrome, card layout) + shortcut recorder
      RecognitionDemos.swift  the measured values behind the behavior cards
      MorphFormulaView.swift  the in-place morph between two readings
      FirstRunGuideWindow.swift the first-run guide (a non-modal window)
      PermissionDragPanel.swift helper window beside System Settings when granting screen recording
      Diagnostics.swift       cdhash / designated-requirement diagnostics
      Log.swift               file logger for ~/Library/Logs/LaTeXSnip.log
      SelfTest.swift          --selftest
      ImageInk.swift          ink ratio and binarisation polarity (blank-crop gate)
      BoldInk.swift           per-glyph stroke-thickness measurement
      BoldWrap.swift          puts \mathbf back from stroke widths + lower/upper case decisions
      UprightInk.swift        puts \mathrm back on a differential from glyph slope
      AccentInk.swift         checks claimed accents against the picture
      AccentAdd.swift         restores accents that only the picture has
      DelimiterInk.swift      removes vertical bars (\left|…\right|) the picture does not have
      RadicalDetector.swift   radical-bar detection
      RadicalFixer.swift      boundary-based repair of the radical scope
      FractionRemedy.swift    nested-fraction reassembly
      ScriptTail.swift        subscript re-reads (nested superscripts, tail direction)
      ReadAgreement.swift     comparison against the inverted second read
      StyleRepair.swift       restores \mathcal · \mathbb style lost while reading
      GlyphStyle.swift        glyph ink grid + 260 style prototypes (26 KB)
      MiniLatex.swift         mini LaTeX parser (frac/sqrt/script/matrix/symbols)
      MiniLatexRenderer.swift mini LaTeX → CGImage layout and drawing
      Updater.swift           release-feed checks and the five-state decision (Updater, UpdateMath)
      ReleaseFeed.swift       release version parsing + API/Atom feeds
      ReleaseInstaller.swift  zip download → signature/version/checksum verification → bundle swap
      UpdateScheduler.swift   periodic check timer + auto-update policy
    Tests/LaTeXSnipTests/     25 files · 223 tests (2 of them only run when the local corpus PNGs exist)
    scripts/                  build-app.sh, install.sh, release.sh, regress.sh + regress.py + regress-baseline.json (regression gate),
                              cask-verify.sh, make-icon.sh, make-icon.swift, make-demo-gif.swift,
                              extract-equations.swift (example-crop extraction),
                              formula-benchmark.py, frac-benchmark.py, script-benchmark.py,
                              style-benchmark.py, sqrt-benchmark.py, glyph-style-train.py
    packaging/                cask template
    docs/images/              README screenshots (rendered by the app's demo modes)

## Development

    /usr/bin/xcrun swift build -c release
    /usr/bin/xcrun swift test
    ./scripts/build-app.sh
    ./scripts/install.sh            # during development, reinstall by hand (auto-update follows releases only)
    ./scripts/release.sh 0.2.0      # publish a release (tag + zip + gh release)
    LaTeXSnip --update-check        # compare the installed copy with the newest release

`swift test` never touches the app's real log (`~/Library/Logs/LaTeXSnip.log`) or its real settings (`LaTeXSnip.settings`) — tests use a separate defaults suite (`LaTeXSnip.settings.tests`) and `Log.shared` is quiet under XCTest (set `LATEXSNIP_LOG=1` when debugging). A `Log(directory:)` pointed at another directory is a test fixture and is used as given.

## Blank regions are never sent to the model

The on-device model **invents formulas for a blank white crop**. Measured:

| input | model answer |
|---|---|
| pure white 700×150 | `\int_{0}^{\infty} e^{-x^{2}} \, dx` (2 of 3 runs) |
| pure black 700×150 | `\int_{0}^{\infty} \frac{e^{-x}}{1+x^{2}} \, dx = \frac{\pi}{2}` |
| white with one dot | `\cdot` |

So `ImageInk` counts pixels before recognition and, below 0.1 % ink, ends with "the selected area is empty" without calling the model. Measured: blank crops 0.000–0.05 %, real formula crops 2.8–11.7 % — more than a 40× margin, so there is no false-positive risk.

## Output cleanup (whitespace)

The model puts spaces between every token, e.g. `\mathbf{P} _ { i } ^ { \{ p o s \} }`. In math mode those spaces do not affect typesetting, so `LatexSanitizer.compactMathSpacing` closes them up.

```
before: \mathbf{P} _ { i } ^ { \{ p o s \} } , \mathbf{B} _ { i } ^ { \{ p o s \} } = \mathcal{A} _ { i } ( \hat { \mathbf{P} } _ { i } , G ) ,
after:  \mathbf{P}_{i}^{\{p o s\}}, \mathbf{B}_{i}^{\{p o s\}} = \mathcal{A}_{i}(\hat{\mathbf{P}}_{i}, G),
```

Rules: spaces around `_` `^` `{` `}` `(` `)` `[` `]` `,` `;` `.` and inside opening brackets are removed, except ① inside `\text{...}` / `\mbox{...}` ② spaces between operators (`a + b`) ③ spaces between letters such as `\{ p o s \}` (in a formula `pos` and `p o s` mean different things, so they are never merged).

## When you select prose

Select a paragraph and the model returns **the sentence it read** instead of inventing a formula (`\text{We propose a new architecture ...}`, or plain prose without backslashes). `LatexSanitizer.looksLikeProse` recognises such a result and shows "this looks like prose — copied as is; select again if you only need the formula".

**Prose is still copied.** It used to be skipped, which left whatever was on the clipboard before, so a single misjudgement made the user feel that "the app copies the wrong thing". Now the result is always written, the write is read back to confirm, and the preview badge reports success or failure. On failure the **Copy again** button (or ⌘C) fixes it immediately.

Measured (25 prose crops vs 70 formula crops): **24/25 detected, 0/70 formula false positives** — a two-letter label such as `\mathrm{MS}` is not counted as a word, and any math structure (`\begin{array}`, `\frac`, `\sum`) rules out prose (a real run once judged a matrix formula as prose and skipped the copy).

## Multiple square roots

With 2–4 radicals the bars are paired with the `\sqrt`s **from left to right** and repaired separately (so fixing from the right cannot shift indices). When the number of bars and `\sqrt`s disagree the pairing is unknown, so nothing is changed and only a warning is logged.

Short radicals are caught now too. At 200 dpi the bar of `\sqrt{a}` is 10–16 px, and the old detection floor of 18 px meant single-letter radicals were **never detected** (`\sqrt{a}+\sqrt{b}` measured: 0 bars). The floor went down to 9 px, with tighter evidence: a diagonal must attach **within 3 px directly under the bar's left end** (a radical's tail touches the bar; a `\vec` arrow's head sits inside the bar and does not). For the same reason the parallel-line test now asks whether it starts at the same x, so a **fraction bar inside a radical** is not mistaken for an equals sign. Nested radicals (`\sqrt{1+\sqrt{x}}`) filter the inner bar and pair 1:1 with the outer root, so "several radicals" warnings no longer appear.

| detection measured (real TeX renders) | result |
|---|---|
| `\sqrt{a}` `\sqrt{a}+\sqrt{b}` `\sqrt{x}`+`\sqrt{y}` `\sqrt{1+\sqrt{x}}` | every bar found → repair runs, 5/5 correct |
| `\bar{x}` `\overline{ab}` `a-b` `a=b` `\frac{a}{b}` `\vec{v}` `x\to y` `\hat{y}` `\tilde{a}` `\ddot{x}` `\sum` | 0 bars (no false positives) |

A **fraction inside a radical** is detected now as well. Its numerator touches the bar, which trips the "operator with a bar above it" test; when a horizontal rule sits 6 px below, narrower than the bar and tucked inside it (a fraction bar), the radical is accepted — an operator (∑) has no such inner rule, so `\overline{\sum}` is still rejected (`\sqrt{\frac{a}{b}}`, `\sqrt{\frac{a}{b}}+\sqrt{\frac{c}{d}}` and `\sqrt{\frac{a+b}{c}}` all detect, `\overline{\sum}`, `\overline{ab}` and `\sqrt{\sum_i x_i}` detect 0).

An `\overline` inside a radical is removed — the radical already draws that bar (`\frac{\sqrt{a}}{b}` was read as `\sqrt{\overline{a}}` in 5 of 5 runs; removing it made 5/5 correct).

## Measured failure modes (`scripts/formula-benchmark.py`)

40 TeX-rendered formulas (radicals, fractions, operators, accents, scripts, matrices, styles, relations, structures, Greek) recognised under four conditions and scored at atom level.

| condition | structurally identical |
|---|---|
| paper crop (10 pt, 200 DPI) | **40/40** |
| small (8 pt) | **40/40** |
| large (18 pt) | **35/40** |
| **dark mode (black background, white glyphs)** | **38/40** |

The measurement ran 40 cases × 4 conditions in one go on the 2026-12-12 installed build (`0.1.0`), **153/160** in total (repeated the same day to check the wobble: `frac-nested` paper 10/10, small 4/5, dark 5/5; dark `accent-tilde` 5/5, `accent-hat` 5/5, `script-nested` 4/5).

**Dark screens really were a problem.** This table once said "dark is fine", but those numbers were taken while the picture corrections (accent, bold, style verdicts) were **switched off entirely** on dark screens: the ink test assumed `pixels < 128` (a bright background), so white glyphs were read as background, the picture looked like a single glyph, and every correction gave up on its own. Now all verdicts share one binarisation that decides the polarity first (see the "Ink polarity" section).

The remaining failures are these five.

| failure | example | state |
|---|---|---|
| **inventing content** in a nested fraction | `\frac{a}{\frac{b}{c}}` → `\frac{a}{\frac{b}{c}} = \frac{c}{d}` | **fixed** (three bars reassembled, see below) |
| collapsed nested superscripts | `d^{e^{f}}` → `d^{ef}` | partly fixed (5/5 at 8 pt and dark, 2/5 at 18 pt) |
| lost weight/style | `\mathbf{W}\mathbf{x}+\mathbf{b}` → `W x + b`, `\mathcal{L}` → `L`, `\ell` → `l` | weight and `\mathcal` **fixed**, `\ell` unsolved |
| duplicated or dropped accents | `\hat{y}` → `\hat{\hat{y}}`, dark `\tilde{x}` → `x` | **fixed** (dedupe + restore what the picture shows) |
| case and symbol confusion | `c^2` → `C^2`, `\leq` → `\preceq`, a missing `\epsilon` | unsolved (probabilistic) |
| vertical bars that are not in the picture | `\mathbf{W}\mathbf{x}+\mathbf{b}` → `\left\vert \mathbf{W}\mathbf{x}+\mathbf{b} \right\vert` | **fixed** (`DelimiterInk`: no rule in the picture, so the bars go) |

And the one that hurt most:

| failure | example | state |
|---|---|---|
| **safety filter refusal → empty result** | `\vec{v}\cdot\vec{w}` failed in 4/4 conditions with `Detected content likely to be unsafe` | **fixed** (`Guardrails.permissiveContentTransformations` + a hint) |

## Ink polarity — the same picture decides on a dark screen

Every picture correction (accent, bold, style, radical, fraction) reads **where the ink is and how thick it is**. That test assumed `pixels < 128`, a bright background, so a dark-mode crop (black ground, white glyphs) read the background as glyphs and saw **a single glyph**. Every accent/bold/style verdict then gave up with "does not match the picture", and all four dark accent cases sat at 0/5.

Now one shared binarisation (`ImageInk.inkOnLight`) decides the polarity.

1. It draws a grey buffer into a CGContext and takes the histogram's **mode as the background** (by area the background is always the mode)
2. A **one-pixel border of the opposite tone** at the edge is erased — cropping a dark page can leave the last row/column white, which puts ink in every column and destroys column separation (test row 55 was all 255)
3. If the background is darker than 128 the image is **inverted** into "black ink on bright paper"

`BoldInk`, `RadicalDetector`, `Capture` (column separation, tail measurement), `FractionRemedy`, `AccentAdd` and `DelimiterInk` all go through this function. Only the second (decorrelated) read is exempt — it has to invert the picture as it is and therefore keeps the original buffer.

Measured: dark variants 33/40 → **38/40**. What was 0/5 in dark is now `accent-tilde` 5/5, `frac-nested` 5/5, `script-nested` 4/5.

## Restoring accents the picture has (accentFix)

Accent **removal** strips marks the picture does not show. The other direction is needed too: on dark and small renders the reading sometimes returns `x` instead of `\tilde{x}`.

`AccentAdd` treats small blobs in the picture as mark candidates and wraps only when **all** of this holds.

1. the reading claims **no accent at all** (a case the removal step already handled is left alone)
2. the number of symbols in the reading equals the number of column blobs in the picture (the mark's own column is not counted — on an italic `x` the tilde may sit to the left)
3. every mark shape is recognised: a one-row bar = `\bar`, a wave with unequal heights = `\tilde`, a peak in the middle = `\hat`, an arrow with a filled row = `\vec`. Dots (`\dot`) are excluded because they cannot be told apart from a prime
4. the target symbol is a single ASCII letter with no subscript after it

Measured: `accent-tilde` dark 0/5 → **5/5**, small 0/5 → **5/5** (paper already passed).

## Removing vertical bars the picture does not have (delimFix)

On a dark 18 pt render `\mathbf{W}\mathbf{x}+\mathbf{b}` came back as `\left\vert \mathbf{W}\mathbf{x}+\mathbf{b} \right\vert` — absolute-value bars that are not in the picture. A bar is the easiest shape to see, so the reading adds one by itself.

`DelimiterInk` looks for a **vertical rule** in the picture (width ≤ 3 px and at least 1.2× the glyph height). The reference height uses **only components wider than 4 px** — if the bar itself (height 27 at 10 pt) enters the average the bar can no longer be found (`\|\mathbf{x}\|_2` vanished exactly that way). If no rule exists, `\left| … \right|` pairs are removed and only the inside is kept.

Measured: dark `style-mathbf` 0/5 → **5/5**, paper `delim-norm` (`\|\mathbf{x}\|_2`) still passes.

## Nested fractions are reassembled from the picture (on by default)

Of the remaining failures, the nested fraction was the only one that **quietly copied a wrong value**.

```
picture: \frac{\frac{a}{b}}{\frac{c}{d}}
reading: \frac{a}{\frac{b}{c}} = \frac{d}{c}     ← invents an equation that is not there
```

The bar positions are unambiguous, so the app finds a **horizontal rule that contains another bar**, reads above and below it at 3×, 4× and 5×, and reassembles `\frac{numerator}{denominator}` (`FractionRemedy`). A three-level nest has **three** bars whose widths overlap, so "the longest rule that contains a bar" sometimes picks an inner bar instead of the outer one (wrongly cutting half of it and failing 2 of 5 runs on small renders). Now **the bar closest to the vertical centre of the ink** is taken as the outer bar — a fraction's main bar always sits in the vertical middle.

Safeguards (all fixed by measurement):
- every content token of the reassembly must **exist in the original result** — structural commands such as `\frac`/`\sqrt` are excluded from the comparison because their counts can grow, and only letters, digits and Greek names are counted (without that, a correct reassembly was dropped for having three `\frac` against two)
- the reassembly must **lose no distinct character** of the original — this filters half-reads that drop a letter (`\frac{a}{\overline{d}}`, losing `c`)
- a reassembly that leaves an **empty slot** (`{}`) is dropped — a half-read once returned an empty numerator on a large render
- the reassembly must explain **at least 70 % of the original** — this prevents accidents where the bar is only part of an expression (`\frac{1}{\sqrt{2\pi}}e^{-…}`) and the rest is thrown away (dropped with 12 of 40 tokens left)
- among survivors the candidate that **covers more** wins — at 3× the numerator is sometimes read shallowly as `a`

Measured: `frac-nested` paper 10/10, dark 5/5, small 4/5, 18 pt 2/5. The gate (paper) still 40/40.

## Bold recovery — decided by stroke thickness (on by default)

The model **silently drops `\mathbf`**. Over 10 bold cases × 10 runs the correct answer appeared 64/100 times, and
`\mathbf{A}\mathbf{x} = \lambda\mathbf{x}` scored **0/10** — obviously bold to the eye, with no boldness at all in the result.
Asking the prompt for boldness also bolds ordinary glyphs (measured: script 6/8 → 2/8), so the decision comes from
**the stroke thickness in the picture**.

1. Glyphs are found as 8-connected components (a letter with a hole is still one)
2. Inside each glyph the distance to the background (chamfer) gives **stroke thickness = 2 × the maximum distance** — a 2 px stroke and a 4 px stroke differ by 2×
3. Whether a line is bold is decided **relative to the glyph height, not in absolute pixels**. In an ordinary 18 pt formula strokes are 3–5 px, so "thicker than 3 px" becomes true (measured: an ordinary 18 pt line came out bold), while bold 10 pt text is 4 px and would fail. Both conditions must hold for a line to become the anchor: a thick-core ratio `thickFraction` ≥ 0.10 **and** the thickest stroke at least **20 % of the glyph height**. Measured — 18 pt ordinary 0.22 / 0.15 (height ratio), 18 pt bold 0.42 / 0.23, 10 pt bold 0.26 / 0.25, 10 pt / 8 pt / 12 pt ordinary 0.00 / — → an ordinary formula has no anchor
4. Glyphs whose stroke thickness is within 80 % of the anchor are treated as bold too (boldness arrives in clumps, not one letter at a time)
5. A symbol is wrapped in `\mathbf{...}` **only when LaTeX symbols and picture glyphs match 1:1** (a count mismatch changes nothing). Symbols that already carry a style (`\mathbb`, `\mathrm` …) and Greek letters are left alone
6. **Bold glyphs that touch** merge into one ink component. When a 1:1 match is impossible and **one clump (gaps ≤ 3 px) in the picture has more components than the reading has bold symbols**, the difference is wrapped onto the ordinary letters that follow — `\operatorname{softmax}(\mathbf{W} h)` → `(\mathbf{W}\mathbf{h})`. With several clumps, or a following symbol or Greek letter, nothing is done

Measured (same conditions, 10 runs each):

| case | before | after |
|---|---|---|
| `bold-matrix` `\mathbf{A}\mathbf{x}=\lambda\mathbf{x}` | 0/10 | **10/10** |
| `bold-vector` `\mathbf{W}\mathbf{x}+\mathbf{b}` | 4/10 | **10/10** |
| `text-upright` `\operatorname{softmax}(\mathbf{W}\mathbf{h})` | 9/10 | 9/10 |
| `roman-diff` | 8/10 | 9/10 |
| `bold-accent` (`\hat{\mathbf{y}}`) | 3/10 | **8/10** |
| `bold-sub` (`\mathbf{x}_i\mathbf{x}_i`) | 0/10 | **10/10** |
| **total** | **64/100** | **94/100** |

False positives (`\mathbf` appearing on a formula that is not bold): measured with `--invented-bold` across **all four variants** — paper 0/38, large (18 pt) 0/38, dark 0/38, small 1/38 (not reproducible: 0 in 5 re-runs of the same picture, the model wrote `\boldsymbol` itself). The regression gate still holds formula 40/40.

At 18 pt there used to be **4 false positives** (`sqrt-simple`, `accent-vec`, `script-simple`, `script-nested` — `\mathbf{a}`, `\mathbf{x}` … on ordinary 18 pt formulas). Absolute pixels were the cause; after switching to the ratio test above it is 0 under the same pictures and run conditions.

### Boldness overlapping Greek letters

`\mathbf{\beta}` does not embolden a beta in most math fonts (`\mathbf` switches to an upright text font that has no Greek). If the picture shows a bold beta the right answer is `\boldsymbol{\beta}`, and the model wrote `\mathbf{\beta}` in 2 of 10 `bold-accent` runs. So **when everything inside `\mathbf` is a Greek command it becomes `\boldsymbol`**, and doubled boldness (`\mathbf{\boldsymbol{\beta}}`, `\mathbf{\mathbf{y}}`, the accented `\mathbf{\dot{\boldsymbol\beta}}`) loses its outer layer (3 of 15 runs). The accent-removal step sometimes leaves only `\mathbf`, so the same cleanup runs once more at the end of the pipeline.

When the outer `\mathbf` really does bold a letter — `\mathbf{a\boldsymbol\beta}` — it is left alone.

### Deciding lower/upper case from glyph height

Reading `\sum_{i} \mathbf{x}_{i}\mathbf{x}_{i}` 10 times returns the second glyph as a capital **`\mathbf{X}`** all 10 times — the picture has a lowercase x. The boldness is already right, so stroke thickness cannot fix it.

Case is decided by height. Because "the capital height of this line" differs per line, two pieces of evidence are used together.

1. **An attached subscript**: a bold glyph with a subscript under it gives the subscript about 0.7 of the body size, which back-computes the x-height (`\mathbf{x}_{i}`: subscript 8 px → x-height 11.4 px). A glyph inside that range is lowercase
2. **Not the tallest glyph of the line**: the W of `\mathbf{W}_{q}` is the tallest glyph (19 px) in its line, so it stays a capital. `\mathbf{x}` has taller glyphs (13 px) in its line, so it is judged lowercase

Only when both hold, and **only when the number of bold characters equals the number of bold glyphs in the picture exactly**, is a glyph lowered to lowercase. The reverse (lowercase → capital) is never done — height alone cannot tell `\mathbf{x}\mathbf{y}` from `\mathbf{W}`.

Measured: `bold-sub` 0/10 → **10/10**, `bold-mixed` (`\mathbf{W}_q\mathbf{h}_t`) stays 10/10, `text-upright` stays 9/10.

### Removing accents the picture does not have (accentFix)

Reading `\hat{\mathbf{y}}` 10 times gives `\hat{\mathbf{\dot{y}}}` 7 times — the picture has no dot. An accent is a small blob floating above a glyph, so it can be counted.

1. `\hat/\bar/\tilde/\vec` count as **wide** marks, `\dot/\ddot/\acute/\grave` as **dots**
2. The picture's marks above glyphs (a small component overlapping the body glyph horizontally) are counted in the same two classes
3. Only when the reading claims **more** marks than the picture shows is the inner accent stripped (`\dot{y}` → `y`). The reverse (adding) is never done

Measured: `bold-accent` 2/10 → **8/10**. The four accent cases (`accent-bar/hat/tilde/vec`) still pass the gate (40/40).

Remaining limits:
- ~~`bold-sub` is a resolution limit~~ → **solved by the case rule** (below)
- `bold-accent`'s invented `\dot{y}` was caught separately by **accent comparison** (below)
- What still fails has nothing to do with boldness: in `bold-accent` the model reads `\beta` as `\theta` (7/10), and in `roman-diff` the `\mathrm` goes missing (8/10)
- Formulas whose symbol count differs from their glyph count (long lines with brackets and operators) are **left alone on purpose** — better a miss than a wrong hit
- The measurement tools were fixed too: the scorer now normalises `\mathbf{Wh}` and `\mathbf{W}\mathbf{h}` to the same thing (that fix alone moved the baseline from 56 to 64, and every before/after comparison since uses the same scorer)

## Three-level nested subscripts — the picture decides (on by default)

The model cannot read `p_{i_{j_{k}}}` on its own: at 2×, 4×, 6× and 8× it gets flatter, adding nesting rules to the prompt changes nothing, and **even cutting out only the staircase** and re-reading at 3×, 4×, 5× returned `O_{i j k}` in all 9 runs (it invents a base letter that is not there).

So it looks at the picture. Rather than splitting every glyph (an italic `W` or `p` breaks into several components) it measures only **how far the bottom line of the tail ink drops** compared with the start:

| picture | drop of the bottom line |
|---|---|
| `p_{i_{j_{k}}}` `p_{i j k}` (nested render) `x_{i_{j}}` | **12 · 12 · 8 px** |
| `p_{i j k}` `x_{i j}` `x_{i g}` `p_{a g p y}` `q_{u v w}` `T_{i j}` `W_{i j}` | 2 · 2 · 3 · 2 · 4 · 4 · 5 px |

Nesting is added only past the threshold `max(6, base glyph height × 0.45)`, and only to a `_{…}` group at the **end** of the formula (2–4 letters, already-nested forms excluded). The 5 px that a `j` tail produces stays under the threshold, so a common multiple index like `T_{ij}` is untouched.

Measured (TeX 200 dpi, 5 runs): `p_{i_{j_{k}}}` 0/5 → **5/5**, `x_{i_{j}}` 5/5, the flat `x_{i j}` 5/5 unchanged, `T_{i j}^{k^{l}}` 4/5 (one exponent misread unrelated to nesting), and `p_{i j k}` / `p_{a g p y}` fail as `P_{...}` / `P a g p y` but **no run got the nesting wrong** (checked in the log). The regression gate's script group also went 11/12 → **12/12**, so the baseline was raised.

### Restoring style from the picture (`\mathcal` · `\mathbb`)

The model often loses the style of script and blackboard capitals (`\mathcal{C}` → `\mathbb{C}` or `C`). The glyph shape is still in the picture, so the style is decided from the picture.

- **Training data**: A–Z × five styles (`\mathcal`, `\mathbb`, italic, `\mathrm`, `\mathbf`) rendered by real TeX at 8·10·12·18 pt × 150·200·300 dpi, plus blur and scale variants — 15,600 samples. The 10 pt/200 dpi setting (the paper-capture case) is **held out of training entirely** and used only for validation.
- **Representation**: each glyph is normalised into a 20×20 ink-coverage grid (aspect preserved, mean ink per cell) → 3 levels 0·1·2 (2 bits). Two k-means prototypes per style → **260 prototypes, 26 KB**, compiled into `GlyphStyle.swift`.
- **Verdict**: since the reading already knows the letters, prototypes are compared only within the same letter. Both margins (distance gap to other styles of the same letter, `styleMargin`, and to other letters, `letterMargin`) must be at least 25 and 20.
- **Alignment**: a slot is rewritten **only when the number of visual tokens in the reading equals the number of glyph clumps in the picture exactly**. Otherwise nothing changes.

Measured (200 dpi, 5 runs): `f(x) \in \mathcal{C}` **4/12 → 5/5**, `\mathcal{C} = \{x : x > 0\}` **0/12 → 5/5**. Controls unchanged: `\mathbb{R}` 5/5, `C x + d` 5/5, `C` 5/5, `A x + b` 5/5, `L` 5/5, the gate's style group 10/10. For false positives, 12 expressions × 3 runs — `C = 2\pi r`, `F = ma`, `(A + B)^{2}`, `E = mc^{2}`, `\Delta G = H - TS`, `P(A \mid B)`, `N = 5`, `x \in R`, `V = \frac{4}{3}\pi r^{3}`, `K + Q`, `T_{1}`, `X \to P` — produced **0** wrong styles. Validation accuracy on settings that never appear in training: style 98.5 % / letter 98.5 %, and still above 99 % style under blur and 2×/3× scaling. To rebuild: `scripts/glyph-style-train.py` (no GPU, a few CPU seconds).

### When the radical swallows a whole term

The model sometimes wraps only one term in a radical and puts the rest outside: `\sqrt{\frac{a+b}{c}}` comes back as `\frac{\sqrt{a+b}}{c}`. There is no scope to "move" here, so the prefix rule above cannot help. Instead, when the bar **covers all the ink of the formula**, the radical *is* the formula, so the whole formula is rebuilt from the reading of the region under the bar:

- only when all ink under the bar lies inside the bar's x range, no more than one ink clump sits to the left of the bar (the radical's tail), and there is **no wider horizontal rule below** (so it is not a radical inside an outer fraction).
- every atom that was inside the old radical must survive, in order, in the new reading — a crop that loses or invents a term is rejected.

Measured (200 dpi, 5 runs): `\sqrt{\frac{a+b}{c}}` 0/5 → **5/5**, while `\sqrt{\frac{a}{b}}`, `\sqrt{\frac{a}{b}}+\sqrt{\frac{c}{d}}`, `\sqrt{a+b}+c`, `\sqrt{a^{2}+b^{2}}` and `\sqrt{x}+\sqrt{y}` stay 5/5, `\frac{\sqrt{a}}{b}` stays 5/5 (caught by the outer-fraction guard) and every gate group keeps its baseline.

## What still does not work (and the measurements behind it)

| failure | measurement | why it is not fixed yet |
|---|---|---|
| style on a formula that is not a single line (`\frac{\mathcal{C}}{2}`, expressions with two or more capitals) | not corrected | Matching glyphs to reading tokens requires that "one clump = one token" holds. With sub/superscripts, fractions or radicals, or with two or more capitals, there is no way to tell which clump is which letter, so **nothing is touched** (no guessing without picture evidence). |
| letter identity inside `\boldsymbol{\beta}` | β→θ in 1 of 5 `bold-accent` runs | This is a letter misread, not a style problem (it survives normalisation and weight correction). |

## The order one capture goes through

```
ink gate (a blank crop never calls the model)
→ read (2× upscale, 15 s deadline by default + one retry)
→ cross-check (second read of the inverted image, verifyRead)
→ nested fraction reassembly (fracFix)
→ superscript re-read (nestFix)
→ tail re-read (tailFix, only when nested scripts are present)
→ remove accents the picture does not have (accentFix)
→ bold recovery (boldFix, stroke thickness) + case decision
→ upright recovery (uprightFix, glyph slope — \mathrm on the differential d)
→ radical scope repair (radicalFix)
→ hints / prose gate → clipboard
```

These behaviors are all **on by default and have no switch in Settings** — they are defaults whose benefit has been measured, so there is no reason to turn them off, and a switch would force the user to judge which combination is right (which is why Settings only shows example cards explaining them). To turn one off for a single run use a CLI flag (`--no-verify` · `--scale 1` · `--no-bold-fix` · `--no-style-fix` · `--no-warmup` …); flags never overwrite the stored settings.

## First run · timeouts · cask install

**First-run guide** — appears once, on the first launch: it tells you the shortcut, the recognition engine (on-device or network) and the screen-recording permission state, and opens Settings straight away when the permission is missing.

**Model warmup** — at launch the app runs the model once on a small image (`Warmup`). Measured: within one process the first call is **0.91 s** → **0.19 s** for the second, and on real formula crops 2.4 s → 1.3 s. Without the warmup the user's first capture pays that cost. `--no-warmup` turns it off for one run (there is no switch in Settings).

Precisely: the cold cost is **while the model daemon is not up yet**. When the daemon is already loaded (say, an immediate relaunch) `--warmup` reports `cold=0.24s warm=0.21s`. So the gain is concentrated in the first launch after login or boot.

**Model timeout** — each call has a **15 s** deadline (`AsyncDeadline`); past it the app retries once and then fails with a clear message. It used to be that a stalled model left the capture HUD spinning forever. Adjust with `--deadline <seconds>`.

**cask install** — Homebrew will not install a cask file that merely sits in a path, so `scripts/cask-verify.sh` creates a temporary tap and actually installs and verifies it. Checks: the signature chain, quarantine removal (postflight), the self test, and recovery through `install.sh` after uninstalling.

```
signature: ok / Authority=Apple Development / quarantine: absent / 14/14 checks passed
```

Homebrew attaches quarantine to the downloaded cask, and an un-notarized app will not launch that way. So the cask carries a `postflight` that runs `xattr -dr com.apple.quarantine` (measured before adding it: quarantine PRESENT).

## Regression gate `./scripts/regress.sh`

A safety net that pins the improvements so far. It runs a fixed corpus against the installed build (40 formulas + 10 nested fractions + 12 nested scripts + 10 styles) and exits **1** when a score drops below `scripts/regress-baseline.json`.

- Each case is **re-read up to 6 times, stopping the moment it is correct**. With 2 fixed retries the gate raised false alarms on most runs because of these two cases (measured over 10 runs):

  | case | correct rate | pass rate with 2 fixed retries |
  |---|---|---|
  | `style-mathbf` (bold `\mathbf{W}`) | **4/10** | 64 % |
  | `nested-simple` (nested fraction) | 8/10 | 96 % |

  Now only failing cases are retried, so a healthy corpus finishes in one run per case, and a case that uses all 6 is genuinely unstable (each run prints `retry: style-mathbf×3 …`).
- The corpus is rendered once into `.build/regress/` and reused
- The style group checks that `\mathbf` / `\mathrm` / `\mathcal` survive — bold and upright recovery breaking silently is caught here
- When something improved, raise the bar with `./scripts/regress.sh --update`
- The scripts find a `python3` of 3.10 or newer themselves (it works on a minimal PATH where `/usr/bin/python3` is 3.9). `PYTHON_BIN` overrides it

## Re-reading the script block — deep nesting recovery (on by default)

`T_{ij}^{k^{l}}` comes back as `T_{i j}^{k l}` — the model **loses the nesting depth**. Every letter is read, only the structure is gone, so prompting does not fix it.

So only when the result contains a **flat superscript group holding several tokens** (`^{a b}`):
1. find the **ink block above and to the right of the body band** (the row with the most ink) in the picture (`ImageTools.superscriptRegion`, expanding across gaps of up to 10 px between nested scripts)
2. read just that block at 3×, 4× and 5× (one of those scales produces `k^{l}`)
3. adopt only a reading whose tokens are the **same in the same order** with more nesting (`ScriptTail.adoptable`) — a new symbol or a changed order is rejected

**Subscripts cannot be fixed this way.** The only thing findable in the picture is ink above the body, so a collapse such as `p_{i_{j_{k}}}` → `p_{i j_{k}}` stays (by design only `^` groups are targeted).

Measured:
| | result |
|---|---|
| `T_{ij}^{k^{l}}` (10 runs) | 8 correct (the `k^{l}` is recovered), 2 failures |
| 12-case nested-script benchmark | 9/12 → **10/12** |
| 40-formula full path | **39/40**, 1.69 s on average |

## Tail re-read — fixing script direction (on by default)

Within one line the model **carries the script level of the front into the back**. `a_{b_{c}} + d^{e^{f}}` came back as `a_{b_{c}} + d^{e_{f}}` in all 8 runs, while the same picture cut just before the `+` read `d^{e^{f}}` correctly.

So only when the result contains **a script inside a script** (`^{…_{…}}`) does the app re-read the region after the last wide empty band (`ScriptTail`), and it replaces the tail **only when the two results are identical apart from `^`/`_`**.

Safeguards:
- only when the common tail is at least 8 characters (`d^{e_{f}}` vs `d^{e^{f}}` share 11)
- **no replacement when the re-read has fewer sub/superscripts** — this blocks a swap that drops a level, like `p_{i j_{k}}` → `p_{i j k}`
- a swap can only change `^`↔`_`, so no new content can enter

Measured (40 formulas, default vs tail-fix back to back under the same conditions): 36/40 → **38/40**, fired once (exactly that case), worsened 0. The 12-case nested-script benchmark is 9/12 (the remaining failures are the three-level collapse `T_{ij}^{k^{l}}` → `k l` and the two-level collapse `p_{i j_{k}}`). Default path averages 1.62 s.

It is on by default. There is no switch in Settings, and `--tail-fix` is the flag that turns it on explicitly (its firing conditions are narrow and it measured 0 regressions, so there is no flag to turn it off). `tail=` on `--recognize` and the log tell you whether it fired.

## 2× upscale before reading (default)

The crop is **upscaled 2×** before it goes to the model (`ImageTools.upscaled`, bicubic). Small subscripts and bold glyphs in particular come back to life.

| condition (40 TeX renders, average of 2 runs) | 1× | 2× |
|---|---|---|
| paper 10 pt/200 dpi (a PDF crop) | 67/80 | **75/80** |
| large 18 pt (slides) | 70/80 | **74/80** |
| dark 12 pt white on black | 68/80 | **72/80** |
| small 8 pt/300 dpi (already sharp) | **75/80** | 71/80 |

An already-sharp 300 dpi render loses a little, so `--scale 1` reverts it for one run (there is no switch in Settings; the default is 2×). The upscale applies **only to the pixels sent to the model**; radical detection, crop geometry and the cross-check comparison keep the original coordinates.

On the full 40, paper accuracy goes 33/40 → **37/40** and the average time 1.30 → 1.57 s.

## Reading twice and cross-checking (on by default)

Trusting a single read lets the model **invent items that are not there**. `\frac{\frac{a}{b}}{\frac{c}{d}}` was once read as `\frac{a}{\frac{b}{c}} = \frac{c}{d}`, inventing an equation term.

So after producing a result the app reads the **inverted image** (`ImageTools.inverted`) once more and compares the two (`ReadAgreement`). The comparison treats **typesetting differences as equal** — `{\frac12}` vs `\frac{1}{2}`, `\operatorname*{lim}` vs `\lim`, `\mid` vs `|`, `\begin{array}{l l}` vs `{c c}`, `\mathbf{y}` vs `y` — and treats a difference in symbols, case, accents or structure as different.

| item | measured (40 TeX renders) |
|---|---|
| the two reads are identical | 32/40 |
| identical and correct | 31/32 |
| disagreement warning | 7/40 (17.5 %) |
| of the warnings, the first read was actually wrong | 5/7 (precision 71 %) |
| of the wrong results, caught by a warning | 5/7 (recall 71 %) |
| extra cost | +0.24 s (1.30 s → 1.54 s) |

On disagreement the app **copies the first result** but shows `the two reads disagree — please check` together with `second read: …` in the preview. It does not pick a winner automatically: measured, the first read was right in 2 of 7 disagreement cases and the second in 4 of 7, so any rule would sometimes pick the wrong side.

`--no-verify` turns it off for one run (there is no switch in Settings; it is on by default).

## When Apple Intelligence is switched off

The default engine is the on-device model only, so with Apple Intelligence disabled in System Settings the app cannot do anything. In that state the menu bar shows `⚠️ Apple Intelligence is required — Open Settings`, and the settings window turns into the same guidance (the tooltip carries the reason as `unavailable: …`). The state comes from `SystemLanguageModel.default.isAvailable`, and `--recognize` still fails with an explicit error.

## Limits

- Picture corrections do not fix everything (measured 2026-12-12). `\vec` is **0/5** in both dark and 18 pt — when the arrow touches the glyph they merge into one component and never become an accent candidate (`\vec{v} \cdot \vec{w}` → `v \cdot w`). 18 pt is still the weakest at 35/40: in expressions with **two or more** accents the second mark is not restored (`accent-hat` 0/5 — the reading already claims a `\hat`, so the addition step backs off entirely), `script-nested` loses superscript nesting, and `frac-nested` is 3/5. Case confusion such as `c^2`→`C^2` is a model misread and remains (it does not change with `--no-bold-fix`).
- macOS 14+ (ScreenCaptureKit `SCScreenshotManager` is required). Developed and verified on macOS 26/27.
- The screen-recording permission has to be granted by the user; an app cannot grant it on its own behalf.
- Unless you pick an external AI, a formula image never leaves the machine (`applemodel`). Choosing `openai`/`codex` sends the image and the prompt.
- The Apple Vision OCR path was removed by user decision on 2026-11-16. It measured 0/20 on radical scope, missed a radical entirely in 11 of 22, and reached only 12–21/30 recall on the formula/prose gate, so mixing it in brought no gain; the "offline option that uses no AI" went with it (history stays in the commits).
- Without a Developer ID `spctl --assess` fails. That is expected and has no effect on launch for install paths without quarantine (Homebrew, the scripts).
- When upright arguments arrive with spaces between the letters (`{\mathrm{ p o s }}` for `\mathrm{pos}`) they are copied closed up. Spaces are ignored in math mode anyway, so the result is the same and only the pasted text is easier to read. Spaces inside `\text{...}` are content and are never touched.
- The preview is **not TeX** but a mini LaTeX renderer. Supported: `\frac`, `\sqrt`, `^{}`/`_{}`, `\left(\right)`, `pmatrix`/`array`, `\mathbf` (bold), `\mathrm`/`\text`, `\mathcal` (script), `\hat` `\bar` `\tilde` `\vec` `\dot` `\overline`, Greek letters and operator symbols. An unknown command shows a red placeholder and a warning (this is not exact typesetting). The supported list lives in `MiniLatex.symbolMap`, and the symbols that real readings produce (`\ell`, `\prime`, `\mathbb`, `\varphi`, `\top`, `\circ` …) are pinned by unit tests at 0 `unknown`s.

## License

MIT — [LICENSE](LICENSE).

