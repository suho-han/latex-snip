# Repository rules

## Commits

Use Conventional Commits (`feat: …`, `fix(scope): …`, `docs: …`). `scripts/next-version.sh` reads them, so a wrong type changes whether a release can happen.

## Branches

- Work lands on `dev`. `main` moves only from `dev`, and only when there is a shippable batch: at least one `feat`, `fix`, `perf` or breaking change. `main-gate` checks this on pull requests.
- Merge `dev` into `main` with a merge commit, not a squash, so `dev` commits are not counted twice.

## Versions

- Third number (0.1.0 → 0.1.1): minor changes, or a change that has to go out. Docs, chores and refactors alone never bump it.
- Second number (0.1.x → 0.2.0): important feature changes only. No script does this; a maintainer decides and types the version.
- Never edit version strings by hand. `scripts/release.sh` moves them together.

## Releases

A production release needs a click on GitHub. `scripts/release.sh` uploads a draft, and the `release` workflow publishes it only after a reviewer of the `release` environment approves. Do not publish with `gh release create`, push `v*` tags, or remove the environment from the workflow. Agents do not start or approve releases unless the maintainer asks. Details: `docs/updates.md`.
