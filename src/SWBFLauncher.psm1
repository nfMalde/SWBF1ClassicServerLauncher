#Requires -Version 5.1
<#
    SWBFLauncher.psm1

    Core functions of the SWBF Classic / Classic Collection dedicated server launcher.
    Everything that can be tested without a running game lives here; launcher.ps1 only
    orchestrates. Compatible with Windows PowerShell 5.1 and PowerShell 7+.
#>
Set-StrictMode -Version 3.0

#region Constants

$script:DefaultMapNames = @{
    'bes1a' = 'Bespin: Platforms GCW'
    'bes1r' = 'Bespin: Platforms CW'
    'bes2a' = 'Bespin: Cloud City GCW'
    'bes2r' = 'Bespin: Cloud City CW'
    'end1a' = 'Endor: Bunker'
    'geo1r' = 'Geonosis: Spire'
    'hot1i' = 'Hoth: Echo Base'
    'kam1c' = 'Kamino: Tipoca City'
    'kas1c' = 'Kashyyyk: Islands CW'
    'kas1i' = 'Kashyyyk: Islands GCW'
    'kas2c' = 'Kashyyyk: Docks CW'
    'kas2i' = 'Kashyyyk: Docks GCW'
    'nab1c' = 'Naboo: Plains CW'
    'nab1i' = 'Naboo: Plains GCW'
    'nab2a' = 'Naboo: Theed GCW'
    'nab2c' = 'Naboo: Theed CW'
    'rhn1i' = 'Rhen Var: Harbor GCW'
    'rhn1r' = 'Rhen Var: Harbor CW'
    'rhn2a' = 'Rhen Var: Citadel GCW'
    'rhn2c' = 'Rhen Var: Citadel CW'
    'tat1i' = 'Tatooine: Dune Sea GCW'
    'tat1r' = 'Tatooine: Dune Sea CW'
    'tat2i' = 'Tatooine: Mos Eisley GCW'
    'tat2r' = 'Tatooine: Mos Eisley CW'
    'tat3a' = "Tatooine: Jabba's Palace GCW"
    'tat3c' = "Tatooine: Jabba's Palace CW"
    'yav1c' = 'Yavin IV: Temple CW'
    'yav1i' = 'Yavin IV: Temple GCW'
    'yav2i' = 'Yavin IV: Arena GCW'
    'yav2r' = 'Yavin IV: Arena CW'
}

# Server arguments that are announced on Discord (key = argument without leading slash).
# Arguments not listed here are applied but never posted (e.g. /adminpw).
$script:ArgumentTranslations = @{
    'randomize'    = 'Random Order'
    'noteamdamage' = 'No Team Damage'
    'tps'          = 'Ticks per second'
    'noaim'        = 'No AIM Assist'
    'gamename'     = 'Server Name'
    'playerlimit'  = 'Max Players'
    'netplayers'   = 'Max Player Connected'
    'playercount'  = 'Min Players to start map'
    'difficulty'   = 'Difficulty'
    'throttle'     = 'Throttle'
    'spawn'        = 'Spawn Protection (Seconds)'
    'bots'         = 'Bots per Team'
}

# Never compared / announced, even if a translation is configured.
$script:ExcludedArguments = @('adminpw', 'password', 'win', 'norender')

# Which announcement switch (launchOptions.discord.announcements.*) controls which message.
$script:TemplateAnnouncement = [ordered]@{
    'serverCrash'          = 'serverCrash'
    'serverRecovered'      = 'serverCrash'
    'serverRecoveryFailed' = 'serverCrash'
    'serverRestart'        = 'serverRestart'
    'serverRestartingNow'  = 'serverRestart'
    'configChange'         = 'configChange'
}

# Config sections whose children are user defined (unknown keys are fine there).
$script:ConfigDictionaryPaths = @('additionalMapTranslations', 'gameConfigs', 'launchOptions.discord.textTemplates')
# Config sections that are never merged into (would otherwise inject sample entries).
$script:ConfigOpaquePaths = @('additionalMapTranslations.*')

$script:DefaultConfigJson = @'
{
    "steamFolder": "C:\\Program Files (x86)\\Steam",
    "additionalMapTranslations": {
        "classic": {},
        "classicCollection": {}
    },
    "gameConfigs": {
        "classic": {
            "gameFolderSuffix": "Star Wars Battlefront (Classic 2004)\\GameData",
            "executable": "Battlefront.exe",
            "appID": "1058020"
        },
        "classicCollection": {
            "gameFolderSuffix": "Battle",
            "executable": "Battlefront.exe",
            "defaultArguments": "/bf1",
            "appID": "2446550"
        }
    },
    "launchOptions": {
        "game": "classic",
        "recoverAfterSeconds": 5,
        "maxRecoverDelaySeconds": 300,
        "startupTimeoutSeconds": 180,
        "stopTimeoutSeconds": 30,
        "checkIntervalSeconds": 30,
        "configCheckIntervalSeconds": 60,
        "notifyRecoveryFailedAfterAttempts": 3,
        "discord": {
            "enabled": false,
            "webhookUrl": "https://discord.com/api/webhooks/1234567890/<token>",
            "announcements": {
                "serverCrash": true,
                "serverRestart": true,
                "configChange": true
            },
            "textTemplates": {
                "serverCrash": "Server `{serverName}` crashed. Recovering it in {recoverSeconds} seconds.",
                "serverRecovered": "Server `{serverName}` recovered from crash.",
                "serverRecoveryFailed": "Server `{serverName}` could not be recovered after {attempts} attempts. The launcher keeps trying.",
                "serverRestart": "Server `{serverName}` will restart in {minutesTillRestart} minutes (@{restartTime} {timeZone})!",
                "serverRestartingNow": "Server `{serverName}` will restart **now**. Please be patient as the server can be unavailable for a few minutes!",
                "configChange": "Server `{serverName}` config has been changed:\n\n{changes}\nChanges apply at next restart."
            },
            "changeDetection": {
                "maps": true,
                "arguments": true
            }
        },
        "autoRestart": {
            "enabled": true,
            "restartTime": "06:00",
            "timeZone": "CET",
            "announceMinutesBefore": [60, 30, 15, 10, 5, 1]
        }
    },
    "logging": {
        "directory": "logs",
        "retentionDays": 14
    }
}
'@

