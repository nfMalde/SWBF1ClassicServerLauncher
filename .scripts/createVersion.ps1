#Requires -Version 5.1
<#
.SYNOPSIS
    Computes the version of a release and checks that it can be released.

.DESCRIPTION
    Without -Version the highest existing release tag (vX.Y.Z, prereleases ignored) is
    bumped by -Bump. With -Prerelease a suffix '-beta.<run number>' is appended. An
    explicit -Version is used as it is (include a prerelease suffix yourself).

    The release is refused if
      - the version is no valid SemVer,
      - the tag already exists, or
      - CHANGELOG.md has no '### vX.Y.Z' section for the version (a prerelease uses the
        section of its base version, e.g. 2.1.0 for 2.1.0-beta.12).

    Outputs an object with Version, Tag, Prerelease, NotesVersion and LatestRelease. In
    GitHub Actions the values are also written to $GITHUB_OUTPUT (version, tag,
    prerelease, notes_version).

.EXAMPLE
    ./.scripts/createVersion.ps1 -Bump minor

.EXAMPLE
    ./.scripts/createVersion.ps1 -Version 2.0.0
#>
[CmdletBinding()]
param(
    [ValidateSet('patch', 'minor', 'major')]
    [string]$Bump = 'patch',

    [string]$Version,

    [switch]$Prerelease,

    [string]$ChangelogFile,

    # Existing tags; read from git when not given (used by the tests).
    [string[]]$ExistingTags,

    [string]$RunNumber
)

Set-StrictMode -Version 3.0
$ErrorActionPreference = 'Stop'

$semVerPattern = '^(?<core>\d+\.\d+\.\d+)(?<suffix>-[0-9A-Za-z.-]+)?$'

# Windows PowerShell 5.1 does not provide $PSScriptRoot in parameter defaults.
if (-not $ChangelogFile) { $ChangelogFile = Join-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -ChildPath 'CHANGELOG.md' }
if (-not $PSBoundParameters.ContainsKey('ExistingTags')) { $ExistingTags = @(git tag --list 'v*') }
if (-not $RunNumber) { $RunNumber = if ($env:GITHUB_RUN_NUMBER) { $env:GITHUB_RUN_NUMBER } else { '0' } }
$ExistingTags = @($ExistingTags | Where-Object { $_ })

$releaseVersions = @(
    $ExistingTags |
        ForEach-Object { $_.Trim() -replace '^v', '' } |
        Where-Object { $_ -match '^\d+\.\d+\.\d+$' } |
        ForEach-Object { [version]$_ } |
        Sort-Object
)
$latest = if ($releaseVersions.Count -gt 0) { $releaseVersions[-1] } else { [version]'0.0.0' }

if ($Version) {
    $Version = $Version.Trim() -replace '^v', ''
    if ($Version -notmatch $semVerPattern) {
        throw "Version '$Version' is not a valid SemVer (expected e.g. 2.1.0 or 2.1.0-beta.1)."
    }
}
else {
    $major = $latest.Major; $minor = $latest.Minor; $patch = $latest.Build
    switch ($Bump) {
        'major' { $major++; $minor = 0; $patch = 0 }
        'minor' { $minor++; $patch = 0 }
        'patch' { $patch++ }
    }
    $Version = "$major.$minor.$patch"
    if ($Prerelease) { $Version = "$Version-beta.$RunNumber" }
}

$parsed = [regex]::Match($Version, $semVerPattern)
$notesVersion = $parsed.Groups['core'].Value
$isPrerelease = $parsed.Groups['suffix'].Success
$tag = "v$Version"

if ($ExistingTags -contains $tag) {
    throw "Tag $tag already exists. Pick a different version or bump."
}

$changelog = Get-Content -LiteralPath $ChangelogFile -Raw
if ($changelog -notmatch ('(?m)^###\s+v' + [regex]::Escape($notesVersion) + '\s*$')) {
    throw "CHANGELOG.md has no section '### v$notesVersion'. Every release must document its version: add the section, commit and run again."
}

if ($env:GITHUB_OUTPUT) {
    Add-Content -LiteralPath $env:GITHUB_OUTPUT -Value "version=$Version"
    Add-Content -LiteralPath $env:GITHUB_OUTPUT -Value "tag=$tag"
    Add-Content -LiteralPath $env:GITHUB_OUTPUT -Value "prerelease=$($isPrerelease.ToString().ToLowerInvariant())"
    Add-Content -LiteralPath $env:GITHUB_OUTPUT -Value "notes_version=$notesVersion"
}

[pscustomobject]@{
    Version       = $Version
    Tag           = $tag
    Prerelease    = $isPrerelease
    NotesVersion  = $notesVersion
    LatestRelease = $latest.ToString()
}
