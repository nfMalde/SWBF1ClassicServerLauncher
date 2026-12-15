#Requires -Version 5.1
<#
.SYNOPSIS
    Determines the release version from the first '### vX.Y.Z' heading in CHANGELOG.md.

.DESCRIPTION
    Outputs an object with Version and TagExists. In GitHub Actions the values are also
    written to $GITHUB_OUTPUT as 'version' and 'exists' (true/false), so the release job
    can skip versions that were already released.
#>
[CmdletBinding()]
param(
    [string]$ChangelogFile
)

Set-StrictMode -Version 3.0
$ErrorActionPreference = 'Stop'

# Windows PowerShell 5.1 does not provide $PSScriptRoot in parameter defaults.
if (-not $ChangelogFile) { $ChangelogFile = Join-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -ChildPath 'CHANGELOG.md' }

$content = Get-Content -LiteralPath $ChangelogFile -Raw
$match = [regex]::Match($content, '(?m)^###\s+v(?<version>\d+\.\d+\.\d+)\s*$')
if (-not $match.Success) {
    throw "No version heading ('### vX.Y.Z') found in '$ChangelogFile'."
}
$version = $match.Groups['version'].Value
$tagExists = -not [string]::IsNullOrWhiteSpace((git tag --list "v$version" | Out-String))

if ($env:GITHUB_OUTPUT) {
    Add-Content -LiteralPath $env:GITHUB_OUTPUT -Value "version=$version"
    Add-Content -LiteralPath $env:GITHUB_OUTPUT -Value "exists=$($tagExists.ToString().ToLowerInvariant())"
}

[pscustomobject]@{
    Version   = $version
    TagExists = $tagExists
}
