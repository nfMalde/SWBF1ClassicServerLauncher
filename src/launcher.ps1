#Requires -Version 5.1
<#
.SYNOPSIS
    Starts and supervises a SWBF Classic (2004) / Classic Collection dedicated server.

.DESCRIPTION
    - Starts the dedicated server through Steam (or adopts an already running one).
    - Recovers the server after a crash, with back-off if the start keeps failing.
    - Restarts the server daily at a fixed time and announces it on Discord.
    - Detects changes in server.config / maps.config and announces them on Discord.
      Changes are applied at the next restart or crash recovery.

    The launcher is safe to run unattended (scheduled task / service): it only uses paths
    relative to its own directory, writes rotated log files, never stops on transient
    errors and refuses to run twice for the same installation.

.PARAMETER ConfigDirectory
    Directory containing launcher.config.json, server.config and maps.config.
    Defaults to the directory of this script.

.PARAMETER LogDirectory
    Overrides logging.directory from launcher.config.json.

.EXAMPLE
    .\launcher.ps1

.EXAMPLE
    pwsh -NoProfile -File C:\SWBF\launcher\launcher.ps1 -Verbose
#>
[CmdletBinding()]
param(
    [string]$ConfigDirectory,

    [string]$LogDirectory
)

Set-StrictMode -Version 3.0
$ErrorActionPreference = 'Stop'
Import-Module -Name (Join-Path -Path $PSScriptRoot -ChildPath 'SWBFLauncher.psm1') -Force

# Windows PowerShell 5.1 does not provide $PSScriptRoot in parameter defaults.
if ([string]::IsNullOrWhiteSpace($ConfigDirectory)) { $ConfigDirectory = $PSScriptRoot }

$ConfigDirectory = (Resolve-Path -LiteralPath $ConfigDirectory).ProviderPath
$script:Paths = [pscustomobject]@{
    LauncherConfig = Join-Path -Path $ConfigDirectory -ChildPath 'launcher.config.json'
    ServerConfig   = Join-Path -Path $ConfigDirectory -ChildPath 'server.config'
    MapsConfig     = Join-Path -Path $ConfigDirectory -ChildPath 'maps.config'
}

#region Helpers

function Resolve-LogDirectory {
    param([string]$Directory)
    if ([string]::IsNullOrWhiteSpace($Directory)) { return $null }
    if ([System.IO.Path]::IsPathRooted($Directory)) { return $Directory }
    return Join-Path -Path $ConfigDirectory -ChildPath $Directory
}

function Send-LauncherNotification {
    # Formats a text template and posts it to Discord if Discord and the matching announcement are enabled.
    param(
        [Parameter(Mandatory)][string]$Template,
        [hashtable]$Value = @{}
    )

    $message = Format-MessageTemplate -Template ([string]$script:Settings.Templates[$Template]) -Value $Value
    if (-not $script:Settings.DiscordEnabled) {
        Write-LauncherLog -Level Debug "Discord disabled - not sent ($Template): $message"
        return
    }
    if (-not $script:Settings.Announcements[$Template]) {
        Write-LauncherLog -Level Debug "Announcement for '$Template' disabled - not sent: $message"
        return
    }
    Write-LauncherLog "Sending Discord message ($Template)."
    [void](Send-DiscordWebhook -Uri $script:Settings.WebhookUrl -Content $message)
}

function Read-ServerConfiguration {
    # Reads server.config and maps.config. Throws if one of them is missing or invalid.
    $arguments = Read-LauncherTextFile -Path $script:Paths.ServerConfig
    if (-not $arguments) { throw "'$($script:Paths.ServerConfig)' is empty." }
    $maps = Read-LauncherTextFile -Path $script:Paths.MapsConfig
    $entries = @(ConvertFrom-MapRotationString -MapRotation $maps)
    return [pscustomobject]@{
        Arguments   = $arguments
        MapRotation = $maps
        MapEntries  = $entries
        ServerName  = Get-ServerNameFromArgument $arguments
    }
}