#endregion

#region Logging

$script:LogDirectory = $null
$script:LogFile = $null
$script:LogRetentionDays = 14

function Protect-LauncherSecret {
    <#
    .SYNOPSIS
        Masks secrets (admin password, webhook token) in a text before it is logged.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Position = 0)]
        [AllowEmptyString()]
        [AllowNull()]
        [string]$Text
    )

    if ([string]::IsNullOrEmpty($Text)) { return $Text }
    $Text = [regex]::Replace($Text, '(?i)(/(?:adminpw|password)\s+)("[^"]*"|\S+)', '$1***')
    $Text = [regex]::Replace($Text, '(?i)(/api/webhooks/\d+/)[^\s"''/?]+', '$1***')
    return $Text
}

function Resolve-LauncherLogFile {
    # Returns the log file of the current day and removes expired log files on day change.
    [CmdletBinding()]
    param()

    if (-not $script:LogDirectory) { return $null }
    $file = Join-Path -Path $script:LogDirectory -ChildPath ('launcher-{0:yyyy-MM-dd}.log' -f (Get-Date))
    if ($file -ne $script:LogFile) {
        $script:LogFile = $file
        if ($script:LogRetentionDays -gt 0) {
            $limit = (Get-Date).Date.AddDays(-$script:LogRetentionDays)
            Get-ChildItem -LiteralPath $script:LogDirectory -Filter 'launcher-*.log' -File -ErrorAction SilentlyContinue |
                Where-Object { $_.LastWriteTime -lt $limit } |
                Remove-Item -Force -ErrorAction SilentlyContinue
        }
    }
    return $script:LogFile
}

function Initialize-LauncherLog {
    <#
    .SYNOPSIS
        Enables logging to daily rotated files (launcher-yyyy-MM-dd.log) in the given directory.
    #>
    [CmdletBinding()]
    param(
        [AllowEmptyString()]
        [string]$Directory,

        [ValidateRange(0, 3650)]
        [int]$RetentionDays = 14
    )

    $script:LogRetentionDays = $RetentionDays
    $script:LogFile = $null
    if ([string]::IsNullOrWhiteSpace($Directory)) {
        $script:LogDirectory = $null
        return
    }
    if (-not (Test-Path -LiteralPath $Directory -PathType Container)) {
        New-Item -ItemType Directory -Path $Directory -Force | Out-Null
    }
    $script:LogDirectory = $Directory
    [void](Resolve-LauncherLogFile)
}

function Write-LauncherLog {
    <#
    .SYNOPSIS
        Writes a timestamped, secret-masked log line to the console and the log file.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory, Position = 0)]
        [AllowEmptyString()]
        [string]$Message,

        [ValidateSet('Debug', 'Info', 'Warning', 'Error')]
        [string]$Level = 'Info'
    )

    $line = '[{0:yyyy-MM-dd HH:mm:ss}] [{1,-7}] {2}' -f (Get-Date), $Level.ToUpperInvariant(), (Protect-LauncherSecret $Message)
    switch ($Level) {
        'Debug' { Write-Verbose -Message $line }
        'Warning' { Write-Warning -Message $line }
        'Error' { [Console]::Error.WriteLine($line) }
        default { Write-Information -MessageData $line -InformationAction Continue }
    }

    $file = Resolve-LauncherLogFile
    if ($file) {
        try {
            Add-Content -LiteralPath $file -Value $line -Encoding UTF8 -ErrorAction Stop
        }
        catch {
            Write-Verbose -Message "Could not write to log file '$file': $($_.Exception.Message)"
        }
    }
}

#endregion

#region Generic helpers

function Get-ConfigValue {
    <#
    .SYNOPSIS
        Reads a (dotted) property path from a config object, returning a default if missing.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory, Position = 0)]
        [AllowNull()]
        [object]$InputObject,

        [Parameter(Mandatory, Position = 1)]
        [string]$Path,

        [Parameter(Position = 2)]
        [object]$Default = $null
    )

    $current = $InputObject
    foreach ($segment in $Path.Split('.')) {
        if ($null -eq $current) { return $Default }
        if ($current -is [System.Collections.IDictionary]) {
            if (-not $current.Contains($segment)) { return $Default }
            $current = $current[$segment]
        }
        else {
            $property = $current.PSObject.Properties[$segment]
            if ($null -eq $property) { return $Default }
            $current = $property.Value
        }
    }
    if ($null -eq $current) { return $Default }
    return $current
}

function Split-LauncherToken {
    # Splits a command line style string into tokens; "quoted values" stay together.
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Position = 0)]
        [AllowEmptyString()]
        [AllowNull()]
        [string]$Text
    )

    if ([string]::IsNullOrWhiteSpace($Text)) { return }
    foreach ($match in [regex]::Matches($Text, '"[^"]*"|\S+')) {
        $match.Value
    }
}

function Read-LauncherTextFile {
    <#
    .SYNOPSIS
        Reads server.config / maps.config: joins all lines, ignores empty lines and
        lines starting with '#', collapses whitespace.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [string]$Path
    )

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        throw "File '$Path' does not exist."
    }
    $parts = foreach ($line in @(Get-Content -LiteralPath $Path -Encoding UTF8 -ErrorAction Stop)) {
        $trimmed = "$line".Trim()
        if ($trimmed -and -not $trimmed.StartsWith('#')) { $trimmed }
    }
    return ((@($parts) -join ' ') -replace '\s+', ' ').Trim()
}

