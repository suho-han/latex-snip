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
- Publishing: `./scripts/release.sh auto` on the Mac uploads a draft, and it **goes public only after someone approves it** in GitHub Actions. Commits after a release make checkout builds development builds.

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

### When to ship

- Everyday work collects on `dev`. `main` moves only from `dev`, and only once there is something worth shipping (the `main-gate` check).
- **Third number** (0.1.0 → 0.1.1): small features and fixes, or a change that has to go out. It needs at least one `feat`, `fix`, `perf` or breaking commit; docs and cleanup alone never bump it.
- **Second number** (0.1.x → 0.2.0): important feature changes only. It never moves automatically, so type the version yourself.

### Making a release

    ./scripts/next-version.sh             # preview the next version
    ./scripts/release.sh auto --dry-run   # see what it would do
    ./scripts/release.sh auto             # build+sign → zip → draft → approval request
    ./scripts/release.sh 0.2.0            # when the second number moves

1. The signing certificate lives only on the Mac, so the build runs there from `main`. The script stops at a `release/v<version>` branch and a **draft release**.
2. Open the run under GitHub ▸ Actions ▸ **release**, read the summary and press **Review deployments ▸ Approve and deploy**.
3. The workflow then moves `main` to the version commit, tags it and publishes the draft. Afterwards run `git pull` on the Mac and merge `main` back into `dev` so it gets the version commit.

Until the approval `main`, the tag and the public release stay as they were, so no installed copy sees the new build. A rejected run leaves only the draft and the `release/v<version>` branch; running the script again with the same version replaces both.

**One-time setup:** create Settings ▸ Environments ▸ `release` and add yourself under **Required reviewers**. Leave **Prevent self-review** off (with a single maintainer nobody could approve otherwise). Without a reviewer both the script and the workflow refuse to run.

A release exists only when three things agree: **① a commit with the bumped version ② a `v<version>` tag on that commit ③ a `LaTeXSnip-<version>.zip` asset**. The Homebrew cask points at the same zip, so only `version`/`sha256` in `packaging/latexsnip.rb.template` need updating.

### Re-publishing under the same number

To replace a bad build without bumping, pass the current version (for example `./scripts/release.sh 0.1.0`). It needs the same approval, which then deletes the existing release and tag and puts the new build in their place. An installed copy treats the same version as "a new build" when the asset checksum (or the build time) differs, and updates itself.

A checkout build whose HEAD is not on the release tag is a development build and is never auto-updated. To make it a release build, hand the tag to the build: `LATEXSNIP_RELEASE_TAG=v0.1.0 ./scripts/build-app.sh`.
