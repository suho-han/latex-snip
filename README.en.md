# LaTeXSnip

<https://github.com/suho-han/latex-snip> · [한국어](README.md)

Turns a formula on screen into LaTeX on the clipboard with **one hotkey and two clicks**.
It installs and runs without a Developer ID signature, notarization or a DMG.

    ⌘⇧X  →  the screen freezes  →  first click (one corner) + second click (the other)  →  LaTeX is on the clipboard

## Screenshots

<img src="docs/images/menu.png" width="220" alt="Menu bar panel"> <img src="docs/images/preview.png" width="330" alt="Preview after copying"> <img src="docs/images/action-bar.png" width="330" alt="Action bar after the selection">

Menu bar panel · the preview right after copying (the badge reports the real clipboard state) · the `Convert ⏎ / Select again R / Cancel Esc` bar.

<details>
<summary>Settings · the behavior cards in Advanced · the first-run guide</summary>

<img src="docs/images/settings.png" width="520" alt="Settings window">

Three groups by default: engine · shortcut · updates.

<img src="docs/images/settings-advanced.png" width="520" alt="Settings, advanced section with the behavior cards">

**Advanced ▸ Recognition behaviors** — every behavior carries a card: the input (a real paper crop) on the left, what the model actually returned on the right. The card alternates every 2.6 s between `지금` (read with the behavior) and `빼면` (read without it).

<img src="docs/images/first-run.png" width="420" alt="First-run guide">

The first-run guide (non-modal).

</details>

The images are saved by **the app's own demo modes** (`--snapshot` on `--demo-menu` · `--demo-settings` · `--demo-ui` · `--demo-first-run`): no screen-recording permission is needed, and they show exactly what the app draws. The red `화면 기록 꺼짐` (screen recording off) pill in the settings footer is there because the snapshotting process has no permission; in an installed copy it turns green once you grant it.

## How it works

1. **Hotkey** — Carbon `RegisterEventHotKey`. No Accessibility permission needed.
2. **Capture** — ScreenCaptureKit `SCScreenshotManager` captures every display at native resolution. The selection overlay appears on top of that screenshot only after the capture finished, so a screen that changes mid-selection cannot skew the result.
3. **Selection** — one line at the top of the screen says what to do. First click is one corner, second click the opposite one (dragging works too). `Esc` cancels.
4. **Recognition** — the default is the **Apple on-device model** (FoundationModels, runs on the machine) — nothing goes over the network. `codex`/`openai` are called only when you pick them in Settings.
5. **Confirm / retake** — a `✅ Convert ⏎` / `🔄 Select again R` / `❌ Cancel Esc` bar appears.
6. **Copy and verify** — `LatexSanitizer` strips the wrapping (code fences, `$`, `\documentclass`) and writes to `NSPasteboard`; the result is rendered by the mini LaTeX renderer and the preview badge reports the real clipboard state (`Copy again` = ⌘C).

Cleanup and repair never trust the raw output: blank-crop gate → 2× upscale → cross-check → nested fraction reassembly → superscript/tail re-reads → accent, bold, upright, delimiter and style repairs → radical scope repair. The reasoning, safeguards and measurements for each step are in **[docs/reference.en.md](docs/reference.en.md)**.

## Install

**Public release**

    curl -L -o /tmp/LaTeXSnip-0.1.0.zip https://github.com/suho-han/latex-snip/releases/latest/download/LaTeXSnip-0.1.0.zip
    unzip /tmp/LaTeXSnip-0.1.0.zip -d /Applications
    xattr -dr com.apple.quarantine /Applications/LaTeXSnip.app && open /Applications/LaTeXSnip.app

**Build it yourself**

    ./scripts/build-app.sh          # dist/LaTeXSnip.app + zip + cask
    ./scripts/install.sh            # installs into /Applications, removes quarantine, launches

`build-app.sh` signs with the Apple Development certificate from the keychain and falls back to ad-hoc when there is none (no notarization).

**Homebrew cask** — put `dist/latexsnip.rb` into a tap's `Casks/` and upload the release zip:

    brew install --cask suho-han/tap/latexsnip