function Format-MessageTemplate {
    <#
    .SYNOPSIS
        Replaces {placeholder} tokens in a template. Values are inserted literally.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [string]$Template,

        [hashtable]$Value = @{}
    )

    $text = $Template
    foreach ($key in $Value.Keys) {
        $text = $text.Replace('{' + $key + '}', [string]$Value[$key])
    }
    return $text
}

function Get-PluralText {
    [CmdletBinding()]
    [OutputType([string])]
    param([int]$Count, [string]$Singular, [string]$Plural)
    if ($Count -eq 1) { return "$Count $Singular" }
    return "$Count $Plural"
}

#endregion

#region Server arguments

function ConvertFrom-ServerArgumentString {
    <#
    .SYNOPSIS
        Parses '/flag /name value /res 320 240' into an ordered dictionary
        (key = lower case argument name without slash, value = '' for flags).
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param(
        [Parameter(Position = 0)]
        [AllowEmptyString()]
        [AllowNull()]
        [string]$ArgumentString
    )

    $result = [ordered]@{}
    $currentKey = $null
    $values = New-Object -TypeName System.Collections.Generic.List[string]

    foreach ($token in @(Split-LauncherToken $ArgumentString)) {
        if ($token.Length -gt 1 -and $token.StartsWith('/')) {
            if ($null -ne $currentKey) { $result[$currentKey] = ($values -join ' ') }
            $currentKey = $token.Substring(1).ToLowerInvariant()
            $values.Clear()
        }
        elseif ($null -ne $currentKey) {
            $values.Add($token)
        }
    }
    if ($null -ne $currentKey) { $result[$currentKey] = ($values -join ' ') }
    return $result
}

function Get-ServerNameFromArgument {
    <#
    .SYNOPSIS
        Returns the value of /gamename from a server argument string.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Position = 0)]
        [AllowEmptyString()]
        [AllowNull()]
        [string]$ArgumentString
    )

    $parsed = ConvertFrom-ServerArgumentString $ArgumentString
    if ($parsed.Contains('gamename') -and $parsed['gamename']) {
        return $parsed['gamename'].Trim('"')
    }
    return 'unknown'
}

function Compare-ServerArgument {
    <#
    .SYNOPSIS
        Compares the old (reference) and the new (difference) server arguments.
    .OUTPUTS
        Objects with Name, OldValue, NewValue and Status (Added, Removed, Modified),
        seen from the reference: Added = only in the new arguments.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Position = 0)]
        [AllowEmptyString()]
        [AllowNull()]
        [string]$ReferenceArguments,

        [Parameter(Position = 1)]
        [AllowEmptyString()]
        [AllowNull()]
        [string]$DifferenceArguments,

        [string[]]$ExcludeArgument = $script:ExcludedArguments
    )

    $old = ConvertFrom-ServerArgumentString $ReferenceArguments
    $new = ConvertFrom-ServerArgumentString $DifferenceArguments
    $exclude = @($ExcludeArgument | ForEach-Object { "$_".TrimStart('/').ToLowerInvariant() })

    foreach ($key in $old.Keys) {
        if ($exclude -contains $key) { continue }
        if (-not $new.Contains($key)) {
            [pscustomobject]@{ Name = $key; OldValue = $old[$key]; NewValue = $null; Status = 'Removed' }
        }
        elseif ($old[$key] -cne $new[$key]) {
            [pscustomobject]@{ Name = $key; OldValue = $old[$key]; NewValue = $new[$key]; Status = 'Modified' }
        }
    }
    foreach ($key in $new.Keys) {
        if ($exclude -contains $key) { continue }
        if (-not $old.Contains($key)) {
            [pscustomobject]@{ Name = $key; OldValue = $null; NewValue = $new[$key]; Status = 'Added' }
        }
    }
}

function Format-ArgumentChangeLog {
    <#
    .SYNOPSIS
        Builds the Discord markdown for argument changes. Only translated arguments are listed.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [AllowEmptyCollection()]
        [AllowNull()]
        [object[]]$Change,

        [hashtable]$Translation = $script:ArgumentTranslations
    )

    $lines = foreach ($item in @($Change)) {
        if ($null -eq $item) { continue }
        $label = $Translation[$item.Name]
        if (-not $label) { continue }
        $oldValue = "$($item.OldValue)".Trim('"')
        $newValue = "$($item.NewValue)".Trim('"')

        if ($item.Status -eq 'Added') {
            if ($newValue) { "- **$label** set to __$($newValue)__" } else { "- **$label** enabled" }
        }
        elseif ($item.Status -eq 'Removed') {
            if ($oldValue) { "- **$label** removed (was __$($oldValue)__)" } else { "- **$label** disabled" }
        }
        elseif ($item.Status -eq 'Modified') {
            if (-not $oldValue) { "- **$label** set to __$($newValue)__" }
            elseif (-not $newValue) { "- **$label** cleared (was __$($oldValue)__)" }
            else { "- **$label** changed from ~~$($oldValue)~~ to __$($newValue)__" }
        }
    }
    return (@($lines) -join "`n")
}

function Get-LaunchArgumentString {
    <#
    .SYNOPSIS
        Builds the steam.exe command line. Default arguments of the game config
        (e.g. /bf1 for the Classic Collection) are prepended when missing.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [string]$AppId,

        [AllowEmptyString()]
        [string]$ServerArguments = '',

        [AllowEmptyString()]
        [string]$MapRotation = '',

        [AllowEmptyString()]
        [AllowNull()]
        [string]$DefaultArguments = ''
    )

    $serverArgs = "$ServerArguments".Trim()
    if (-not [string]::IsNullOrWhiteSpace($DefaultArguments)) {
        $existing = @(Split-LauncherToken $serverArgs)
        $missing = @(Split-LauncherToken $DefaultArguments | Where-Object { $existing -notcontains $_ })
        if ($missing.Count -gt 0) {
            $serverArgs = (($missing -join ' ') + ' ' + $serverArgs).Trim()
        }
    }
    return ('-silent -applaunch {0} {1} {2}' -f $AppId, $serverArgs, "$MapRotation".Trim()).Trim()
}

