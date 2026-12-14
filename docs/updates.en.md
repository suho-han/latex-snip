# LaTeXSnip — updates and releases

The five states, the check/apply rules, and how to re-publish under the same version.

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

The full rules (CDN cache, fallback, swap confirmation) are in "Releases and auto-update — the full rules" below.

## Releases and auto-update — the full rules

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
- **Release notes are read-only.** Settings ▸ **Updates** shows the newest release's notes exactly as the release published them (the `body` of `releases/latest`, or `<content>` from the Atom feed) — they can be selected and copied, never edited inside the app. The **GitHub repository** button in the same card opens the repository page, whose address comes from the feed (a fork build links to its own repository). Advanced ▸ **Release feed** is a fixed value for the same reason — to try another feed run `LaTeXSnip --release-feed <url>`.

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
