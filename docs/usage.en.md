# LaTeXSnip — usage, settings and engines

The menu bar panel, the settings window, the recognition engines and the behavior summary.

## How it works

1. **Hotkey** — Carbon `RegisterEventHotKey`. No Accessibility permission needed.
2. **Capture** — ScreenCaptureKit `SCScreenshotManager` captures every display at native resolution. The selection overlay appears on top of that screenshot only after the capture finished, so a screen that changes mid-selection cannot skew the result.
3. **Selection** — one line at the top of the screen says what to do. First click is one corner, second click the opposite one (dragging works too). `Esc` cancels.
4. **Recognition** — the default is the **Apple on-device model** (FoundationModels, runs on the machine) — nothing goes over the network. Settings can switch to **Pix2Text MFR 1.5** (runs on the machine), **Codex 구독** (subscription) or **Custom API**; the last two are called only when you pick them (⚠️ the captured image may be sent outside your Mac).
5. **Confirm / retake** — a `✅ Convert ⏎` / `🔄 Select again R` / `❌ Cancel Esc` bar appears.
6. **Queue** — a formula you confirm with `Convert` joins a queue that is read one at a time, in capture order. The next formula can be captured while an earlier one is still converting. Each capture is read with the engine, address, key, model and prompt set when it was queued, except that one queued under an external engine is read on-device if you switch to an on-device engine while it waits; one queued under an on-device engine is never sent out, whatever you change later.
7. **Copy and verify** — `LatexSanitizer` strips the wrapping (code fences, `$`, `\documentclass`) and writes to `NSPasteboard`; the result is rendered by the mini LaTeX renderer and the preview badge reports the real clipboard state (`Copy again` = ⌘C).

Cleanup and repair never trust the raw output: blank-crop gate → 2× upscale → cross-check → nested fraction reassembly → superscript/tail re-reads → accent, bold, upright, delimiter and style repairs → radical scope repair. The reasoning, safeguards and measurements for each step are in **[docs/reference.en.md](reference.en.md)**.

## Using it

Clicking the `∫` icon in the menu bar opens a **panel the app draws itself** (not an `NSMenu` — a navy glass panel with mint highlights, supporting hover, ↑↓, Enter and Esc):

- **Capture formula** — the same action as the hotkey
- **Copy last result / Preview (⌘P)** — write the last result again, or render it
- **Recent conversions** — copy an earlier result again
- **Check for updates** — becomes **Install update** in the same place when a new build exists
- **Settings (⌘,)**, **Quit (⌘Q)** — "Turn on screen recording / Restart" appear alongside only while the permission is off

The menu only holds what a user actually uses. Developer items (prompt, codex path, log and permission reset) unfold only when you press **Advanced** at the bottom of the settings window. The **Release feed** row under Advanced only shows the fixed address (to try another feed run `LaTeXSnip --release-feed <url>`).

The default settings screen is three groups: **engine** (engine choice, plus address, model and API key only for Custom API, and the model-file status only for Pix2Text) · **shortcut** · **updates** (periodic check, interval, check now, **release notes**, GitHub repository). The **release notes** in the update card only show what the release published (select and copy, no editing), and the **GitHub repository** button beside them opens the repository page. The **recognition behaviors** (cross-check, 2× upscale, subscript re-read, nested fraction reassembly, bold recovery, accent check, warmup) have **no on/off switches and are always on**; the screen only explains what they do, so they are folded into **Advanced** to keep the default screen short. Open **Advanced** and the first group is "Recognition behaviors", with "Developer settings" under it.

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
- **Several in a row**: capturing again within 20 seconds of the last capture or result shows a **list** at the top right of the screen instead of the preview. Each formula shows waiting, converting, its result or a failure; click a result to copy it, or **모두 복사** (copy all) to copy every finished one, one per line. The list goes away 12 seconds after the last one finishes (it stays while the pointer is on it), and closing it does not stop the conversions
- The clipboard gets the formula that finished last. If you pick one from the list while others are converting, the ones already waiting do not overwrite it
- Preview ▸ **Copy again** (⌘C): write the same value to the clipboard again
- Menu ▸ **Preview last result** (⌘P): render the last result again
- Errors go to the HUD at the bottom of the screen and to `~/Library/Logs/LaTeXSnip.log`. The log keeps only the **first 60 characters** of a result (never the whole formula) and rolls over to `.1.log` past 1 MB.
- The behaviors are always on with no switches. To skip one for a single run use a command-line flag (`--no-verify` · `--scale 1` · `--no-bold-fix` …); flags never overwrite the stored settings.

