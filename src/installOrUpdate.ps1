#Requires -Version 5.1
<#
.SYNOPSIS
    Installs or updates the SWBF Classic server launcher and optionally runs it as a service.

.DESCRIPTION
    - Copies launcher.ps1 and SWBFLauncher.psm1 into the target directory.
    - Creates launcher.config.json, server.config and maps.config if they do not exist.
    - Updates an existing launcher.config.json: a backup is created, new settings are added,
      existing values are never changed, legacy settings are migrated.
    - With -InstallService the launcher is registered as a Windows scheduled task that starts
      automatically, restarts the launcher if it dies and runs without a console window.
      A running launcher task is stopped during the update and started again afterwards
      (the game server itself keeps running and is adopted by the new launcher).

    Why a scheduled task and not a classic Windows service: Steam and the game need a user
    profile and (for the most reliable operation) a desktop session. Classic services run in
    session 0 without a desktop; the Task Scheduler is the Windows built-in way to run a
    script unattended as a specific user, without third-party tools.

.PARAMETER TargetDirectory
    Installation directory. Asked for interactively if omitted.

.PARAMETER InstallService
    Registers (or updates) the scheduled task that runs the launcher.

.PARAMETER ServiceTrigger
    AtLogOn (default, recommended): the launcher starts when -ServiceUser logs on. Combine it
    with Windows automatic logon on a dedicated server machine.
    AtStartup: the launcher starts at boot without anybody logging on (runs in session 0).
    Requires administrator rights. Steam may not start the game without a desktop session -
    test it on your machine before relying on it.

.PARAMETER ServiceUser
    Account the launcher runs as. Defaults to the current user. Must be the account Steam is
    logged in with.

.PARAMETER TaskName
    Name of the scheduled task (stored in the task folder \SWBF\).

.PARAMETER StartService
    Starts the scheduled task after installing.

.PARAMETER UninstallService
    Stops and removes the scheduled task. Files and the game server are not touched.

.PARAMETER Force
    No questions: for automated installs. -TargetDirectory is required then.

.EXAMPLE
    .\installOrUpdate.ps1
    Interactive install or update.

.EXAMPLE
    .\installOrUpdate.ps1 -TargetDirectory C:\SWBF\Launcher -InstallService -StartService
    Installs, registers the launcher as a task that starts at logon and starts it right away.

.EXAMPLE
    .\installOrUpdate.ps1 -UninstallService
#>
[CmdletBinding(SupportsShouldProcess, DefaultParameterSetName = 'Install')]
param(
    [Parameter(ParameterSetName = 'Install', Position = 0)]
    [string]$TargetDirectory,

    [Parameter(ParameterSetName = 'Install')]
    [switch]$InstallService,

    [Parameter(ParameterSetName = 'Install')]
    [ValidateSet('AtLogOn', 'AtStartup')]
    [string]$ServiceTrigger = 'AtLogOn',

    [Parameter(ParameterSetName = 'Install')]
    [ValidateNotNullOrEmpty()]
    [string]$ServiceUser = [System.Security.Principal.WindowsIdentity]::GetCurrent().Name,

    [ValidateNotNullOrEmpty()]
    [string]$TaskName = 'SWBF Classic Server Launcher',

    [Parameter(ParameterSetName = 'Install')]
    [switch]$StartService,

    [Parameter(ParameterSetName = 'Uninstall', Mandatory)]
    [switch]$UninstallService,

    [switch]$Force
)

Set-StrictMode -Version 3.0
$ErrorActionPreference = 'Stop'

$sourceDirectory = $PSScriptRoot
$taskPath = '\SWBF\'
$launcherFiles = @('launcher.ps1', 'SWBFLauncher.psm1')

Import-Module -Name (Join-Path -Path $sourceDirectory -ChildPath 'SWBFLauncher.psm1') -Force

#region Helpers

function Write-Step {
    param([Parameter(Mandatory)][string]$Message)
    Write-Information -MessageData $Message -InformationAction Continue
}

