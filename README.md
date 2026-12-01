# scoop-brace

The [Scoop](https://scoop.sh) bucket for [brace](https://github.com/KrzysztofDomanski/brace), a Cargo-style command-line front end for CMake projects.

## Install

```powershell
scoop bucket add brace https://github.com/KrzysztofDomanski/scoop-brace
scoop install brace
```

Scoop downloads the Windows zip from the brace release, checks it against the SHA-256 hash in `bucket/brace.json` and puts `brace` on your `PATH` through its shims. Run `brace --version` to check the install.

## Update

```powershell
scoop update
scoop update brace
```

The first command pulls the latest manifest from this bucket; the second installs the version it names.

## Uninstall

```powershell
scoop uninstall brace
scoop bucket rm brace
```

## Supported platforms

Windows x64. Windows on ARM64 gets the same x64 build, which runs under emulation. For Linux and macOS, see the install options in the [brace README](https://github.com/KrzysztofDomanski/brace#install).

## How the manifest is updated

Each brace release publishes the zip and a `SHA256SUMS` file. After a release, `scripts/update_packages.py` in the brace repo rewrites the version, URL, hash and `extract_dir` in `bucket/brace.json` from that `SHA256SUMS`. Run it from the root of a brace clone, with this bucket cloned next to it:

```sh
python scripts/update_packages.py --version X.Y.Z --bucket ../scoop-brace
```

It changes nothing else in the file and never runs git. The change is then reviewed, committed and pushed here by hand.

The manifest also has `checkver` and `autoupdate` entries, so Scoop's `checkver.ps1` can make the same update, taking the hash from the release's `SHA256SUMS`. From the root of this repo:

```powershell
& "$(scoop prefix scoop)\bin\checkver.ps1" -App brace -Dir .\bucket -Update
```

Scoop rewrites the whole file with 4-space indent, so the diff also shows whitespace changes on every line. This repo keeps 2-space indent, which is why `update_packages.py` is the main route.

## What CI checks

On every push to `main` and every pull request, `.github/workflows/tests.yml` runs `.github/scripts/check-commits.ps1` on each commit the push or pull request adds, and on the merge result of a pull request. For each one it first checks that the repo holds exactly the files the script lists, each a plain file with mode 100644, because Scoop reads any `brace.json` under `bucket/`, at any depth.

It then checks the manifest's keys and its version, description, URL, hash, `extract_dir`, license and `bin` values. The script lists every key the manifest may have, and any other key fails the check, as does a version that is not three numbers such as `0.1.0`. It also checks that `homepage`, `checkver` and the `autoupdate` URLs point at the brace repo and its releases, so a pull request that sends installs to another host fails CI unless it also edits the script, which shows up in review. A pull request can also edit the script or the workflow, so read every change under `.github/` in full.

The version must be the same as or newer than the one in the commit's parent, with each part compared as a number, because `scoop update` installs whatever version `main` names. For a pull request's merge result, that parent is the base branch. Older versions stay installable on purpose with `scoop install brace@<version>`.

Last, on the pushed commit or the pull request's merge result, the workflow installs Scoop, installs brace from `bucket/brace.json` and checks that `brace --version` prints the manifest's version.

To run the commit checks before you push, run this in PowerShell from the root of this repo:

```powershell
$env:EVENT_NAME = 'push'
$env:PUSH_BEFORE_SHA = git rev-parse origin/main
$env:PUSH_AFTER_SHA = git rev-parse HEAD
powershell -NoProfile -ExecutionPolicy Bypass -File .\.github\scripts\check-commits.ps1
```

It checks each commit after `origin/main` up to `HEAD`, prints `commit <sha> passes` for each, and stops at the first commit that fails, with the reason. It reads each commit in a scratch worktree under the `scoop-brace-check-commits` folder in your temp folder, and deletes that folder before and after the run, so an interrupted run leaves nothing that stops the next one. Set `PUSH_BEFORE_SHA` to `''` to check the whole history. To check a pull request's commits, set `EVENT_NAME` to `pull_request` and `PR_BASE_SHA` and `PR_HEAD_SHA` to its base and head commits. The current `HEAD` is always checked too.

## Merging pull requests

Merge pull requests with "Squash and merge", or rebase them into one commit yourself. `scoop install brace@<version>` takes the manifest for an older version from this repo's git history, so every commit on `main` is a manifest someone can install. CI checks each of those commits, but reviewers read the net diff of a pull request, not each commit in it, and one squashed commit is exactly what was reviewed.

## If a push to `main` fails the check

A manifest on `main` reaches users as soon as `scoop update` pulls it, and a revert would leave it in the history, where `scoop install brace@<version>` can still find it. So take it out of the history:

1. Force-push `main` back to the last commit that passed, for example `git push --force origin <sha>:main`. CI on this push shows red: GitHub doesn't fetch the commit the push replaced, so the check stops with "commit ... is not in the checkout". That is expected, and the next push to `main` is checked as usual.
2. Tell users who ran `scoop update` since the failed push to remove and re-add the bucket, because their clone still holds the removed commit:

   ```powershell
   scoop bucket rm brace
   scoop bucket add brace https://github.com/KrzysztofDomanski/scoop-brace
   ```

   If they installed or updated brace in that time, they should also run `scoop uninstall brace` and `scoop install brace`.

## GitHub settings

Apply these when the repo is published:

- A ruleset on `main` (Settings, Rules, Rulesets) that:
  - restricts deletions and blocks force pushes, with only the owner on the bypass list, for the cleanup above;
  - requires a pull request before merging (the owner may bypass this to push a manifest update from `update_packages.py` straight to `main`);
  - requires the `manifest` status check to pass, with "Require branches to be up to date before merging" on;
  - requires linear history.
- Under Settings, General, pull requests: allow squash merging only, and turn on "Always suggest updating pull request branches" and "Automatically delete head branches", so `main` stays the only branch.
- Under Settings, Actions, General: require approval to run workflows from all outside contributors, set workflow permissions to "Read repository contents and packages permissions", and leave "Allow GitHub Actions to create and approve pull requests" off. If GitHub offers the option, require actions to be pinned to a full commit SHA.
- Under Settings, Security: turn on private vulnerability reporting, so problems are reported privately and not in a public issue.

## License

MIT, the same as brace. See [LICENSE](LICENSE).
