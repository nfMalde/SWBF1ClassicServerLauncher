#Requires -Version 5.1
<#
.SYNOPSIS
    Builds the release package SWBF1ClassicServerLauncher_<version>.zip.

.DESCRIPTION
    The zip contains one folder with everything from src plus README, CHANGELOG and LICENSE.
    Returns the path of the zip; in GitHub Actions it is also written to $GITHUB_OUTPUT as 'zip'.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [ValidatePattern('^\d+\.\d+\.\d+(-[0-9A-Za-z.-]+)?$')]
    [string]$Version,

    [string]$OutputFolder = '.\release'
)

Set-StrictMode -Version 3.0
$ErrorActionPreference = 'Stop'

$repoRoot = Split-Path -Path $PSScriptRoot -Parent
$OutputFolder = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputFolder)
$packageName = "SWBF1ClassicServerLauncher_$Version"
$stagingFolder = Join-Path -Path $OutputFolder -ChildPath $packageName
$zipPath = Join-Path -Path $OutputFolder -ChildPath "$packageName.zip"

if (Test-Path -LiteralPath $stagingFolder) { Remove-Item -LiteralPath $stagingFolder -Recurse -Force }
New-Item -ItemType Directory -Path $stagingFolder -Force | Out-Null

Copy-Item -Path (Join-Path -Path $repoRoot -ChildPath 'src\*') -Destination $stagingFolder -Recurse -Force
foreach ($file in 'README.md', 'CHANGELOG.md', 'LICENSE') {
    Copy-Item -LiteralPath (Join-Path -Path $repoRoot -ChildPath $file) -Destination $stagingFolder -Force
}

foreach ($required in 'launcher.ps1', 'SWBFLauncher.psm1', 'installOrUpdate.ps1', 'launcher.config.json', 'server.config', 'maps.config') {
    if (-not (Test-Path -LiteralPath (Join-Path -Path $stagingFolder -ChildPath $required))) {
        throw "Release package is missing '$required'."
    }
}

Compress-Archive -Path $stagingFolder -DestinationPath $zipPath -Force

if ($env:GITHUB_OUTPUT) {
    Add-Content -LiteralPath $env:GITHUB_OUTPUT -Value "zip=$zipPath"
}
$zipPath