**style bold corpus, 5 repetitions, including attached bold characters**: 47/50 before → **50/50 after** (all 10 cases always correct).
The scorer normalises two things as well — script order (`x^{t}_{i}` = `x_{i}^{t}`) and overlapping boldness (`\mathbf{\boldsymbol{\beta}}` = `\boldsymbol{\beta}`). Both used to count a correct reading as wrong, so it was not the verdict that wavered.

## Recognition engines

| engine (`--backend`) | requirements | measured latency | network | measured accuracy (3 formulas) |
| --- | --- | --- | --- | --- |
| Apple Intelligence `applemodel` (**default**) | Apple Intelligence on (macOS 27) | 1.3–3.0 s | none | **3/3** |
| Pix2Text MFR 1.5 `pix2text` | Apple Silicon Mac, model download (about 160 MB) | median 0.65 s | download only | 22 of 242 hard formulas wrong (9.1%) |
| Codex 구독 (subscription) `codex` | `codex` CLI installed, sign in from settings | 6–8 s | **sends the image** | **3/3** |
| Custom API `openai` | address and model (API key for api.openai.com) | 2–4 s | **sends the image** | not measured (no key) |

The default is `applemodel` (the Apple Intelligence model that runs on the machine). `codex`/`openai` are external AIs called **only when you pick them in Settings**.

⚠️ With **Codex 구독** the captured formula image may be sent outside your Mac (to OpenAI); with **Custom API** it may be sent to the server at the address you entered. The settings window, the menu bar panel and the first-run guide say so too.

### Pix2Text MFR 1.5

- Recognition stays on this Mac. The model is MIT-licensed.
- The files are not part of the app. On first use the model is downloaded from Hugging Face and ONNX Runtime from GitHub (about 160 MB).
- Selecting the engine in Settings downloads nothing. The download starts when you press **내려받기** (download) or **저장** (save) while the files are missing. The menu bar panel and `LaTeXSnip --download-model` can start it too.
- The files live in `~/Library/Application Support/LaTeXSnip/pix2text-mfr-1.5`; delete that folder to remove them.
- It reads once. The re-reads and repairs under "Recognition behaviors" below do not apply (the blank-crop gate does).
- A line of body text cut off at the top or bottom of the selection is blanked before reading. A whole line of text inside the selection stays and may be read as part of the formula, so select only the formula.

### Codex 구독 (subscription)

- Choosing this engine in settings shows whether you are signed in, with a **로그인** (sign in) button when you are not.
- The button runs `codex login` in Terminal and you finish in the browser. The settings window then updates by itself.
- The Codex CLI keeps the credentials; the app only checks the state with `codex login status`.
- Without the CLI the button becomes **설치 방법** (how to install). If it is installed elsewhere, set the path under 고급 (advanced).

### Custom API

- Any server with OpenAI-compatible chat completions. The address works with or without `/chat/completions`.
- `http` addresses are allowed only for `localhost`, `127.0.0.1`, `::1` and `*.local`; everything else has to be `https`.
- The API key is required only for `api.openai.com`. Leave it empty for local servers.

## When Apple Intelligence is switched off

The default engine is the on-device model, so while Apple Intelligence is off the app cannot recognise anything until another engine is picked. In that state the menu bar shows `⚠️ Apple Intelligence is required — Open Settings` and the settings window turns into the same guidance (the state comes from `SystemLanguageModel.default.isAvailable`).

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

The conditions, safeguards and full tables for each behavior are in **[docs/reference.en.md](reference.en.md)**. The failure-mode benchmark (40 cases × 4 conditions) is **153/160** (paper 40 · small 40 · large 35 · dark 38).
