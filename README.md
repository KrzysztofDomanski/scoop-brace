# scoop-brace

[Scoop](https://scoop.sh) bucket for [brace](https://github.com/KrzysztofDomanski/brace), a command-line front end for CMake projects.

## Use

```powershell
scoop bucket add brace https://github.com/KrzysztofDomanski/scoop-brace
scoop install brace
scoop update; scoop update brace    # latest manifest, then that version
scoop uninstall brace; scoop bucket rm brace
```

Scoop checks the zip against the hash in `bucket/brace.json` and adds `brace` to `PATH` through its shims. Check with `brace --version`. Older versions: `scoop install brace@<version>`.

Supports Windows x64; Windows on ARM64 runs it under emulation. For Linux and macOS, see the [brace README](https://github.com/KrzysztofDomanski/brace#install).

## Updating the manifest

After a brace release, from a brace clone with this bucket cloned next to it:

```sh
python scripts/update_packages.py --version X.Y.Z --bucket ../scoop-brace
```

It rewrites only the version, URL, hash and `extract_dir` from the release's `SHA256SUMS` and runs no git. Review, commit and push by hand.

Scoop's own updater also works, through the manifest's `checkver` and `autoupdate` entries, but rewrites the file with 4-space indent (this repo uses 2), so every line changes:

```powershell
& "$(scoop prefix scoop)\bin\checkver.ps1" -App brace -Dir .\bucket -Update
```

## CI

On pushes to `main` and pull requests, `.github/workflows/tests.yml` runs `.github/scripts/check-commits.ps1` on every new commit and on a pull request's merge result. Each fails unless:

- the repo holds exactly the listed files, each a plain file with mode 100644 (Scoop reads any `brace.json` under `bucket/`, at any depth);
- the manifest has only the listed keys, the expected version, description, URL, hash, `extract_dir`, license and `bin`, and a version of three numbers (`X.Y.Z`);
- `homepage`, `checkver` and the `autoupdate` URLs point at the brace repo and its releases;
- the version is at least the parent commit's (the base branch, for a merge result), and on a push the pushed head's version is also at least the one `main` had before the push, so a multi-commit push or a merge cannot end lower; versions are compared part by part as numbers, because `scoop update` installs whatever `main` names.

It then installs brace with Scoop and checks that `brace --version` prints the manifest's version. Pull requests can edit the script and workflow too, so read every `.github/` change in full.

Locally, before pushing:

```powershell
$env:EVENT_NAME = 'push'
$env:PUSH_BEFORE_SHA = git rev-parse origin/main
$env:PUSH_AFTER_SHA = git rev-parse HEAD
powershell -NoProfile -ExecutionPolicy Bypass -File .\.github\scripts\check-commits.ps1
```

It checks each commit after `origin/main` through `HEAD`, prints `commit <sha> passes`, and stops at the first failure. It works in `scoop-brace-check-commits` in your temp folder, cleared before and after. `PUSH_BEFORE_SHA = ''` checks all history; for a pull request, set `EVENT_NAME` to `pull_request` and `PR_BASE_SHA` and `PR_HEAD_SHA`.

## Merging

Use "Squash and merge", or rebase to one commit. `scoop install brace@<version>` installs from any commit on `main`, so each should be exactly what reviewers read.

## If a push to `main` fails the check

`scoop update` ships it at once, and a revert would leave it installable from history, so remove it:

1. `git push --force origin <sha>:main` with the last passing commit. CI on that push fails with "commit ... is not in the checkout"; that is expected, and the next push is checked normally.
2. Ask users who ran `scoop update` since then to run `scoop bucket rm brace` and `scoop bucket add brace https://github.com/KrzysztofDomanski/scoop-brace`, and, if they installed or updated brace meanwhile, `scoop uninstall brace` and `scoop install brace`.

## GitHub settings

Apply by hand when the repo is published:

- **Ruleset on `main`** (Settings, Rules, Rulesets): restrict deletions; block force pushes, owner-only bypass (for the cleanup above); require a pull request (owner may bypass for `update_packages.py` pushes); require the `manifest` check with "Require branches to be up to date before merging"; require linear history.
- **Pull requests** (Settings, General): squash merging only; turn on "Always suggest updating pull request branches" and "Automatically delete head branches".
- **Actions** (Settings, Actions, General): "Require approval for all external contributors"; workflow permissions "Read repository contents and packages permissions"; "Allow GitHub Actions to create and approve pull requests" off; if offered, require actions pinned to a full-length commit SHA.
- **Security:** private vulnerability reporting on.

## License

MIT, like brace; see [LICENSE](LICENSE).
