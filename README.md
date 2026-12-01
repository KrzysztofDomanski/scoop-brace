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

On every push to `main` and every pull request, `.github/workflows/tests.yml` checks each commit the push or pull request adds, and the merge result of a pull request. For each one it first checks that the repo holds exactly the files the workflow lists, each a plain file with mode 100644, because Scoop reads any `brace.json` under `bucket/`, at any depth. It then checks the manifest's keys and its version, description, URL, hash, `extract_dir`, license and `bin` values. The workflow lists every key the manifest may have, and any other key fails the check, as does a version that is not three numbers such as `0.1.0`. It also checks that `homepage`, `checkver` and the `autoupdate` URLs point at the brace repo and its releases, so a pull request that sends installs to another host fails CI unless it also edits the workflow, which shows up in review. Last, on the pushed commit or the pull request's merge result, it installs Scoop, installs brace from `bucket/brace.json` and checks that `brace --version` prints the manifest's version.

## Merging pull requests

Merge pull requests with "Squash and merge", or rebase them into one commit yourself. `scoop install brace@<version>` takes the manifest for an older version from this repo's git history, so every commit on `main` is a manifest someone can install. CI checks each of those commits, but reviewers read the net diff of a pull request, not each commit in it, and one squashed commit is exactly what was reviewed.

## License

MIT, the same as brace. See [LICENSE](LICENSE).
