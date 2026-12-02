# Checks the commits a push or pull request adds to this bucket, and the
# checked-out commit too: the repo's file list and file modes, the manifest's
# keys, its pinned values and its version, which must not be lower than the
# version in the commit's parent. On a push, the pushed head's version must
# also not be lower than the version main had before the push. tests.yml
# runs it with the event's commit SHAs in EVENT_NAME, PR_BASE_SHA,
# PR_HEAD_SHA, PUSH_BEFORE_SHA and PUSH_AFTER_SHA. The README shows how to
# run it locally.
#
# `scoop install brace@<version>` takes the manifest for an older version from
# this repo's git history, so every commit that reaches main must pass, not
# only the last one.

$ErrorActionPreference = 'Stop'

# Every comparison of names and values is ordinal. The -ceq and
# -ccontains operators compare by culture, which skips characters
# such as U+200C and U+00AD, so 'M<U+200C>IT' would pass as 'MIT'.
function Test-SameText($actual, [string]$expected) {
    return ($actual -is [string]) -and [string]::Equals($actual, $expected, [StringComparison]::Ordinal)
}
function Test-ListContains([string[]]$list, [string]$item) {
    return [Array]::IndexOf($list, $item) -ge 0
}

function Assert-CommitSha([string]$name, [string]$value) {
    if ($value -cnotmatch '^[0-9a-f]{40}\z') {
        throw "error: $name is '$value', expected a commit SHA of 40 lower-case hex digits"
    }
}
function Assert-CommitPresent([string]$commit) {
    $null = git rev-parse --verify --quiet "$commit^{commit}"
    if ($LASTEXITCODE -ne 0) {
        throw "error: commit $commit is not in the checkout, so the commits this event adds are unknown"
    }
}
# Base is $null when every commit reachable from Head is new.
function Get-EventRange {
    if (Test-SameText $env:EVENT_NAME 'pull_request') {
        Assert-CommitSha 'PR_BASE_SHA' $env:PR_BASE_SHA
        Assert-CommitSha 'PR_HEAD_SHA' $env:PR_HEAD_SHA
        return @{ Base = $env:PR_BASE_SHA; Head = $env:PR_HEAD_SHA }
    }
    if (Test-SameText $env:EVENT_NAME 'push') {
        Assert-CommitSha 'PUSH_AFTER_SHA' $env:PUSH_AFTER_SHA
        # A push that creates the branch has no before commit.
        if (-not $env:PUSH_BEFORE_SHA -or (Test-SameText $env:PUSH_BEFORE_SHA ('0' * 40))) {
            return @{ Base = $null; Head = $env:PUSH_AFTER_SHA }
        }
        Assert-CommitSha 'PUSH_BEFORE_SHA' $env:PUSH_BEFORE_SHA
        return @{ Base = $env:PUSH_BEFORE_SHA; Head = $env:PUSH_AFTER_SHA }
    }
    throw "error: EVENT_NAME is '$env:EVENT_NAME', expected push or pull_request"
}
function Get-NewCommit($range) {
    $revisions = @($range.Head)
    if ($range.Base) {
        Assert-CommitPresent $range.Base
        $revisions = @("$($range.Base)..$($range.Head)")
    }
    Assert-CommitPresent $range.Head
    $commits = @(git rev-list --reverse @revisions)
    if ($LASTEXITCODE -ne 0) {
        throw "error: git rev-list exited with $LASTEXITCODE; its output above says why"
    }
    $checkout = git rev-parse HEAD
    if ($LASTEXITCODE -ne 0) {
        throw "error: git rev-parse HEAD exited with $LASTEXITCODE; its output above says why"
    }
    if (-not (Test-ListContains $commits $checkout)) {
        $commits += $checkout
    }
    return $commits
}