function Test-IsAdministrator {
    $principal = New-Object -TypeName System.Security.Principal.WindowsPrincipal -ArgumentList ([System.Security.Principal.WindowsIdentity]::GetCurrent())
    return $principal.IsInRole([System.Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Test-SamePath {
    param([string]$PathA, [string]$PathB)
    return [string]::Equals([System.IO.Path]::GetFullPath($PathA).TrimEnd('\'), [System.IO.Path]::GetFullPath($PathB).TrimEnd('\'), [System.StringComparison]::OrdinalIgnoreCase)
}

function Get-LauncherTask {
    return Get-ScheduledTask -TaskName $TaskName -TaskPath $taskPath -ErrorAction SilentlyContinue
}

function Get-PowerShellExecutable {
    # Use the PowerShell edition the installer runs in (pwsh 7 or Windows PowerShell 5.1).
    $current = [System.Diagnostics.Process]::GetCurrentProcess().MainModule.FileName
    if ((Split-Path -Path $current -Leaf) -in @('pwsh.exe', 'powershell.exe')) { return $current }
    foreach ($candidate in @((Join-Path -Path $PSHOME -ChildPath 'pwsh.exe'), (Join-Path -Path $PSHOME -ChildPath 'powershell.exe'))) {
        if (Test-Path -LiteralPath $candidate) { return $candidate }
    }
    return (Join-Path -Path $env:SystemRoot -ChildPath 'System32\WindowsPowerShell\v1.0\powershell.exe')
}

function Wait-LauncherExit {
    param([string]$Directory, [int]$TimeoutSeconds = 15)
    $deadline = (Get-Date).AddSeconds($TimeoutSeconds)
    while ((Test-LauncherRunning -Directory $Directory) -and (Get-Date) -lt $deadline) {
        Start-Sleep -Milliseconds 500
    }
    return -not (Test-LauncherRunning -Directory $Directory)
}

function Register-LauncherTask {
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory)][string]$Directory,
        [Parameter(Mandatory)][string]$Trigger,
        [Parameter(Mandatory)][string]$User
    )

    $needsAdmin = $Trigger -eq 'AtStartup' -or -not [string]::Equals($User, [System.Security.Principal.WindowsIdentity]::GetCurrent().Name, [System.StringComparison]::OrdinalIgnoreCase)
    if ($needsAdmin -and -not (Test-IsAdministrator)) {
        throw "Registering the task with trigger '$Trigger' for '$User' requires administrator rights. Run the installer in an elevated PowerShell."
    }

    $launcherPath = Join-Path -Path $Directory -ChildPath 'launcher.ps1'
    $argument = '-NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -WindowStyle Hidden -File "{0}"' -f $launcherPath
    $action = New-ScheduledTaskAction -Execute (Get-PowerShellExecutable) -Argument $argument -WorkingDirectory $Directory

    if ($Trigger -eq 'AtStartup') {
        $taskTrigger = New-ScheduledTaskTrigger -AtStartup
        $principal = New-ScheduledTaskPrincipal -UserId $User -LogonType S4U -RunLevel Limited
    }
    else {
        $taskTrigger = New-ScheduledTaskTrigger -AtLogOn -User $User
        $principal = New-ScheduledTaskPrincipal -UserId $User -LogonType Interactive -RunLevel Limited
    }
    # Watchdog: the trigger fires again every 5 minutes. If the launcher still runs nothing
    # happens (MultipleInstances IgnoreNew + launcher mutex), if it died it is started again.
    $taskTrigger.Repetition = (New-ScheduledTaskTrigger -Once -At (Get-Date) -RepetitionInterval (New-TimeSpan -Minutes 5)).Repetition

    $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable `
        -MultipleInstances IgnoreNew -ExecutionTimeLimit ([TimeSpan]::Zero) `
        -RestartCount 999 -RestartInterval (New-TimeSpan -Minutes 1)

    $task = New-ScheduledTask -Action $action -Trigger $taskTrigger -Principal $principal -Settings $settings `
        -Description "Starts and supervises the SWBF Classic dedicated server ($Directory)."

    if ($PSCmdlet.ShouldProcess("$taskPath$TaskName", "Register scheduled task ($Trigger, $User)")) {
        Register-ScheduledTask -TaskName $TaskName -TaskPath $taskPath -InputObject $task -Force | Out-Null
        Write-Step "Scheduled task '$taskPath$TaskName' registered (trigger: $Trigger, user: $User)."
    }
}

function Update-LauncherConfigFile {
    [CmdletBinding(SupportsShouldProcess)]
    param([Parameter(Mandatory)][string]$SourceFile, [Parameter(Mandatory)][string]$TargetFile)

    try {
        $current = Get-Content -LiteralPath $TargetFile -Raw -Encoding UTF8 | ConvertFrom-Json
    }
    catch {
        throw "Your '$TargetFile' is not valid JSON and was not changed. Fix it and run the installer again. ($($_.Exception.Message))"
    }
    $template = Get-Content -LiteralPath $SourceFile -Raw -Encoding UTF8 | ConvertFrom-Json

    $before = $current | ConvertTo-Json -Depth 20 -Compress
    $current = Convert-LegacyLauncherConfig -Config $current -Verbose
    $current = Merge-LauncherConfig -Source $template -Target $current -Verbose
    $after = $current | ConvertTo-Json -Depth 20 -Compress

    if ($before -ceq $after) {
        Write-Step 'launcher.config.json is up to date.'
        return
    }
    if ($PSCmdlet.ShouldProcess($TargetFile, 'Update configuration (backup is created)')) {
        $backup = '{0}.{1:yyyyMMdd-HHmmss}.bak' -f $TargetFile, (Get-Date)
        Copy-Item -LiteralPath $TargetFile -Destination $backup -Force
        Set-Content -LiteralPath $TargetFile -Value ($current | ConvertTo-Json -Depth 20) -Encoding UTF8
        Write-Step "launcher.config.json updated with new settings. Your values were kept. Backup: $backup"
    }
}

#endregion

#region Uninstall

if ($UninstallService) {
    $task = Get-LauncherTask
    if (-not $task) {
        Write-Step "Scheduled task '$taskPath$TaskName' does not exist."
        return
    }
    if ($PSCmdlet.ShouldProcess("$taskPath$TaskName", 'Stop and unregister scheduled task')) {
        Stop-ScheduledTask -InputObject $task -ErrorAction SilentlyContinue
        Unregister-ScheduledTask -InputObject $task -Confirm:$false
        Write-Step "Scheduled task '$taskPath$TaskName' removed. The game server (if running) was not stopped."
    }
    return
}

#endregion

#region Install / update

Write-Step 'This installs or updates the SWBF Classic (2004) / Classic Collection server launcher.'

if ([string]::IsNullOrWhiteSpace($TargetDirectory)) {
    if ($Force) { throw '-TargetDirectory is required when -Force is used.' }
    do {
        $TargetDirectory = Read-Host -Prompt 'Enter the directory to install or update the launcher in'
    } while ([string]::IsNullOrWhiteSpace($TargetDirectory))
}
$TargetDirectory = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($TargetDirectory.Trim().Trim('"'))

if (-not $Force) {
    $answer = Read-Host -Prompt "Install or update the launcher in '$TargetDirectory'? (Y/N)"
    if ($answer -notmatch '^(?i)(y|yes|j|ja)$') {
        Write-Step 'Cancelled. Nothing was changed.'
        return
    }
}

# Stop a running launcher (never the game server) so files can be replaced safely.
$existingTask = Get-LauncherTask
$restartTask = $false
if ($existingTask -and $existingTask.State -eq 'Running') {
    if ($PSCmdlet.ShouldProcess("$taskPath$TaskName", 'Stop launcher task for the update')) {
        Stop-ScheduledTask -InputObject $existingTask
        $restartTask = $true
        Write-Step 'Stopped the launcher task for the update (the game server keeps running).'
    }
}
if ((Test-Path -LiteralPath $TargetDirectory) -and -not (Wait-LauncherExit -Directory $TargetDirectory)) {
    $message = "A launcher is still running for '$TargetDirectory'. Stop it (Ctrl+C in its window) and run the installer again."
    if (-not $Force) { throw $message }
    Write-Warning -Message "$message Continuing because of -Force."
}

if (-not (Test-Path -LiteralPath $TargetDirectory)) {
    if ($PSCmdlet.ShouldProcess($TargetDirectory, 'Create directory')) {
        New-Item -ItemType Directory -Path $TargetDirectory -Force | Out-Null
        Write-Step "Created $TargetDirectory"
    }
}

foreach ($file in $launcherFiles) {
    $source = Join-Path -Path $sourceDirectory -ChildPath $file
    $destination = Join-Path -Path $TargetDirectory -ChildPath $file
    if (Test-SamePath $source $destination) { continue }
    if ($PSCmdlet.ShouldProcess($destination, "Copy $file")) {
        Copy-Item -LiteralPath $source -Destination $destination -Force
        # Files from a downloaded zip carry the "mark of the web" and would be blocked.
        Unblock-File -LiteralPath $destination
        Write-Step "Copied $file"
    }
}

$sourceConfig = Join-Path -Path $sourceDirectory -ChildPath 'launcher.config.json'
$targetConfig = Join-Path -Path $TargetDirectory -ChildPath 'launcher.config.json'
if (Test-SamePath $sourceConfig $targetConfig) {
    Write-Step 'Source and target directory are the same - configuration left as it is.'
}
elseif (Test-Path -LiteralPath $targetConfig) {
    Update-LauncherConfigFile -SourceFile $sourceConfig -TargetFile $targetConfig
}
elseif ($PSCmdlet.ShouldProcess($targetConfig, 'Create configuration')) {
    Copy-Item -LiteralPath $sourceConfig -Destination $targetConfig
    Write-Step 'Created launcher.config.json - adjust steamFolder, game and discord settings before starting.'
}

foreach ($file in 'server.config', 'maps.config') {
    $source = Join-Path -Path $sourceDirectory -ChildPath $file
    $destination = Join-Path -Path $TargetDirectory -ChildPath $file
    if (-not (Test-Path -LiteralPath $destination) -and $PSCmdlet.ShouldProcess($destination, "Create $file")) {
        Copy-Item -LiteralPath $source -Destination $destination
        Write-Step "Created $file"
    }
}

if ($InstallService) {
    Register-LauncherTask -Directory $TargetDirectory -Trigger $ServiceTrigger -User $ServiceUser
}
elseif ($existingTask) {
    $configured = @($existingTask.Actions | ForEach-Object { $_.Arguments }) -join ' '
    if ($configured -notlike "*$(Join-Path -Path $TargetDirectory -ChildPath 'launcher.ps1')*") {
        Write-Warning -Message "The scheduled task '$taskPath$TaskName' runs a launcher in another directory. Use -InstallService to point it to '$TargetDirectory'."
    }
}

if (($StartService -or $restartTask) -and (Get-LauncherTask)) {
    if ($PSCmdlet.ShouldProcess("$taskPath$TaskName", 'Start scheduled task')) {
        Start-ScheduledTask -TaskName $TaskName -TaskPath $taskPath
        Write-Step ('Launcher task started. Logs: ' + (Join-Path -Path $TargetDirectory -ChildPath 'logs'))
    }
}

Write-Step 'Installation or update completed.'
if (-not $InstallService -and -not $existingTask) {
    Write-Step "Start the launcher with: & '$(Join-Path -Path $TargetDirectory -ChildPath 'launcher.ps1')'"
    Write-Step 'Or run it as a service: .\installOrUpdate.ps1 -TargetDirectory <dir> -InstallService -StartService'
}

#endregion