function Sync-PendingConfiguration {
    # Picks up changes of server.config / maps.config; they are used at the next (re)start.
    try {
        $next = Read-ServerConfiguration
        $script:LastConfigError = $null
    }
    catch {
        $message = $_.Exception.Message
        if ($message -ne $script:LastConfigError) {
            Write-LauncherLog -Level Warning "Ignoring changed server configuration: $message The last valid configuration stays active."
            $script:LastConfigError = $message
        }
        return
    }

    $pending = $script:Pending
    if ($next.Arguments -ceq $pending.Arguments -and $next.MapRotation -ceq $pending.MapRotation) {
        Write-LauncherLog -Level Debug 'Server configuration unchanged.'
        return
    }

    $sections = New-Object -TypeName System.Collections.Generic.List[string]
    if ($script:Settings.DetectArgumentChanges) {
        $argumentChanges = @(Compare-ServerArgument -ReferenceArguments $pending.Arguments -DifferenceArguments $next.Arguments -ExcludeArgument $script:Settings.ExcludedArguments)
        $text = Format-ArgumentChangeLog -Change $argumentChanges -Translation $script:Settings.ArgumentTranslations
        if ($text) { $sections.Add($text) }
    }
    if ($script:Settings.DetectMapChanges) {
        $mapChanges = @(Compare-MapRotation -ReferenceRotation $pending.MapEntries -DifferenceRotation $next.MapEntries)
        $text = Format-MapChangeLog -Change $mapChanges -MapName $script:Settings.MapNames
        if ($text) { $sections.Add($text) }
    }

    $script:Pending = $next
    Write-LauncherLog 'Server configuration changed - it will be applied at the next restart.'
    if ($sections.Count -gt 0) {
        $changes = $sections -join "`n"
        Write-LauncherLog "Changes:`n$changes"
        Send-LauncherNotification -Template 'configChange' -Value @{
            serverName = $script:Active.ServerName
            changes    = $changes
        }
    }
}