# Scoop reads every brace.json under bucket/, at any depth, so a second
# copy could add install scripts that the manifest check never sees. On
# a case-insensitive file system, git pull can also write a file such
# as bucket/Brace.json over bucket/brace.json. So the list is fixed,
# and names must match exactly. Each file must be a plain one: a
# symlink checks out as a text file in CI but as a link for users with
# core.symlinks, and a gitlink checks out as an empty folder.
$filesBeforeScript = @('.gitattributes', '.github/workflows/tests.yml', 'LICENSE', 'README.md', 'bucket/brace.json')
$expectedFiles = $filesBeforeScript + '.github/scripts/check-commits.ps1'
$plainFileMode = '100644'
# The checks were inline in tests.yml up to the commit below, so it and the
# commits before it hold every expected file except this script. A push that
# creates the branch checks those commits again, so the shorter list applies
# to them and only them. Every later commit must hold the full list, and so
# must every commit if history is rewritten and the commit below is gone.
$lastCommitBeforeScript = 'f4a7d138fa13e8e037160e7b8fc1673cb858a75f'
function Get-ExpectedFiles([string]$commit) {
    $null = git rev-parse --verify --quiet "$lastCommitBeforeScript^{commit}"
    if ($LASTEXITCODE -ne 0) {
        return $expectedFiles
    }
    git merge-base --is-ancestor $commit $lastCommitBeforeScript
    switch ($LASTEXITCODE) {
        0 { return $filesBeforeScript }
        1 { return $expectedFiles }
    }
    throw "git merge-base exited with $LASTEXITCODE; its output above says why"
}
function Assert-CommitFiles([string]$commit) {
    $expected = Get-ExpectedFiles $commit
    $entries = @(git -c core.quotepath=off ls-tree -r --full-tree $commit)
    if ($LASTEXITCODE -ne 0) {
        throw "git ls-tree exited with $LASTEXITCODE; its output above says why"
    }
    $files = @()
    foreach ($entry in $entries) {
        # Each entry is '<mode> <type> <object>', a tab, then the path.
        $meta, $path = $entry -split "`t", 2
        $mode = ($meta -split ' ')[0]
        if (-not (Test-SameText $mode $plainFileMode)) {
            throw "$path has mode $mode, expected $plainFileMode, a plain file that is not executable"
        }
        $files += $path
    }
    $unexpected = @($files | Where-Object { -not (Test-ListContains $expected $_) })
    $missing = @($expected | Where-Object { -not (Test-ListContains $files $_) })
    if ($unexpected.Count -gt 0 -or $missing.Count -gt 0) {
        throw "unexpected files: [$($unexpected -join ', ')]; missing files: [$($missing -join ', ')]; this repo must hold exactly the files listed in .github/scripts/check-commits.ps1"
    }
}

# Every key the manifest may have, by the path of the object that holds
# it; '' is the top level. Scoop acts on keys this script never reads,
# such as other architectures and install scripts, so any key not listed
# here fails, and every key listed must exist. Names are compared
# case-sensitively: Scoop would act on `Version` as on `version`, but
# update_packages.py matches exact names and would not rewrite it.
$allowedKeys = [ordered]@{
    '' = @('version', 'description', 'homepage', 'license', 'architecture', 'bin', 'checkver', 'autoupdate')
    'architecture' = @('64bit')
    'architecture.64bit' = @('url', 'hash', 'extract_dir')
    'checkver' = @('github')
    'autoupdate' = @('architecture', 'hash')
    'autoupdate.architecture' = @('64bit')
    'autoupdate.architecture.64bit' = @('url', 'extract_dir')
    'autoupdate.hash' = @('url', 'regex')
}
function Assert-ManifestKeys($object, [string]$path) {
    if ($object -isnot [System.Management.Automation.PSCustomObject]) {
        $label = if ($path) { $path } else { 'bucket\brace.json' }
        throw "$label must be an object with the keys $($allowedKeys[$path] -join ', ')"
    }
    # Properties.Name on an empty object gives one $null, not an
    # empty list, which would show up as an unexpected key.
    $names = @($object.PSObject.Properties | ForEach-Object Name)
    foreach ($name in $names) {
        if (-not (Test-ListContains $allowedKeys[$path] $name)) {
            throw "unexpected key $(Join-KeyPath $path $name); bucket\brace.json may only have the keys listed in .github/scripts/check-commits.ps1"
        }
    }
    foreach ($name in $allowedKeys[$path]) {
        $child = Join-KeyPath $path $name
        if (-not (Test-ListContains $names $name)) {
            throw "bucket\brace.json has no $child; restore it from the last commit where this check passed"
        }
        $value = $object.$name
        if ($allowedKeys.Contains($child)) {
            Assert-ManifestKeys $value $child
        } elseif ($value -isnot [string]) {
            throw "$child must be a single string, not an array, boolean, number, object or null"
        }
    }
}
function Join-KeyPath([string]$path, [string]$name) {
    if ($path) { return "$path.$name" }
    return $name
}

