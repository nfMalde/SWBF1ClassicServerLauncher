<#
.SYNOPSIS
    Runs the Pester test suite.

.DESCRIPTION
    Installs Pester 5.5+ for the current user if it is missing, runs all tests in the
    'tests' folder and exits with 1 if a test failed. Works in Windows PowerShell 5.1
    and PowerShell 7; the CI workflow runs it in both.

.PARAMETER ResultFile
    Optional path of a JUnit XML result file.

.EXAMPLE
    ./.scripts/invokeTests.ps1

.EXAMPLE
    powershell.exe -NoProfile -File ./.scripts/invokeTests.ps1 -ResultFile test-results.xml
#>
[CmdletBinding()]
param(
    [string]$ResultFile
)

$ErrorActionPreference = 'Stop'
$minimumPesterVersion = [version]'5.5.0'
$repositoryRoot = Split-Path -Parent $PSScriptRoot

$pester = Get-Module -ListAvailable -Name Pester | Where-Object { $_.Version -ge $minimumPesterVersion }
if (-not $pester) {
    Write-Output "Installing Pester $minimumPesterVersion or newer for the current user."
    if ($PSVersionTable.PSEdition -eq 'Desktop') {
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        Install-PackageProvider -Name NuGet -MinimumVersion 2.8.5.201 -Scope CurrentUser -Force | Out-Null
    }
    Install-Module -Name Pester -MinimumVersion $minimumPesterVersion -Scope CurrentUser -Repository PSGallery -Force -SkipPublisherCheck
}

Import-Module Pester -MinimumVersion $minimumPesterVersion
Write-Output "PowerShell $($PSVersionTable.PSVersion) ($($PSVersionTable.PSEdition)), Pester $((Get-Module Pester).Version)"

$config = New-PesterConfiguration
$config.Run.Path = Join-Path $repositoryRoot 'tests'
$config.Run.PassThru = $true
$config.Output.Verbosity = 'Detailed'
if ($ResultFile) {
    $config.TestResult.Enabled = $true
    $config.TestResult.OutputFormat = 'JUnitXml'
    $config.TestResult.OutputPath = $ResultFile
}

$result = Invoke-Pester -Configuration $config
if ($result.Result -ne 'Passed') {
    Write-Output "Tests failed: $($result.FailedCount) failed, $($result.PassedCount) passed."
    exit 1
}
exit 0
