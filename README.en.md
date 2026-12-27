# LaTeXSnip

<https://github.com/suho-han/latex-snip> · [한국어](README.md)

Turns a formula on screen into LaTeX on the clipboard with **one hotkey and two clicks**.
It installs and runs without a signature, notarization or an installer.

    ⌘⇧X  →  the screen freezes  →  first click (one corner) + second click (the other)  →  LaTeX is on the clipboard

## Screenshots

<img src="docs/images/menu.png" width="220" alt="Menu bar panel"> <img src="docs/images/preview.png" width="330" alt="Preview after copying"> <img src="docs/images/action-bar.png" width="330" alt="Action bar after the selection">

Menu bar panel · the preview right after copying (the badge reports the clipboard state) · the `Convert ⏎ / Select again R / Cancel Esc` bar

<details>
<summary>Settings · the example cards · the first-run guide</summary>

<img src="docs/images/settings.png" width="520" alt="Settings window">

<img src="docs/images/settings-advanced.png" width="520" alt="Settings, advanced section with the behavior cards">

**Advanced ▸ Recognition behaviors** — every behavior carries a card: the input (a paper crop) on the left, what the model actually returned on the right. The card alternates every 2.6 s between `지금` (read with the behavior) and `빼면` (read without it).

<img src="docs/images/first-run.png" width="420" alt="First-run guide">

</details>

## Install

Download the zip from the [releases page](https://github.com/suho-han/latex-snip/releases/latest), unpack it and drop the quarantine flag.

    curl -L -o /tmp/LaTeXSnip.zip https://github.com/suho-han/latex-snip/releases/latest/download/LaTeXSnip-0.1.0.zip
    unzip /tmp/LaTeXSnip.zip -d /Applications
    xattr -dr com.apple.quarantine /Applications/LaTeXSnip.app && open /Applications/LaTeXSnip.app

Or with Homebrew: `brew install --cask suho-han/tap/latexsnip`

Other ways to install, plus how signing and permissions work, are in **[docs/install.en.md](docs/install.en.md)**.

## Using it

- Press **⌘⇧X** and the screen freezes. **Double-click** the formula and press Enter — the result is copied to the clipboard and shown in a preview.
- No need to wait for a conversion: keep capturing, they are read in order, and several in a row appear as a **list**. Click a formula to copy it.
- The `∫` menu holds capture · copy/preview the last result · recent conversions · check for updates · settings · quit.
- Pick the engine in Settings: **Apple Intelligence** (default) · **Pix2Text MFR 1.5** · **Codex 구독** (subscription) · **Custom API**. The first two recognise **on the machine**.
- ⚠️ With **Codex 구독** or **Custom API** the captured formula image may be sent outside your Mac. An external AI is called only when you pick one in Settings.
- When a result looks wrong, **Select again** in the preview retakes it on the same frozen screen.
- The repairs are always on — the example cards in Settings ▸ **Advanced** show what each one changes.

The menu, the settings, the engines and the behavior table are in **[docs/usage.en.md](docs/usage.en.md)**.

## Updates

Every 6 hours the app checks for a newer release itself, downloads it, verifies the signature, version and checksum, and swaps it in.
You can check right away from the menu ▸ **Check for updates**. Settings ▸ **Updates** shows the newest release's notes read-only, and the **GitHub repository** button next to them opens the repository page. The full rules are in **[docs/updates.en.md](docs/updates.en.md)**.

## When screen recording keeps being asked for

1. Settings ▸ **Advanced** ▸ **Reset permissions**
2. System Settings > Privacy & Security > Screen Recording: switch LaTeXSnip on
3. Menu ▸ **Restart** (the permission does not reach a running app immediately)

Why this happens is explained in **[docs/install.en.md](docs/install.en.md)**.

## Limits

- Formulas with two or more stacked accents, and nested fractions or scripts in large 18 pt text, can still come out wrong.
- With Apple Intelligence switched off the default engine cannot recognise anything (another engine can be picked in Settings).
- Requires macOS 14+. The screen-recording permission has to be granted by the user.

The measurements and the remaining failures are in **[docs/reference.en.md](docs/reference.en.md)**.

## Documentation

| document | contents |
|---|---|
| [docs/usage.en.md](docs/usage.en.md) | menu, settings, engines, behavior table |
| [docs/install.en.md](docs/install.en.md) | the four install paths, signing and permissions, first run |
| [docs/updates.en.md](docs/updates.en.md) | auto-update rules and releases |
| [docs/cli.en.md](docs/cli.en.md) | command-line options |
| [docs/development.en.md](docs/development.en.md) | file layout, development, regression gate |
| [docs/reference.en.md](docs/reference.en.md) | how recognition works, and the measurements |

## License

MIT — [LICENSE](LICENSE).