#endregion

#region Map rotation

function ConvertFrom-MapRotationString {
    <#
    .SYNOPSIS
        Parses 'map ticketsA ticketsB map ticketsA ticketsB ...' into entry objects.
        Throws a descriptive error for malformed rotations.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Position = 0)]
        [AllowEmptyString()]
        [AllowNull()]
        [string]$MapRotation
    )

    $tokens = @(Split-LauncherToken $MapRotation)
    if ($tokens.Count -eq 0) {
        throw 'The map rotation (maps.config) is empty.'
    }
    if ($tokens.Count % 3 -ne 0) {
        throw "Invalid map rotation (maps.config): expected groups of '<map> <tickets side A> <tickets side B>' but found $($tokens.Count) values."
    }
    for ($i = 0; $i -lt $tokens.Count; $i += 3) {
        $map = $tokens[$i]
        $ticketsA = $tokens[$i + 1]
        $ticketsB = $tokens[$i + 2]
        $position = ($i / 3) + 1
        if ($map -match '^\d+$') {
            throw "Invalid map rotation (maps.config): entry $position starts with '$map' which is not a map name."
        }
        if ($ticketsA -notmatch '^\d+$' -or $ticketsB -notmatch '^\d+$') {
            throw "Invalid map rotation (maps.config): tickets of '$map' (entry $position) must be numbers but are '$ticketsA $ticketsB'."
        }
        [pscustomobject]@{ Map = $map; TicketsA = [int]$ticketsA; TicketsB = [int]$ticketsB }
    }
}

function Compare-MapRotation {
    <#
    .SYNOPSIS
        Compares the old (reference) and the new (difference) map rotation.
    .OUTPUTS
        One object per changed map with Map, Status (Added, Removed, Modified), OldCount,
        NewCount, OldTickets, NewTickets. Status 'Added'/'Removed' is also used when a map
        appears more/less often than before. If only the order changed, a single object with
        Status 'Reordered' is returned.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Position = 0)]
        [AllowEmptyCollection()]
        [AllowNull()]
        [object[]]$ReferenceRotation,

        [Parameter(Position = 1)]
        [AllowEmptyCollection()]
        [AllowNull()]
        [object[]]$DifferenceRotation
    )

    $reference = @($ReferenceRotation | Where-Object { $null -ne $_ })
    $difference = @($DifferenceRotation | Where-Object { $null -ne $_ })

    $keys = New-Object -TypeName System.Collections.Generic.List[string]
    foreach ($entry in @($difference) + @($reference)) {
        if (-not ($keys -contains $entry.Map)) { $keys.Add($entry.Map) }
    }

    $changes = foreach ($key in $keys) {
        $oldEntries = @($reference | Where-Object { $_.Map -eq $key })
        $newEntries = @($difference | Where-Object { $_.Map -eq $key })
        $oldTickets = @($oldEntries | ForEach-Object { '{0} - {1}' -f $_.TicketsA, $_.TicketsB })
        $newTickets = @($newEntries | ForEach-Object { '{0} - {1}' -f $_.TicketsA, $_.TicketsB })

        $status = $null
        if ($newEntries.Count -gt $oldEntries.Count) { $status = 'Added' }
        elseif ($newEntries.Count -lt $oldEntries.Count) { $status = 'Removed' }
        elseif ((@($oldTickets | Sort-Object) -join '|') -ne (@($newTickets | Sort-Object) -join '|')) { $status = 'Modified' }

        if ($status) {
            [pscustomobject]@{
                Map        = $key
                Status     = $status
                OldCount   = $oldEntries.Count
                NewCount   = $newEntries.Count
                OldTickets = (@($oldTickets | Select-Object -Unique) -join ', ')
                NewTickets = (@($newTickets | Select-Object -Unique) -join ', ')
            }
        }
    }

    $changes = @($changes)
    if ($changes.Count -gt 0) { return $changes }

    $oldSequence = @($reference | ForEach-Object { '{0} {1} {2}' -f $_.Map, $_.TicketsA, $_.TicketsB }) -join ' '
    $newSequence = @($difference | ForEach-Object { '{0} {1} {2}' -f $_.Map, $_.TicketsA, $_.TicketsB }) -join ' '
    if ($oldSequence -ne $newSequence) {
        [pscustomobject]@{ Map = $null; Status = 'Reordered'; OldCount = 0; NewCount = 0; OldTickets = ''; NewTickets = '' }
    }
}

function Get-MapDisplayName {
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [string]$Map,

        [hashtable]$MapName = $script:DefaultMapNames
    )
    $name = $MapName[$Map]
    if ($name) { return $name }
    return $Map
}

function Format-MapChangeLog {
    <#
    .SYNOPSIS
        Builds the Discord markdown for map rotation changes.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [AllowEmptyCollection()]
        [AllowNull()]
        [object[]]$Change,

        [hashtable]$MapName = $script:DefaultMapNames
    )

    $added = New-Object -TypeName System.Collections.Generic.List[string]
    $removed = New-Object -TypeName System.Collections.Generic.List[string]
    $modified = New-Object -TypeName System.Collections.Generic.List[string]
    $reordered = $false

    foreach ($item in @($Change)) {
        if ($null -eq $item) { continue }
        if ($item.Status -eq 'Reordered') { $reordered = $true; continue }
        $name = Get-MapDisplayName -Map $item.Map -MapName $MapName

        switch ($item.Status) {
            'Added' {
                $line = "- $name ($($item.NewTickets))"
                if ($item.OldCount -gt 0) {
                    $line += ' - now {0} in the rotation (was {1})' -f (Get-PluralText $item.NewCount 'time' 'times'), $item.OldCount
                }
                elseif ($item.NewCount -gt 1) {
                    $line += ' - {0} in the rotation' -f (Get-PluralText $item.NewCount 'time' 'times')
                }
                $added.Add($line)
            }
            'Removed' {
                $line = "- $name ($($item.OldTickets))"
                if ($item.NewCount -gt 0) {
                    $line += ' - still {0} in the rotation' -f (Get-PluralText $item.NewCount 'time' 'times')
                }
                $removed.Add($line)
            }
            'Modified' {
                $modified.Add("- $($name): __$($item.NewTickets)__ ~~($($item.OldTickets))~~")
            }
        }
    }

    $sections = New-Object -TypeName System.Collections.Generic.List[string]
    if ($added.Count -gt 0) { $sections.Add("The following maps were added:`n" + ($added -join "`n")) }
    if ($removed.Count -gt 0) { $sections.Add("The following maps were removed:`n" + ($removed -join "`n")) }
    if ($modified.Count -gt 0) { $sections.Add("The tickets of the following maps were changed:`n" + ($modified -join "`n")) }
    if ($reordered) { $sections.Add('The order of the map rotation was changed.') }
    return ($sections -join "`n")
}

