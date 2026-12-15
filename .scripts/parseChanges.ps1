#Requires -Version 5.1
<#
.SYNOPSIS
    Extracts the release notes of one version from CHANGELOG.md.

.PARAMETER Version
    Version with or without leading 'v' (1.1.0 or v1.1.0).

.PARAMETER OutputFile
    Writes the release notes (markdown) to this file. Without it they are returned.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [string]$Version,

    [string]$ChangelogFile,

    [string]$OutputFile
)

Set-StrictMode -Version 3.0
$ErrorActionPreference = 'Stop'

# Windows PowerShell 5.1 does not provide $PSScriptRoot in parameter defaults.
if (-not $ChangelogFile) { $ChangelogFile = Join-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -ChildPath 'CHANGELOG.md' }

$plainVersion = $Version.TrimStart('v')
$content = Get-Content -LiteralPath $ChangelogFile -Raw
$pattern = '(?ms)^###\s+v' + [regex]::Escape($plainVersion) + '\s*$(?<body>.*?)(?=^###?\s|\z)'
$match = [regex]::Match($content, $pattern)
if (-not $match.Success) {
    throw "No section '### v$plainVersion' found in '$ChangelogFile'."
}
$changes = $match.Groups['body'].Value.Trim()

$notes = "# Release of v$plainVersion`n`n## Changes`n`n$changes`n"
if ($OutputFile) {
    $directory = Split-Path -Path $OutputFile -Parent
    if ($directory -and -not (Test-Path -LiteralPath $directory)) {
        New-Item -ItemType Directory -Path $directory -Force | Out-Null
    }
    Set-Content -LiteralPath $OutputFile -Value $notes -Encoding UTF8
}
else {
    $notes
}
