# LaTeXSnip — install, signing and permissions

One-line install lives in the [README](../README.en.md#install). This document covers the four install paths, why signing and the screen-recording permission behave the way they do, and first run / timeouts / cask verification.

## The four install paths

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

## Why it runs without notarization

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