function Get-DefaultMapName {
    <#
    .SYNOPSIS
        Returns a copy of the built-in map short name -> full name table.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param()
    return $script:DefaultMapNames.Clone()
}

#endregion

#region Scheduling

function ConvertTo-RestartTimeOfDay {
    [CmdletBinding()]
    [OutputType([timespan])]
    param(
        [Parameter(Mandatory, Position = 0)]
        [AllowEmptyString()]
        [string]$RestartTime
    )
    $match = [regex]::Match($RestartTime, '^\s*([01]?\d|2[0-3]):([0-5]\d)\s*$')
    if (-not $match.Success) {
        throw "Invalid restart time '$RestartTime'. Use the 24h format HH:mm, e.g. 06:00."
    }
    return New-TimeSpan -Hours ([int]$match.Groups[1].Value) -Minutes ([int]$match.Groups[2].Value)
}

function Get-NextRestartTime {
    <#
    .SYNOPSIS
        Returns the next point in time (strictly after -After) matching the daily restart time.
    #>
    [CmdletBinding()]
    [OutputType([datetime])]
    param(
        [Parameter(Mandatory)]
        [string]$RestartTime,

        [datetime]$After = (Get-Date)
    )
    $candidate = $After.Date.Add((ConvertTo-RestartTimeOfDay $RestartTime))
    if ($candidate -le $After) { $candidate = $candidate.AddDays(1) }
    return $candidate
}

function Get-DueRestartAnnouncement {
    <#
    .SYNOPSIS
        Returns all announcement thresholds (minutes before restart) that have been reached
        but not announced yet. Announce once if anything is returned and mark all as done.
    #>
    [CmdletBinding()]
    [OutputType([int])]
    param(
        [Parameter(Mandatory)]
        [int]$MinutesLeft,

        [AllowEmptyCollection()]
        [int[]]$Threshold = @(),

        [AllowEmptyCollection()]
        [int[]]$AlreadyAnnounced = @()
    )
    if ($MinutesLeft -le 0) { return }
    @($Threshold | Where-Object { $MinutesLeft -le $_ -and $AlreadyAnnounced -notcontains $_ })
}

function Get-RecoveryDelay {
    <#
    .SYNOPSIS
        Exponential back-off for failed start attempts: base, 2x base, 4x base ... capped.
    #>
    [CmdletBinding()]
    [OutputType([int])]
    param(
        [Parameter(Mandatory)]
        [ValidateRange(1, [int]::MaxValue)]
        [int]$Attempt,

        [int]$BaseSeconds = 5,

        [int]$MaxSeconds = 300
    )
    $base = [math]::Max(5, $BaseSeconds)
    $delay = $base * [math]::Pow(2, [math]::Min($Attempt - 1, 16))
    return [int][math]::Min([math]::Max($MaxSeconds, $base), $delay)
}

#endregion

#region Configuration

function Get-DefaultLauncherConfig {
    <#
    .SYNOPSIS
        Returns a fresh object with all default settings of launcher.config.json.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param()
    return ($script:DefaultConfigJson | ConvertFrom-Json)
}

function Test-ConfigPathMatch {
    [CmdletBinding()]
    [OutputType([bool])]
    param([string]$Path, [string[]]$Pattern)
    foreach ($item in @($Pattern)) {
        if ($Path -like $item) { return $true }
    }
    return $false
}

function Merge-LauncherConfig {
    <#
    .SYNOPSIS
        Adds all settings that exist in -Source but not in -Target (recursively) without
        changing existing values. Writes a warning for unknown settings in -Target.
    .OUTPUTS
        The (modified) target object.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [psobject]$Source,

        [Parameter(Mandatory)]
        [psobject]$Target,

        [string]$Path = '',

        [string[]]$DictionaryPath = $script:ConfigDictionaryPaths,

        [string[]]$OpaquePath = $script:ConfigOpaquePaths
    )

    foreach ($property in @($Source.PSObject.Properties)) {
        $childPath = if ($Path) { "$Path.$($property.Name)" } else { $property.Name }
        $targetProperty = $Target.PSObject.Properties[$property.Name]

        if ($null -eq $targetProperty) {
            $Target | Add-Member -NotePropertyName $property.Name -NotePropertyValue $property.Value
            Write-Verbose -Message "Added new setting '$childPath'."
            continue
        }
        if (Test-ConfigPathMatch -Path $childPath -Pattern $OpaquePath) { continue }
        if ($property.Value -is [System.Management.Automation.PSCustomObject] -and
            $targetProperty.Value -is [System.Management.Automation.PSCustomObject]) {
            [void](Merge-LauncherConfig -Source $property.Value -Target $targetProperty.Value -Path $childPath -DictionaryPath $DictionaryPath -OpaquePath $OpaquePath)
        }
    }

    $isDictionary = Test-ConfigPathMatch -Path $Path -Pattern $DictionaryPath
    $isOpaque = $Path -and (Test-ConfigPathMatch -Path $Path -Pattern $OpaquePath)
    if (-not $isDictionary -and -not $isOpaque) {
        foreach ($property in @($Target.PSObject.Properties)) {
            if ($null -eq $Source.PSObject.Properties[$property.Name]) {
                $childPath = if ($Path) { "$Path.$($property.Name)" } else { $property.Name }
                Write-Warning -Message "Setting '$childPath' is unknown or deprecated and will not be used. Consider removing it from your configuration."
            }
        }
    }
    return $Target
}