# Fixed strings, not values read from the manifest, so a pull request
# that points the bucket at another host fails here unless it also edits
# this file. Single quotes keep $version and $baseurl literal; Scoop
# fills them in when it updates. The description is pinned too: Scoop
# prints it, so a free string could carry terminal escape codes.
$repo = 'https://github.com/KrzysztofDomanski/brace'
$official = [ordered]@{
    'description' = 'Command-line front end for CMake projects'
    'homepage' = $repo
    'license' = 'MIT'
    'bin' = 'bin\brace.exe'
    'checkver.github' = $repo
    'autoupdate.architecture.64bit.url' = $repo + '/releases/download/v$version/brace-$version-Windows-AMD64.zip'
    'autoupdate.architecture.64bit.extract_dir' = 'brace-$version-Windows-AMD64'
    'autoupdate.hash.url' = '$baseurl/SHA256SUMS'
    'autoupdate.hash.regex' = '$sha256\s+$basename'
}
# The same rule as VERSION_PATTERN in brace's release_assets.py. The
# version goes into the download URL and Scoop's install folder, where
# characters such as / or # would lead elsewhere. [0-9] because \d also
# matches non-ASCII digits.
$versionPattern = '^[0-9]+\.[0-9]+\.[0-9]+\z'
function Assert-ManifestValues($manifest) {
    $version = $manifest.version
    if ($version -cnotmatch $versionPattern) {
        throw "version is '$version', expected three numbers such as 0.1.0, as update_packages.py writes it"
    }
    foreach ($path in $official.Keys) {
        $actual = $manifest
        foreach ($name in $path -split '\.') {
            $actual = $actual.$name
        }
        if (-not (Test-SameText $actual $official[$path])) {
            throw "$path is '$actual', expected '$($official[$path])'"
        }
    }
    $release = $manifest.architecture.'64bit'
    # Derive the expected values from the autoupdate templates, so the
    # concrete fields and the templates cannot drift apart.
    $template = $manifest.autoupdate.architecture.'64bit'
    $expectedUrl = $template.url.Replace('$version', $version)
    $expectedDir = $template.extract_dir.Replace('$version', $version)
    if (-not (Test-SameText $release.url $expectedUrl)) {
        throw "architecture.64bit.url is '$($release.url)', expected '$expectedUrl'"
    }
    if ($release.hash -cnotmatch '^[0-9a-f]{64}\z') {
        throw "architecture.64bit.hash is '$($release.hash)'; copy the 64 hex digits for the zip from the release's SHA256SUMS"
    }
    if (-not (Test-SameText $release.extract_dir $expectedDir)) {
        throw "architecture.64bit.extract_dir is '$($release.extract_dir)', expected '$expectedDir'"
    }
}
# A manifest for an older release passes every other check, and
# `scoop update` installs whatever version main names, so a pull request
# could move users back to a release with a known bug while the version
# line is the only change a reviewer sees. So each commit's version must
# be at least its first parent's. For GitHub's merge of a pull request,
# the first parent is the base branch. A push of several commits, or a
# merge whose first parent is old, could still end lower than main was,
# so on a push the pushed head's version must also be at least the one
# in the commit main pointed to before the push; see
# Assert-PushNotDowngraded. Old versions stay installable on purpose
# through `scoop install brace@<version>`, which reads the history. Only
# a commit with no parent, a push that creates the branch, or a compared
# commit with no manifest, has nothing to compare with; any other failure
# to read a previous version fails the check. A deliberate downgrade
# means editing this rule in the same pull request, where a reviewer
# sees it.
function Assert-NotDowngraded([string]$commit, [string]$version) {
    $parent = Get-FirstParent $commit
    if ($parent) {
        Assert-NotLowerThan $version $parent 'the parent commit'
    }
}
# Throws if $version is lower than the manifest's version in $commit,
# which $label names in messages. Passes if that commit has no manifest.
function Assert-NotLowerThan([string]$version, [string]$commit, [string]$label) {
    $listed = git ls-tree --name-only $commit -- 'bucket/brace.json'
    if ($LASTEXITCODE -ne 0) {
        throw "git ls-tree exited with $LASTEXITCODE; its output above says why"
    }
    if (-not $listed) {
        return
    }
    $previous = Get-ManifestVersion $commit
    if ($previous -cnotmatch $versionPattern) {
        throw "cannot read the version of bucket\brace.json in $label $commit, so it cannot be compared with $version"
    }
    if ((Compare-ReleaseVersion $version $previous) -lt 0) {
        throw "version goes from $previous in $label $commit back to $version; it must be $previous or newer"
    }
}
# The range's base is the commit main pointed to before the push, which
# Get-NewCommit has already found in the checkout. It is $null for a
# push that creates the branch, which leaves only the per-commit rule.
function Assert-PushNotDowngraded($range) {
    if (-not (Test-SameText $env:EVENT_NAME 'push') -or -not $range.Base) {
        return
    }
    try {
        $version = Get-ManifestVersion $range.Head
        if ($version -cnotmatch $versionPattern) {
            throw "cannot read the version of bucket\brace.json, so it cannot be compared with main before this push"
        }
        Assert-NotLowerThan $version $range.Base 'main before this push, commit'
    } catch {
        throw "error: commit $($range.Head): $($_.Exception.Message)"
    }
    Write-Host "commit $($range.Head) is not lower than main before this push, commit $($range.Base)"
}
# The commit object is read directly, not through git rev-list, because a
# shallow clone hides the parents of its oldest commit. Only the header, up
# to the first empty line, counts, so a 'parent' line in the message does not.
function Get-FirstParent([string]$commit) {
    $lines = @(git cat-file commit $commit)
    if ($LASTEXITCODE -ne 0) {
        throw "git cat-file exited with $LASTEXITCODE; its output above says why"
    }
    foreach ($line in $lines) {
        if ($line -ceq '') {
            return $null
        }
        if ($line -cmatch '^parent ([0-9a-f]{40})\z') {
            $parent = $Matches[1]
            $null = git rev-parse --verify --quiet "$parent^{commit}"
            if ($LASTEXITCODE -ne 0) {
                throw "the parent commit $parent is not in the checkout, so the version cannot be compared with it; fetch the full history"
            }
            return $parent
        }
    }
    return $null
}
# Returns $null when the manifest is not JSON, so the caller's version
# check fails with its own message.
function Get-ManifestVersion([string]$commit) {
    $text = @(git show "${commit}:bucket/brace.json") -join "`n"
    if ($LASTEXITCODE -ne 0) {
        throw "git show exited with $LASTEXITCODE; its output above says why"
    }
    try {
        return ($text | ConvertFrom-Json).version
    } catch {
        return $null
    }
}
# Compares two release versions part by part as numbers, so 0.10.0 is
# newer than 0.9.0, and returns a number below, at or above zero.
# Comparing by length once leading zeros are dropped, then ordinally,
# stays exact for numbers of any size.
function Compare-ReleaseVersion([string]$left, [string]$right) {
    $leftParts = $left.Split('.')
    $rightParts = $right.Split('.')
    for ($i = 0; $i -lt 3; $i++) {
        $a = $leftParts[$i].TrimStart('0')
        $b = $rightParts[$i].TrimStart('0')
        if ($a.Length -ne $b.Length) {
            return $a.Length - $b.Length
        }
        $order = [string]::CompareOrdinal($a, $b)
        if ($order -ne 0) {
            return $order
        }
    }
    return 0
}