Homebrew downloads with `curl`, so no quarantine attribute is attached — and Gatekeeper only inspects quarantined apps.

**On another Mac** — clone the repository and build on that machine. It needs macOS 14+, a Swift toolchain (`xcode-select --install`) and, for the default engine, Apple Intelligence. A machine without a certificate falls back to ad-hoc, and then **the screen-recording permission has to be granted again after every rebuild**.

## Using it

- Clicking `∫` in the menu bar opens a panel the app draws itself: capture · copy/preview the last result (⌘P) · recent conversions · check for updates · settings (⌘,) · quit (⌘Q).
- **Settings** keeps three groups by default — engine · shortcut · updates — and the developer items unfold only behind **Advanced**.
- **Every recognition behavior is on by default and has no switch.** They are defaults whose benefit has been measured, so there is no reason to turn them off; to skip one for a single run use a CLI flag (`--no-verify` · `--scale 1` · `--no-bold-fix` · `--no-style-fix` · `--no-warmup` …). Flags never overwrite the stored settings.
- Leaving the recognition prompt at its default is recommended (changing it did not change the on-device model's output statistically).
- Log: `~/Library/Logs/LaTeXSnip.log` — only the **first 60 characters** of a result, rolling over to `.1.log` at 1 MB.

## Updates

The app follows **releases only** (a checkout build never replaces itself).

    LaTeXSnip --update-check [--json]   # check now / machine-readable
    LaTeXSnip --update-apply            # download → verify signature, version, checksum → swap → relaunch

| state | meaning | installs itself |
|---|---|---|
| `up-to-date` | the installed copy is the newest release | – |
| `available` | a newer release with a zip asset exists | yes |
| `development` | built from a checkout without a release tag | no |
| `blocked` | newer release, but no zip asset | no |
| `failed` | the feed could not be read (private, missing, network) | no |

- Checks are on by default every 6 hours and make **one anonymous** request to `releases/latest` (no token is stored, so the repository has to stay public). If that API is blocked (60 requests/hour/IP) it retries against `releases.atom`, and the checksum is verified against the `…zip.sha256` asset uploaded alongside the zip.
- Before applying it checks ① bundle id ② version ③ the sha256 the release declares ④ `codesign --verify --deep --strict` ⑤ the signing team (`XFC9GKL27H`); anything disagreeing changes nothing. A new build under the same version is recognised by the asset checksum (or the build time).
- Publishing: `./scripts/release.sh 0.1.0` — while the version stays 0.1.0 this **replaces the tag, release and assets under the same number** (`REPLACE=1`). Commits after a release make checkout builds development builds, so re-publish to keep an installed copy in step.

The full rules (CDN cache, fallback, swap confirmation) are in **[docs/reference.en.md](docs/reference.en.md#releases-and-auto-update)**.

## Recognition engines

| backend | requirements | measured latency | network | measured accuracy (3 formulas) |
| --- | --- | --- | --- | --- |
| `applemodel` (**default**) | Apple Intelligence on (macOS 27) | 1.3–3.0 s | none | **3/3** |
| `openai` | API key | 2–4 s | yes | not measured (no key) |
| `codex` | `codex` CLI login | 6–8 s | yes | **3/3** |

The default is `applemodel` (the Apple Intelligence model that runs on the machine). `openai`/`codex` are external AIs called **only when you pick them in Settings**.

## When Apple Intelligence is switched off

With the on-device model as the only default engine, the app cannot recognise anything while Apple Intelligence is off. In that state the menu bar shows `⚠️ Apple Intelligence is required — Open Settings` and the settings window turns into the same guidance (the state comes from `SystemLanguageModel.default.isAvailable`).

## CLI

The executable inside the app bundle is also a CLI (for tests and automation). `--help` lists everything.

    LaTeXSnip --recognize formula.png --copy        # file → LaTeX → clipboard
    LaTeXSnip --simulate-snip screen.png --rect 300,190,900,280 --scale 2 --copy
    LaTeXSnip --render out.png --latex "\frac{1}{2}"   # PNG from the preview renderer
    LaTeXSnip --update-check [--json] | --update-apply
    LaTeXSnip --permission | --selftest | --version | --help
    LaTeXSnip --backend applemodel|openai|codex --prompt "..."
    LaTeXSnip --recognize f.png --no-fix --no-verify --scale 1     # change repair/cross-check/scale for this run
    LaTeXSnip --ink-stats f.png | --bold-stats | --accent-stats | --upright-stats | --radical-stats | --style-stats
    LaTeXSnip --demo-menu --snapshot m.png | --demo-settings [--advanced] --snapshot s.png | --demo-ui

`--recognize` reports `verify=same|diff|off`, `tail=flipped<n>|none`, `note=`, `raw=` and `prose=` on stderr.

## Recognition behaviors — what each one fixes

| behavior | what it does | measured (before → after) |
|---|---|---|
| blank-crop gate | skips the model below 0.1 % ink | blank crops 0.000–0.05 % vs formulas 2.8–11.7 % |
| 2× upscale | upscales only the pixels sent to the model | paper 67/80 → **75/80** |
| cross-check | compares against a second read of the inverted image | 7/40 disagree; 5/7 of those were wrong, +0.24 s |
| nested fraction reassembly | finds the bars and re-reads above/below | removes invented equations |
| superscript re-read | re-reads the ink block above the body at 3×/4×/5× | nested scripts 9/12 → **10/12** |
| bold recovery | stroke thickness + case decision | 64/100 → **94/100** |
| accent check/restore | compares claimed accents with the picture | bold-accent 2/10 → **8/10** |
| upright recovery | glyph slope gives `\mathrm` on the differential `d` | roman-diff 3/5 → **5/5** |
| radical scope repair | re-reads only the region under the bar | 16/20 → **20/20** |
| style recovery | glyph grid + 260 prototypes for `\mathcal`/`\mathbb` | `\mathcal{C}` 4/12 → **5/5** |
| warmup | runs the model once at launch | first capture 2.4 s → **1.3 s** |

The conditions, safeguards and full tables for each behavior are in **[docs/reference.en.md](docs/reference.en.md)**. The failure-mode benchmark (40 cases × 4 conditions) is **153/160** (paper 40 · small 40 · large 35 · dark 38).

## Why it runs without notarization

| item | state |
| --- | --- |
| code signature | Apple Development certificate when available, ad-hoc otherwise |
| notarization | none (`spctl` refuses — expected) |
| quarantine | never set on the bundle → not a Gatekeeper subject |
| install path | `/Applications/LaTeXSnip.app` |

An ad-hoc signature pins the designated requirement to `cdhash`, so **every rebuild resets the screen-recording permission** while System Settings keeps the old entry switched on. A certificate signature fixes the requirement. Clean up once:

1. Settings ▸ **Advanced** ▸ **Reset permissions**
2. System Settings > Privacy & Security > Screen Recording: LaTeXSnip ON
3. Menu ▸ **Restart** (the permission does not reach a running process immediately)

The background and the `--permission` diagnostics are in **[docs/reference.en.md](docs/reference.en.md#why-it-runs-without-notarization-important)**.

## Layout

<details>
<summary>file list (Sources 49 · tests 25 · scripts 17)</summary>

    Sources/LaTeXSnip/        49 files
      main.swift              CLI entry point + app bootstrap + --help
      AppBootstrap.swift      menu bar icon, menu state model, permission guidance
      Brand.swift             design tokens + cards/dividers
      BrandControls.swift     custom controls (switch, segmented, field, popup, button, key cap)
      StatusMenu.swift        the dropdown panel (rows, hover, keyboard, subpanels)
      SelectionOverlay.swift  one overlay window per display + two-click rubber band
      SelectionActionBar.swift ✅ Convert / 🔄 Select again / ❌ Cancel bar
      PreviewPanel.swift      the rendered preview shown after copying
      SnipController.swift    orchestration of one snip + HUD
      SnipPipeline.swift      shared crop→recognise path (app and --simulate-snip)
      Geometry.swift          points↔pixels (pure functions, unit-tested)
      Capture.swift           ScreenCaptureKit capture, PNG encoding/cropping
      Clipboard.swift         the single place that writes the pasteboard (and reads back)
      HotKey.swift            Carbon global hotkey
      HUD.swift               status bubble
      Recognizer.swift        applemodel / openai / codex backends
      AppleModelStatus.swift  Apple Intelligence availability + wording
      AsyncDeadline.swift     model-call deadline
      Warmup.swift            warm the model up at launch
      LatexSanitizer.swift    output cleanup + unicode fallback (pure functions)
      Settings.swift          UserDefaults settings + CLI overrides
      SettingsWindow.swift    settings window + shortcut recorder
      RecognitionDemos.swift  the measured values behind the behavior cards
      MorphFormulaView.swift  in-place morph between two readings
      FirstRunGuideWindow.swift the first-run guide (non-modal)
      PermissionDragPanel.swift helper window beside System Settings
      Diagnostics.swift       cdhash / designated-requirement diagnostics
      Log.swift               file logger for ~/Library/Logs/LaTeXSnip.log
      SelfTest.swift          --selftest
      ImageInk.swift          ink ratio and binarisation polarity
      BoldInk.swift           per-glyph stroke-thickness measurement
      BoldWrap.swift          puts \mathbf back + lower/upper case decisions
      UprightInk.swift        puts \mathrm back on a differential
      AccentInk.swift         checks claimed accents against the picture
      AccentAdd.swift         restores accents only the picture has
      DelimiterInk.swift      removes vertical bars the picture does not have
      RadicalDetector.swift   radical-bar detection
      RadicalFixer.swift      boundary-based radical scope repair
      FractionRemedy.swift    nested-fraction reassembly
      ScriptTail.swift        subscript re-reads (nested superscripts, tail direction)
      ReadAgreement.swift     comparison against the inverted second read
      StyleRepair.swift       restores \mathcal · \mathbb style
      GlyphStyle.swift        glyph ink grid + 260 style prototypes (26 KB)
      MiniLatex.swift         mini LaTeX parser
      MiniLatexRenderer.swift mini LaTeX → CGImage layout and drawing
      Updater.swift           release-feed checks and the five-state decision
      ReleaseFeed.swift       release version parsing + API/Atom feeds
      ReleaseInstaller.swift  zip download → verification → bundle swap
      UpdateScheduler.swift   periodic check timer + auto-update policy
    Tests/LaTeXSnipTests/     25 files · 223 tests (2 only run with the local corpus PNGs)
    scripts/                  build-app.sh, install.sh, release.sh, regress.sh + regress.py + regress-baseline.json,
                              cask-verify.sh, make-icon.sh, make-icon.swift, make-demo-gif.swift,
                              extract-equations.swift, formula-benchmark.py, frac-benchmark.py,
                              script-benchmark.py, style-benchmark.py, sqrt-benchmark.py, glyph-style-train.py
    packaging/                cask template
    docs/                     reference.md · reference.en.md (detail), images/ (screenshots)

</details>

## Development

    /usr/bin/xcrun swift test       # 223 tests
    ./scripts/build-app.sh && ./scripts/install.sh
    ./scripts/release.sh 0.1.0      # tag + zip + gh release
    ./scripts/regress.sh [--update] # regression gate (fixed corpus, installed build)
    LaTeXSnip --update-check        # installed copy vs newest release

## Limits

- Picture corrections do not fix everything: `\vec` is **0/5** in dark and 18 pt (the arrow touches the glyph), 18 pt is 35/40 (expressions with two or more accents), and case confusion such as `c^2`→`C^2` stays a model misread.
- macOS 14+ (ScreenCaptureKit `SCScreenshotManager`). Developed and verified on macOS 26/27.
- The screen-recording permission has to be granted by the user, and unless you pick an external AI a formula image never leaves the machine.
- Without a Developer ID `spctl --assess` fails (expected). The preview is a mini LaTeX renderer, not TeX, so it is not exact typesetting.

The measured failure modes are in **[docs/reference.en.md](docs/reference.en.md#what-still-does-not-work-and-the-measurements-behind-it)**.

## License

MIT — [LICENSE](LICENSE).