function Convert-LegacyLauncherConfig {
    <#
    .SYNOPSIS
        Migrates settings of older launcher versions (e.g. the misspelled 'webookUrl').
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [psobject]$Config
    )

    $discord = Get-ConfigValue $Config 'launchOptions.discord'
    if ($null -ne $discord -and $null -ne $discord.PSObject.Properties['webookUrl']) {
        $legacyUrl = [string]$discord.webookUrl
        $current = Get-ConfigValue $discord 'webhookUrl' ''
        if ([string]::IsNullOrWhiteSpace($current) -or $current.Contains('<')) {
            if ($null -eq $discord.PSObject.Properties['webhookUrl']) {
                $discord | Add-Member -NotePropertyName 'webhookUrl' -NotePropertyValue $legacyUrl
            }
            else {
                $discord.webhookUrl = $legacyUrl
            }
        }
        $discord.PSObject.Properties.Remove('webookUrl')
        Write-Verbose -Message "Migrated setting 'launchOptions.discord.webookUrl' to 'launchOptions.discord.webhookUrl'."
    }
    return $Config
}

function Test-LauncherConfig {
    <#
    .SYNOPSIS
        Validates a (merged) launcher configuration.
    .OUTPUTS
        One string per problem. Nothing if the configuration is valid.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [psobject]$Config
    )

    if ([string]::IsNullOrWhiteSpace((Get-ConfigValue $Config 'steamFolder' ''))) {
        'steamFolder is not set.'
    }

    $game = [string](Get-ConfigValue $Config 'launchOptions.game' '')
    $gameConfig = $null
    if ($game) { $gameConfig = Get-ConfigValue $Config "gameConfigs.$game" }
    if ($null -eq $gameConfig) {
        "launchOptions.game '$game' has no entry in gameConfigs."
    }
    else {
        foreach ($name in 'gameFolderSuffix', 'executable', 'appID') {
            if ([string]::IsNullOrWhiteSpace([string](Get-ConfigValue $gameConfig $name ''))) {
                "gameConfigs.$game.$name is not set."
            }
        }
    }

    $numbers = [ordered]@{
        'launchOptions.recoverAfterSeconds'               = 0
        'launchOptions.maxRecoverDelaySeconds'            = 5
        'launchOptions.startupTimeoutSeconds'             = 10
        'launchOptions.stopTimeoutSeconds'                = 1
        'launchOptions.checkIntervalSeconds'              = 5
        'launchOptions.configCheckIntervalSeconds'        = 5
        'launchOptions.notifyRecoveryFailedAfterAttempts' = 1
        'logging.retentionDays'                           = 0
    }
    foreach ($key in $numbers.Keys) {
        $value = Get-ConfigValue $Config $key
        $parsed = 0
        if ($null -ne $value -and (-not [int]::TryParse([string]$value, [ref]$parsed) -or $parsed -lt $numbers[$key])) {
            "$key must be a whole number >= $($numbers[$key]) (is '$value')."
        }
    }

    if ((Get-ConfigValue $Config 'launchOptions.autoRestart.enabled' $false) -eq $true) {
        try {
            [void](ConvertTo-RestartTimeOfDay ([string](Get-ConfigValue $Config 'launchOptions.autoRestart.restartTime' '')))
        }
        catch {
            "launchOptions.autoRestart.restartTime: $($_.Exception.Message)"
        }
        foreach ($minute in @(Get-ConfigValue $Config 'launchOptions.autoRestart.announceMinutesBefore' @())) {
            $parsed = 0
            if (-not [int]::TryParse([string]$minute, [ref]$parsed) -or $parsed -le 0) {
                "launchOptions.autoRestart.announceMinutesBefore contains '$minute' - only positive whole numbers are allowed."
            }
        }
    }

    if ((Get-ConfigValue $Config 'launchOptions.discord.enabled' $false) -eq $true) {
        $url = Get-DiscordWebhookUrl -Config $Config
        if ($url -notmatch '^https://(?:ptb\.|canary\.)?discord(?:app)?\.com/api/webhooks/\d+/[\w\-]+') {
            'Discord is enabled but launchOptions.discord.webhookUrl is not a valid Discord webhook URL.'
        }
    }
}

function Get-DiscordWebhookUrl {
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [psobject]$Config
    )
    foreach ($name in 'webhookUrl', 'webookUrl') {
        $url = [string](Get-ConfigValue $Config "launchOptions.discord.$name" '')
        if (-not [string]::IsNullOrWhiteSpace($url) -and -not $url.Contains('<')) {
            return $url.Trim()
        }
    }
    return ''
}

function Import-LauncherConfig {
    <#
    .SYNOPSIS
        Reads launcher.config.json, migrates legacy settings, fills in defaults and validates it.
        Throws with a readable message when the configuration is invalid.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [string]$Path
    )

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        throw "Configuration file '$Path' does not exist."
    }
    try {
        $config = Get-Content -LiteralPath $Path -Raw -Encoding UTF8 -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
    }
    catch {
        throw "Configuration file '$Path' is not valid JSON: $($_.Exception.Message)"
    }
    $config = Convert-LegacyLauncherConfig -Config $config
    $config = Merge-LauncherConfig -Source (Get-DefaultLauncherConfig) -Target $config -WarningAction SilentlyContinue

    $problems = @(Test-LauncherConfig -Config $config)
    if ($problems.Count -gt 0) {
        throw ("Configuration file '$Path' is invalid:`n - " + ($problems -join "`n - "))
    }
    return $config
}