# A scratch worktree applies .gitattributes the way a user's clone
# does, so the manifest is read as Scoop would read it. Removing the
# worktree also fails if the checkout left files that differ from
# the commit. RUNNER_TEMP is set only on GitHub's runners.
$tempFolder = if ($env:RUNNER_TEMP) { $env:RUNNER_TEMP } else { [IO.Path]::GetTempPath() }
$scratchFolder = Join-Path $tempFolder 'scoop-brace-check-commits'
function Assert-CommitManifest([string]$commit) {
    $worktree = Join-Path $scratchFolder $commit
    git worktree add --quiet --detach $worktree $commit
    if ($LASTEXITCODE -ne 0) {
        throw "git worktree add exited with $LASTEXITCODE; its output above says why"
    }
    try {
        $manifest = Get-Content -LiteralPath (Join-Path $worktree 'bucket\brace.json') -Raw | ConvertFrom-Json
        Assert-ManifestKeys $manifest ''
        Assert-ManifestValues $manifest
        Assert-NotDowngraded $commit $manifest.version
    } finally {
        git worktree remove $worktree
    }
    if ($LASTEXITCODE -ne 0) {
        throw "git worktree remove exited with $LASTEXITCODE; its output above says why"
    }
}
# A run that was interrupted leaves its worktree folder, and git's record
# of it, behind, and git worktree add then refuses the same path. The
# scratch folder belongs to this script alone, so deleting it is safe, and
# git worktree prune then drops the records of worktrees whose folders are
# gone. Running this before and after the checks keeps both clean.
function Clear-ScratchFolder {
    if (Test-Path -LiteralPath $scratchFolder) {
        Remove-Item -LiteralPath $scratchFolder -Recurse -Force
    }
    git worktree prune
    if ($LASTEXITCODE -ne 0) {
        throw "git worktree prune exited with $LASTEXITCODE; its output above says why"
    }
}

Clear-ScratchFolder
try {
    $range = Get-EventRange
    foreach ($commit in Get-NewCommit $range) {
        try {
            Assert-CommitFiles $commit
            Assert-CommitManifest $commit
        } catch {
            throw "error: commit ${commit}: $($_.Exception.Message)"
        }
        Write-Host "commit $commit passes"
    }
    Assert-PushNotDowngraded $range
} finally {
    Clear-ScratchFolder
}