function Invoke-ServerStart {
    # Starts the server with the pending configuration and waits for it in phase 'Starting'.
    $script:Active = $script:Pending
    $argumentString = Get-LaunchArgumentString -AppId $script:Settings.AppId -ServerArguments $script:Active.Arguments `
        -MapRotation $script:Active.MapRotation -DefaultArguments $script:Settings.DefaultArguments
    try {
        Start-GameServer -SteamExecutable $script:Settings.SteamExecutable -ArgumentString $argumentString
    }
    catch {
        Write-LauncherLog -Level Error "Starting Steam failed: $($_.Exception.Message)"
    }
    $script:Phase = 'Starting'
    $script:StartDeadline = (Get-Date).AddSeconds($script:Settings.StartupTimeoutSeconds)
}

function Confirm-ServerStarted {
    param([System.Diagnostics.Process[]]$Process)

    $script:Phase = 'Running'
    Write-LauncherLog "Server '$($script:Active.ServerName)' is running (PID $(@($Process | ForEach-Object { $_.Id }) -join ', '))."
    if ($script:Incident) {
        Send-LauncherNotification -Template 'serverRecovered' -Value @{ serverName = $script:Active.ServerName }
    }
    $script:Incident = $false
    $script:FailedAttempts = 0
    $script:RecoveryFailedNotified = $false
}

function Initialize-RestartSchedule {
    if (-not $script:Settings.AutoRestartEnabled) { return }
    # +1 minute: never schedule the restart we have just executed again.
    $script:RestartAt = Get-NextRestartTime -RestartTime $script:Settings.RestartTime -After ((Get-Date).AddMinutes(1))
    $script:Announced.Clear()
    Write-LauncherLog "Next scheduled restart: $($script:RestartAt.ToString('yyyy-MM-dd HH:mm'))."
}

function Invoke-ScheduledRestart {
    param([System.Diagnostics.Process[]]$Process, [datetime]$Now)

    if (-not $script:Settings.AutoRestartEnabled) { return }

    if ($Now -ge $script:RestartAt) {
        Write-LauncherLog 'Reached scheduled restart time. Restarting server.'
        Send-LauncherNotification -Template 'serverRestartingNow' -Value @{ serverName = $script:Active.ServerName }
        Stop-GameServer -Process $Process -TimeoutSeconds $script:Settings.StopTimeoutSeconds
        Start-Sleep -Seconds 5
        Invoke-ServerStart
        Initialize-RestartSchedule
        return
    }

    $minutesLeft = [int][math]::Ceiling(($script:RestartAt - $Now).TotalMinutes)
    $due = @(Get-DueRestartAnnouncement -MinutesLeft $minutesLeft -Threshold $script:Settings.AnnounceMinutesBefore -AlreadyAnnounced $script:Announced.ToArray())
    if ($due.Count -gt 0) {
        foreach ($minute in $due) { $script:Announced.Add($minute) }
        Write-LauncherLog "Scheduled restart in $minutesLeft minutes."
        Send-LauncherNotification -Template 'serverRestart' -Value @{
            serverName         = $script:Active.ServerName
            minutesTillRestart = $minutesLeft
            restartTime        = $script:RestartAt.ToString('HH:mm')
            timeZone           = $script:Settings.TimeZone
        }
    }
}

function Invoke-MonitorCycle {
    $now = Get-Date
    if (($now - $script:LastConfigCheck).TotalSeconds -ge $script:Settings.ConfigCheckIntervalSeconds) {
        $script:LastConfigCheck = $now
        Sync-PendingConfiguration
    }

    $process = @(Get-GameServerProcess -Executable $script:Settings.Executable -GameFolderSuffix $script:Settings.GameFolderSuffix)
    $isRunning = $process.Count -gt 0

    switch ($script:Phase) {
        'Running' {
            if ($isRunning) {
                Write-LauncherLog -Level Debug 'Server is running.'
                Invoke-ScheduledRestart -Process $process -Now $now
            }
            else {
                $script:Incident = $true
                Write-LauncherLog -Level Warning "Server '$($script:Active.ServerName)' is not running anymore (crash). Recovering in $($script:Settings.RecoverAfterSeconds) seconds."
                Send-LauncherNotification -Template 'serverCrash' -Value @{
                    serverName     = $script:Active.ServerName
                    recoverSeconds = $script:Settings.RecoverAfterSeconds
                }
                $script:Phase = 'WaitingToStart'
                $script:NextStartAt = $now.AddSeconds($script:Settings.RecoverAfterSeconds)
            }
        }
        'Starting' {
            if ($isRunning) {
                Confirm-ServerStarted -Process $process
            }
            elseif ($now -ge $script:StartDeadline) {
                $script:Incident = $true
                $script:FailedAttempts++
                $delay = Get-RecoveryDelay -Attempt $script:FailedAttempts -BaseSeconds $script:Settings.RecoverAfterSeconds -MaxSeconds $script:Settings.MaxRecoverDelaySeconds
                Write-LauncherLog -Level Warning "Server did not start within $($script:Settings.StartupTimeoutSeconds) seconds (failed attempt $($script:FailedAttempts)). Retrying in $delay seconds."
                if ($script:FailedAttempts -ge $script:Settings.NotifyRecoveryFailedAfterAttempts -and -not $script:RecoveryFailedNotified) {
                    $script:RecoveryFailedNotified = $true
                    Send-LauncherNotification -Template 'serverRecoveryFailed' -Value @{
                        serverName = $script:Active.ServerName
                        attempts   = $script:FailedAttempts
                    }
                }
                $script:Phase = 'WaitingToStart'
                $script:NextStartAt = $now.AddSeconds($delay)
            }
        }
        'WaitingToStart' {
            if ($isRunning) {
                Confirm-ServerStarted -Process $process
            }
            elseif ($now -ge $script:NextStartAt) {
                Invoke-ServerStart
            }
        }
    }

    # A restart time that passed while the server was down is skipped - it is starting anyway.
    if ($script:Phase -ne 'Running' -and $script:Settings.AutoRestartEnabled -and $now -ge $script:RestartAt) {
        Write-LauncherLog 'Scheduled restart time passed while the server was not running - skipping it.'
        Initialize-RestartSchedule
    }
}

function Get-SleepDuration {
    $now = Get-Date
    $seconds = $script:Settings.CheckIntervalSeconds
    switch ($script:Phase) {
        'Starting' { $seconds = [math]::Min($seconds, 5) }
        'WaitingToStart' { $seconds = [math]::Min($seconds, [math]::Ceiling(($script:NextStartAt - $now).TotalSeconds)) }
        'Running' {
            if ($script:Settings.AutoRestartEnabled) {
                $seconds = [math]::Min($seconds, [math]::Ceiling(($script:RestartAt - $now).TotalSeconds))
            }
        }
    }
    return [int][math]::Max(1, $seconds)
}

#endregion

#region Main

$exitCode = 0
$mutex = $null
$hasMutex = $false

try {
    # Logging into the default directory until the configuration is known.
    if (-not $LogDirectory) { Initialize-LauncherLog -Directory (Join-Path -Path $ConfigDirectory -ChildPath 'logs') }
    else { Initialize-LauncherLog -Directory (Resolve-LogDirectory $LogDirectory) }

    try {
        $mutex = New-Object -TypeName System.Threading.Mutex -ArgumentList $false, (Get-LauncherMutexName -Directory $ConfigDirectory)
        try { $hasMutex = $mutex.WaitOne(0) }
        catch [System.Threading.AbandonedMutexException] { $hasMutex = $true }
    }
    catch [System.UnauthorizedAccessException] {
        $hasMutex = $false
    }
    if (-not $hasMutex) {
        Write-LauncherLog -Level Warning "Another launcher instance is already running for '$ConfigDirectory'. Exiting."
        return
    }

    $config = Import-LauncherConfig -Path $script:Paths.LauncherConfig
    $script:Settings = ConvertTo-LauncherSetting -Config $config
    if (-not $LogDirectory) {
        Initialize-LauncherLog -Directory (Resolve-LogDirectory $script:Settings.LogDirectory) -RetentionDays $script:Settings.LogRetentionDays
    }

    Write-LauncherLog '================ SWBF Classic Server Launcher ================'
    Write-LauncherLog "Directory:      $ConfigDirectory"
    Write-LauncherLog "PowerShell:     $($PSVersionTable.PSVersion) ($([Environment]::UserName), interactive: $([Environment]::UserInteractive))"
    Write-LauncherLog "Game:           $($script:Settings.Game) (app $($script:Settings.AppId), $($script:Settings.GameFolderSuffix)\$($script:Settings.Executable))"
    Write-LauncherLog "Steam:          $($script:Settings.SteamExecutable)"
    Write-LauncherLog "Discord:        $(if ($script:Settings.DiscordEnabled) { "enabled ($($script:Settings.WebhookUrl))" } else { 'disabled' })"
    Write-LauncherLog "Auto restart:   $(if ($script:Settings.AutoRestartEnabled) { "daily at $($script:Settings.RestartTime) $($script:Settings.TimeZone)" } else { 'disabled' })"

    if (-not (Test-Path -LiteralPath $script:Settings.SteamExecutable -PathType Leaf)) {
        throw "Steam was not found at '$($script:Settings.SteamExecutable)'. Check steamFolder in launcher.config.json."
    }

    # Windows PowerShell 5.1 does not enable TLS 1.2 by default; Discord requires it.
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

    $script:Pending = Read-ServerConfiguration
    $script:Active = $script:Pending
    $script:LastConfigError = $null
    $script:LastConfigCheck = Get-Date
    $script:Incident = $false
    $script:FailedAttempts = 0
    $script:RecoveryFailedNotified = $false
    $script:Announced = New-Object -TypeName System.Collections.Generic.List[int]
    $script:RestartAt = [datetime]::MaxValue
    $script:NextStartAt = Get-Date
    $script:StartDeadline = Get-Date
    Initialize-RestartSchedule

    $existing = @(Get-GameServerProcess -Executable $script:Settings.Executable -GameFolderSuffix $script:Settings.GameFolderSuffix)
    if ($existing.Count -gt 0) {
        # e.g. the launcher itself was restarted - keep the server running.
        Write-LauncherLog "Server is already running (PID $(@($existing | ForEach-Object { $_.Id }) -join ', ')) - monitoring it."
        $script:Phase = 'Running'
    }
    else {
        Invoke-ServerStart
    }

    Write-LauncherLog 'Monitoring started.'
    while ($true) {
        try {
            Invoke-MonitorCycle
        }
        catch {
            Write-LauncherLog -Level Error "Unexpected error in monitoring cycle: $($_.Exception.Message) $($_.ScriptStackTrace)"
        }
        Start-Sleep -Seconds (Get-SleepDuration)
    }
}
catch {
    Write-LauncherLog -Level Error $_.Exception.Message
    $exitCode = 1
}
finally {
    if ($hasMutex) {
        Write-LauncherLog 'Launcher stopped.'
        try { $mutex.ReleaseMutex() } catch { Write-Verbose -Message 'Mutex already released.' }
    }
    if ($null -ne $mutex) { $mutex.Dispose() }
}

exit $exitCode

#endregion