function ConvertTo-LauncherSetting {
    <#
    .SYNOPSIS
        Flattens a validated configuration into the settings object the launcher works with.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [psobject]$Config
    )

    $game = [string]$Config.launchOptions.game
    $gameConfig = Get-ConfigValue $Config "gameConfigs.$game"

    $mapNames = Get-DefaultMapName
    $translations = Get-ConfigValue $Config "additionalMapTranslations.$game"
    if ($null -ne $translations) {
        foreach ($property in $translations.PSObject.Properties) {
            $mapNames[$property.Name] = [string]$property.Value
        }
    }

    $templates = @{}
    foreach ($property in (Get-DefaultLauncherConfig).launchOptions.discord.textTemplates.PSObject.Properties) {
        $templates[$property.Name] = [string]$property.Value
    }
    $customTemplates = Get-ConfigValue $Config 'launchOptions.discord.textTemplates'
    if ($null -ne $customTemplates) {
        foreach ($property in $customTemplates.PSObject.Properties) {
            # Older configs stored line breaks as literal "\r\n"; JSON already turned them into real ones.
            $templates[$property.Name] = [string]$property.Value
        }
    }

    $announcements = @{}
    foreach ($template in $script:TemplateAnnouncement.Keys) {
        $switchName = $script:TemplateAnnouncement[$template]
        $announcements[$template] = [bool](Get-ConfigValue $Config "launchOptions.discord.announcements.$switchName" $true)
    }

    $thresholds = @(Get-ConfigValue $Config 'launchOptions.autoRestart.announceMinutesBefore' @() |
            ForEach-Object { [int]$_ } | Sort-Object -Descending -Unique)

    [pscustomobject]@{
        Game                              = $game
        SteamFolder                       = [string]$Config.steamFolder
        SteamExecutable                   = Join-Path -Path ([string]$Config.steamFolder) -ChildPath 'steam.exe'
        AppId                             = [string]$gameConfig.appID
        Executable                        = [string]$gameConfig.executable
        GameFolderSuffix                  = ([string]$gameConfig.gameFolderSuffix).Trim('\')
        DefaultArguments                  = [string](Get-ConfigValue $gameConfig 'defaultArguments' '')
        RecoverAfterSeconds               = [int]$Config.launchOptions.recoverAfterSeconds
        MaxRecoverDelaySeconds            = [int]$Config.launchOptions.maxRecoverDelaySeconds
        StartupTimeoutSeconds             = [int]$Config.launchOptions.startupTimeoutSeconds
        StopTimeoutSeconds                = [int]$Config.launchOptions.stopTimeoutSeconds
        CheckIntervalSeconds              = [int]$Config.launchOptions.checkIntervalSeconds
        ConfigCheckIntervalSeconds        = [int]$Config.launchOptions.configCheckIntervalSeconds
        NotifyRecoveryFailedAfterAttempts = [int]$Config.launchOptions.notifyRecoveryFailedAfterAttempts
        DiscordEnabled                    = ($Config.launchOptions.discord.enabled -eq $true)
        WebhookUrl                        = Get-DiscordWebhookUrl -Config $Config
        Announcements                     = $announcements
        Templates                         = $templates
        DetectMapChanges                  = ($Config.launchOptions.discord.changeDetection.maps -eq $true)
        DetectArgumentChanges             = ($Config.launchOptions.discord.changeDetection.arguments -eq $true)
        AutoRestartEnabled                = ($Config.launchOptions.autoRestart.enabled -eq $true)
        RestartTime                       = [string]$Config.launchOptions.autoRestart.restartTime
        TimeZone                          = [string](Get-ConfigValue $Config 'launchOptions.autoRestart.timeZone' '')
        AnnounceMinutesBefore             = [int[]]$thresholds
        MapNames                          = $mapNames
        ArgumentTranslations              = $script:ArgumentTranslations.Clone()
        ExcludedArguments                 = $script:ExcludedArguments
        LogDirectory                      = [string](Get-ConfigValue $Config 'logging.directory' 'logs')
        LogRetentionDays                  = [int](Get-ConfigValue $Config 'logging.retentionDays' 14)
    }
}

#endregion

#region Discord

function Get-HttpStatusCode {
    [CmdletBinding()]
    [OutputType([int])]
    param([System.Management.Automation.ErrorRecord]$ErrorRecord)
    try {
        $response = $ErrorRecord.Exception.Response
        if ($null -ne $response) { return [int]$response.StatusCode }
    }
    catch {
        Write-Verbose -Message 'Error record carries no HTTP response.'
    }
    return 0
}

function Send-DiscordWebhook {
    <#
    .SYNOPSIS
        Posts a message to a Discord webhook. Retries on rate limits and server errors.
        Never throws: returns $true on success, $false otherwise.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)]
        [string]$Uri,

        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [string]$Content,

        [ValidateRange(1, 10)]
        [int]$MaxAttempts = 3,

        [ValidateRange(1, 300)]
        [int]$TimeoutSec = 15
    )

    if ([string]::IsNullOrWhiteSpace($Content)) {
        Write-LauncherLog -Level Warning 'Discord message is empty - not sent.'
        return $false
    }
    # Discord rejects messages longer than 2000 characters.
    if ($Content.Length -gt 2000) { $Content = $Content.Substring(0, 1990) + "`n[...]" }

    $json = @{ content = $Content } | ConvertTo-Json -Compress
    $body = [System.Text.Encoding]::UTF8.GetBytes($json)

    for ($attempt = 1; $attempt -le $MaxAttempts; $attempt++) {
        try {
            Invoke-RestMethod -Uri $Uri -Method Post -Body $body -ContentType 'application/json; charset=utf-8' `
                -TimeoutSec $TimeoutSec -UseBasicParsing -ErrorAction Stop | Out-Null
            return $true
        }
        catch {
            $status = Get-HttpStatusCode -ErrorRecord $_
            if ($status -ge 400 -and $status -lt 500 -and $status -ne 429) {
                Write-LauncherLog -Level Error "Discord rejected the message (HTTP $status). Check launchOptions.discord.webhookUrl. $($_.Exception.Message)"
                return $false
            }
            Write-LauncherLog -Level Warning "Sending Discord message failed (attempt $attempt/$MaxAttempts, HTTP $status): $($_.Exception.Message)"
            if ($attempt -lt $MaxAttempts) {
                $delay = if ($status -eq 429) { 5 * $attempt } else { [int][math]::Pow(2, $attempt) }
                Start-Sleep -Seconds $delay
            }
        }
    }
    Write-LauncherLog -Level Error "Giving up sending Discord message after $MaxAttempts attempts."
    return $false
}

#endregion

#region Process handling

function Get-GameServerProcess {
    <#
    .SYNOPSIS
        Returns the running dedicated server process(es) of the configured game.
    #>
    [CmdletBinding()]
    [OutputType([System.Diagnostics.Process])]
    param(
        [Parameter(Mandatory)]
        [string]$Executable,

        [Parameter(Mandatory)]
        [string]$GameFolderSuffix
    )

    $processName = [System.IO.Path]::GetFileNameWithoutExtension($Executable)
    $pathPart = $GameFolderSuffix.Trim('\') + '\' + $Executable

    foreach ($process in @(Get-Process -Name $processName -ErrorAction SilentlyContinue)) {
        $path = $null
        try { $path = $process.Path } catch { $path = $null }
        # If the path cannot be read (other session / missing rights) the name has to suffice.
        if ([string]::IsNullOrEmpty($path) -or $path.IndexOf($pathPart, [System.StringComparison]::OrdinalIgnoreCase) -ge 0) {
            $process
        }
    }
}

function Start-GameServer {
    <#
    .SYNOPSIS
        Starts the dedicated server through steam.exe.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory)]
        [string]$SteamExecutable,

        [Parameter(Mandatory)]
        [string]$ArgumentString
    )

    if ($PSCmdlet.ShouldProcess($SteamExecutable, 'Start dedicated server')) {
        Write-LauncherLog "Launching `"$SteamExecutable`" $ArgumentString"
        Start-Process -FilePath $SteamExecutable -ArgumentList $ArgumentString -WorkingDirectory (Split-Path -Path $SteamExecutable -Parent) | Out-Null
    }
}

function Stop-GameServer {
    <#
    .SYNOPSIS
        Stops the dedicated server process(es): asks the window to close, kills it if needed.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [System.Diagnostics.Process[]]$Process,

        [int]$TimeoutSeconds = 30
    )

    foreach ($item in $Process) {
        if (-not $PSCmdlet.ShouldProcess("$($item.ProcessName) (PID $($item.Id))", 'Stop')) { continue }
        try {
            if ($item.HasExited) { continue }
            [void]$item.CloseMainWindow()
            if (-not $item.WaitForExit(5000)) {
                Stop-Process -Id $item.Id -Force -ErrorAction Stop
            }
            if (-not $item.WaitForExit($TimeoutSeconds * 1000)) {
                Write-LauncherLog -Level Warning "Process $($item.Id) did not exit within $TimeoutSeconds seconds."
            }
        }
        catch {
            Write-LauncherLog -Level Warning "Stopping process $($item.Id) failed: $($_.Exception.Message)"
        }
    }
}

function Get-LauncherMutexName {
    <#
    .SYNOPSIS
        Name of the system wide mutex that guarantees one launcher per installation directory.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [string]$Directory
    )

    $normalized = [System.IO.Path]::GetFullPath($Directory).TrimEnd('\').ToLowerInvariant()
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        $hash = $sha.ComputeHash([System.Text.Encoding]::UTF8.GetBytes($normalized))
    }
    finally {
        $sha.Dispose()
    }
    $hex = -join ($hash[0..7] | ForEach-Object { $_.ToString('x2') })
    return "Global\SWBFClassicServerLauncher-$hex"
}

function Test-LauncherRunning {
    <#
    .SYNOPSIS
        Returns $true if a launcher instance holds the mutex of the given directory.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)]
        [string]$Directory
    )

    $mutex = $null
    try {
        if ([System.Threading.Mutex]::TryOpenExisting((Get-LauncherMutexName -Directory $Directory), [ref]$mutex)) {
            $mutex.Dispose()
            return $true
        }
        return $false
    }
    catch [System.UnauthorizedAccessException] {
        # Exists, but belongs to another account (e.g. the scheduled task).
        return $true
    }
}

#endregion

Export-ModuleMember -Function @(
    'Compare-MapRotation'
    'Compare-ServerArgument'
    'Convert-LegacyLauncherConfig'
    'ConvertFrom-MapRotationString'
    'ConvertFrom-ServerArgumentString'
    'ConvertTo-LauncherSetting'
    'ConvertTo-RestartTimeOfDay'
    'Format-ArgumentChangeLog'
    'Format-MapChangeLog'
    'Format-MessageTemplate'
    'Get-ConfigValue'
    'Get-DefaultLauncherConfig'
    'Get-DefaultMapName'
    'Get-DiscordWebhookUrl'
    'Get-DueRestartAnnouncement'
    'Get-GameServerProcess'
    'Get-LaunchArgumentString'
    'Get-LauncherMutexName'
    'Get-MapDisplayName'
    'Get-NextRestartTime'
    'Get-RecoveryDelay'
    'Get-ServerNameFromArgument'
    'Import-LauncherConfig'
    'Initialize-LauncherLog'
    'Merge-LauncherConfig'
    'Protect-LauncherSecret'
    'Read-LauncherTextFile'
    'Send-DiscordWebhook'
    'Split-LauncherToken'
    'Start-GameServer'
    'Stop-GameServer'
    'Test-LauncherConfig'
    'Test-LauncherRunning'
    'Write-LauncherLog'
)
