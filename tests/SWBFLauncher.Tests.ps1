#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.5.0' }

BeforeAll {
    $script:SrcDirectory = Join-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -ChildPath 'src'
    Import-Module -Name (Join-Path -Path $script:SrcDirectory -ChildPath 'SWBFLauncher.psm1') -Force
}

AfterAll {
    Remove-Module -Name SWBFLauncher -Force -ErrorAction SilentlyContinue
}

Describe 'ConvertFrom-ServerArgumentString' {
    It 'parses flags, values, multi value arguments and quoted values' {
        $result = ConvertFrom-ServerArgumentString '/win /resolution 320 240 /gamename "My Server" /bots 30'
        $result['win'] | Should -Be ''
        $result['resolution'] | Should -Be '320 240'
        $result['gamename'] | Should -Be '"My Server"'
        $result['bots'] | Should -Be '30'
        @($result.Keys) | Should -Be @('win', 'resolution', 'gamename', 'bots')
    }

    It 'returns an empty dictionary for empty input' {
        (ConvertFrom-ServerArgumentString '').Count | Should -Be 0
    }

    It 'uses the last value of duplicated arguments' {
        (ConvertFrom-ServerArgumentString '/playercount 1 /playercount 0')['playercount'] | Should -Be '0'
    }
}

Describe 'Get-ServerNameFromArgument' {
    It 'returns the game name' {
        Get-ServerNameFromArgument '/win /gamename MyHothOnly-Server /bots 30' | Should -Be 'MyHothOnly-Server'
    }
    It 'removes quotes' {
        Get-ServerNameFromArgument '/gamename "My Server"' | Should -Be 'My Server'
    }
    It 'returns unknown without /gamename' {
        Get-ServerNameFromArgument '/win' | Should -Be 'unknown'
    }
}

Describe 'Compare-ServerArgument' {
    It 'reports an argument only present in the new config as Added' {
        $change = @(Compare-ServerArgument -ReferenceArguments '/win' -DifferenceArguments '/win /noteamdamage')
        $change.Count | Should -Be 1
        $change[0].Name | Should -Be 'noteamdamage'
        $change[0].Status | Should -Be 'Added'
    }

    It 'reports an argument only present in the old config as Removed' {
        $change = @(Compare-ServerArgument -ReferenceArguments '/win /bots 30' -DifferenceArguments '/win')
        $change.Count | Should -Be 1
        $change[0].Status | Should -Be 'Removed'
        $change[0].OldValue | Should -Be '30'
    }

    It 'reports changed values as Modified with old and new value' {
        $change = @(Compare-ServerArgument -ReferenceArguments '/bots 30' -DifferenceArguments '/bots 20')
        $change[0].Status | Should -Be 'Modified'
        $change[0].OldValue | Should -Be '30'
        $change[0].NewValue | Should -Be '20'
    }

    It 'never reports excluded arguments like the admin password' {
        @(Compare-ServerArgument -ReferenceArguments '/adminpw a' -DifferenceArguments '/adminpw b').Count | Should -Be 0
    }

    It 'reports nothing for identical arguments' {
        @(Compare-ServerArgument -ReferenceArguments '/win /bots 30' -DifferenceArguments '/win  /bots 30').Count | Should -Be 0
    }
}

Describe 'Format-ArgumentChangeLog' {
    It 'describes added, removed and modified arguments correctly' {
        $changes = @(Compare-ServerArgument -ReferenceArguments '/noaim /bots 30 /tps 30' -DifferenceArguments '/bots 20 /noteamdamage /playerlimit 32')
        $text = Format-ArgumentChangeLog -Change $changes
        $text | Should -Match ([regex]::Escape('- **No AIM Assist** disabled'))
        $text | Should -Match ([regex]::Escape('- **Bots per Team** changed from ~~30~~ to __20__'))
        $text | Should -Match ([regex]::Escape('- **Ticks per second** removed (was __30__)'))
        $text | Should -Match ([regex]::Escape('- **No Team Damage** enabled'))
        $text | Should -Match ([regex]::Escape('- **Max Players** set to __32__'))
    }

    It 'ignores arguments without translation' {
        $changes = @(Compare-ServerArgument -ReferenceArguments '/resolution 320 240' -DifferenceArguments '/resolution 640 480')
        Format-ArgumentChangeLog -Change $changes | Should -BeNullOrEmpty
    }

    It 'accepts an empty change list' {
        Format-ArgumentChangeLog -Change @() | Should -BeNullOrEmpty
    }
}

Describe 'ConvertFrom-MapRotationString' {
    It 'parses map entries' {
        $entries = @(ConvertFrom-MapRotationString 'hot1i 1000 1000 tat2r 500 250')
        $entries.Count | Should -Be 2
        $entries[1].Map | Should -Be 'tat2r'
        $entries[1].TicketsA | Should -Be 500
        $entries[1].TicketsB | Should -Be 250
    }

    It 'rejects incomplete entries' {
        { ConvertFrom-MapRotationString 'hot1i 1000' } | Should -Throw '*groups*'
    }

    It 'rejects non numeric tickets' {
        { ConvertFrom-MapRotationString 'hot1i 1000 abc' } | Should -Throw '*must be numbers*'
    }

    It 'rejects an empty rotation' {
        { ConvertFrom-MapRotationString '' } | Should -Throw '*empty*'
    }
}

Describe 'Compare-MapRotation' {
    BeforeAll {
        function ConvertTo-Rotation([string]$Text) { @(ConvertFrom-MapRotationString $Text) }
    }

    It 'reports a map removed from the config as Removed (regression: was announced as added)' {
        $old = ConvertTo-Rotation 'hot1i 1000 1000 tat2r 500 500'
        $new = ConvertTo-Rotation 'hot1i 1000 1000'
        $change = @(Compare-MapRotation -ReferenceRotation $old -DifferenceRotation $new)
        $change.Count | Should -Be 1
        $change[0].Map | Should -Be 'tat2r'
        $change[0].Status | Should -Be 'Removed'
        $change[0].NewCount | Should -Be 0
    }

    It 'reports a map added to the config as Added' {
        $change = @(Compare-MapRotation -ReferenceRotation (ConvertTo-Rotation 'hot1i 1000 1000') -DifferenceRotation (ConvertTo-Rotation 'hot1i 1000 1000 end1a 300 300'))
        $change.Count | Should -Be 1
        $change[0].Map | Should -Be 'end1a'
        $change[0].Status | Should -Be 'Added'
        $change[0].NewTickets | Should -Be '300 - 300'
    }

    It 'reports additional occurrences of a map with the new count' {
        $change = @(Compare-MapRotation -ReferenceRotation (ConvertTo-Rotation 'hot1i 1000 1000') -DifferenceRotation (ConvertTo-Rotation 'hot1i 1000 1000 hot1i 1000 1000'))
        $change[0].Status | Should -Be 'Added'
        $change[0].OldCount | Should -Be 1
        $change[0].NewCount | Should -Be 2
    }

    It 'reports changed tickets as Modified' {
        $change = @(Compare-MapRotation -ReferenceRotation (ConvertTo-Rotation 'hot1i 500 500') -DifferenceRotation (ConvertTo-Rotation 'hot1i 1000 1000'))
        $change[0].Status | Should -Be 'Modified'
        $change[0].OldTickets | Should -Be '500 - 500'
        $change[0].NewTickets | Should -Be '1000 - 1000'
    }

    It 'reports a pure order change as Reordered' {
        $change = @(Compare-MapRotation -ReferenceRotation (ConvertTo-Rotation 'hot1i 1 1 end1a 2 2') -DifferenceRotation (ConvertTo-Rotation 'end1a 2 2 hot1i 1 1'))
        $change.Count | Should -Be 1
        $change[0].Status | Should -Be 'Reordered'
    }

    It 'reports nothing for identical rotations' {
        @(Compare-MapRotation -ReferenceRotation (ConvertTo-Rotation 'hot1i 1 1') -DifferenceRotation (ConvertTo-Rotation 'hot1i 1 1')).Count | Should -Be 0
    }
}

Describe 'Format-MapChangeLog' {
    BeforeAll {
        function Get-MapLog([string]$Old, [string]$New) {
            $changes = @(Compare-MapRotation -ReferenceRotation @(ConvertFrom-MapRotationString $Old) -DifferenceRotation @(ConvertFrom-MapRotationString $New))
            Format-MapChangeLog -Change $changes
        }
    }

    It 'announces a removed map as removed and not as added' {
        $text = Get-MapLog 'hot1i 1000 1000 tat2r 500 500' 'hot1i 1000 1000'
        $text | Should -Match 'maps were removed'
        $text | Should -Match ([regex]::Escape('- Tatooine: Mos Eisley CW (500 - 500)'))
        $text | Should -Not -Match 'added'
    }

    It 'announces an added map as added and not as removed' {
        $text = Get-MapLog 'hot1i 1000 1000' 'hot1i 1000 1000 end1a 300 300'
        $text | Should -Match 'maps were added'
        $text | Should -Match ([regex]::Escape('- Endor: Bunker (300 - 300)'))
        $text | Should -Not -Match 'removed'
    }

    It 'states the count per map, not the count of another map' {
        $text = Get-MapLog 'hot1i 1 1 end1a 2 2 end1a 2 2' 'hot1i 1 1 end1a 2 2'
        $text | Should -Match ([regex]::Escape('- Endor: Bunker (2 - 2) - still 1 time in the rotation'))
    }

    It 'shows old and new tickets for modified maps' {
        $text = Get-MapLog 'hot1i 500 500' 'hot1i 1000 1000'
        $text | Should -Match ([regex]::Escape('- Hoth: Echo Base: __1000 - 1000__ ~~(500 - 500)~~'))
    }

    It 'uses custom map translations and falls back to the short name' {
        $changes = @(Compare-MapRotation -ReferenceRotation @() -DifferenceRotation @(ConvertFrom-MapRotationString 'custom1 5 5 other 1 1'))
        $text = Format-MapChangeLog -Change $changes -MapName @{ custom1 = 'My Custom Map' }
        $text | Should -Match 'My Custom Map \(5 - 5\)'
        $text | Should -Match '- other \(1 - 1\)'
    }

    It 'resolves the Jabba''s Palace GCW short name (had a trailing space before)' {
        Get-MapDisplayName -Map 'tat3a' | Should -Be "Tatooine: Jabba's Palace GCW"
    }
}

Describe 'Format-MessageTemplate' {
    It 'replaces placeholders literally (no regex side effects)' {
        Format-MessageTemplate -Template 'Server `{serverName}` in {m} minutes' -Value @{ serverName = 'A$1 (test)'; m = 5 } |
            Should -Be 'Server `A$1 (test)` in 5 minutes'
    }
    It 'keeps unknown placeholders' {
        Format-MessageTemplate -Template '{a} {b}' -Value @{ a = 1 } | Should -Be '1 {b}'
    }
}

Describe 'Get-NextRestartTime' {
    It 'returns today if the time is still ahead' {
        Get-NextRestartTime -RestartTime '06:00' -After ([datetime]'2026-12-15 05:00') | Should -Be ([datetime]'2026-12-15 06:00')
    }
    It 'returns tomorrow if the time has passed' {
        Get-NextRestartTime -RestartTime '06:00' -After ([datetime]'2026-12-15 06:00') | Should -Be ([datetime]'2026-12-16 06:00')
    }
    It 'rejects invalid times' {
        { Get-NextRestartTime -RestartTime '25:00' } | Should -Throw '*Invalid restart time*'
    }
}

Describe 'Get-DueRestartAnnouncement' {
    It 'returns nothing before the first threshold' {
        @(Get-DueRestartAnnouncement -MinutesLeft 61 -Threshold 60, 30).Count | Should -Be 0
    }
    It 'returns all reached thresholds that were not announced yet' {
        @(Get-DueRestartAnnouncement -MinutesLeft 25 -Threshold 60, 30, 15 -AlreadyAnnounced 60) | Should -Be @(30)
    }
    It 'returns nothing once the restart time is reached' {
        @(Get-DueRestartAnnouncement -MinutesLeft 0 -Threshold 60, 1).Count | Should -Be 0
    }
}

Describe 'Get-RecoveryDelay' {
    It 'doubles the delay per attempt up to the maximum' {
        Get-RecoveryDelay -Attempt 1 -BaseSeconds 10 -MaxSeconds 60 | Should -Be 10
        Get-RecoveryDelay -Attempt 2 -BaseSeconds 10 -MaxSeconds 60 | Should -Be 20
        Get-RecoveryDelay -Attempt 10 -BaseSeconds 10 -MaxSeconds 60 | Should -Be 60
    }
}

Describe 'Get-LaunchArgumentString' {
    It 'builds the steam command line' {
        Get-LaunchArgumentString -AppId '1058020' -ServerArguments '/win /bots 3' -MapRotation 'hot1i 1 1' |
            Should -Be '-silent -applaunch 1058020 /win /bots 3 hot1i 1 1'
    }
    It 'prepends missing default arguments of the game' {
        Get-LaunchArgumentString -AppId '2446550' -ServerArguments '/win' -MapRotation 'hot1i 1 1' -DefaultArguments '/bf1' |
            Should -Be '-silent -applaunch 2446550 /bf1 /win hot1i 1 1'
    }
    It 'does not duplicate default arguments' {
        Get-LaunchArgumentString -AppId '2446550' -ServerArguments '/bf1 /win' -MapRotation 'hot1i 1 1' -DefaultArguments '/bf1' |
            Should -Be '-silent -applaunch 2446550 /bf1 /win hot1i 1 1'
    }
}

Describe 'Read-LauncherTextFile' {
    It 'joins lines and ignores comments and empty lines' {
        $file = Join-Path -Path $TestDrive -ChildPath 'maps.config'
        Set-Content -LiteralPath $file -Value @('# my rotation', 'hot1i 1000 1000', '', '   end1a  500 500  ')
        Read-LauncherTextFile -Path $file | Should -Be 'hot1i 1000 1000 end1a 500 500'
    }
    It 'throws for missing files' {
        { Read-LauncherTextFile -Path (Join-Path -Path $TestDrive -ChildPath 'missing.config') } | Should -Throw '*does not exist*'
    }
}

Describe 'Protect-LauncherSecret' {
    It 'masks the admin password and the webhook token' {
        $text = Protect-LauncherSecret '/adminpw secret123 /bots 3 https://discord.com/api/webhooks/123/abc-DEF_x'
        $text | Should -Not -Match 'secret123'
        $text | Should -Not -Match 'abc-DEF_x'
        $text | Should -Match '/adminpw \*\*\*'
        $text | Should -Match 'webhooks/123/\*\*\*'
    }
}

Describe 'Configuration' {
    BeforeAll {
        $script:ShippedConfigPath = Join-Path -Path $script:SrcDirectory -ChildPath 'launcher.config.json'
        function Get-ShippedConfig { Get-Content -LiteralPath $script:ShippedConfigPath -Raw | ConvertFrom-Json }
    }

    It 'ships a launcher.config.json with exactly the default settings' {
        $shipped = Get-ShippedConfig
        $before = $shipped | ConvertTo-Json -Depth 20 -Compress
        $merged = Merge-LauncherConfig -Source (Get-DefaultLauncherConfig) -Target $shipped -WarningVariable warnings -WarningAction SilentlyContinue
        ($merged | ConvertTo-Json -Depth 20 -Compress) | Should -Be $before
        $warnings | Should -BeNullOrEmpty
    }

    It 'ships a valid launcher.config.json' {
        @(Test-LauncherConfig -Config (Get-ShippedConfig)) | Should -BeNullOrEmpty
    }

    It 'adds new settings but keeps existing values' {
        $target = [pscustomobject]@{ steamFolder = 'D:\Steam'; launchOptions = [pscustomobject]@{ recoverAfterSeconds = 42 } }
        $merged = Merge-LauncherConfig -Source (Get-DefaultLauncherConfig) -Target $target -WarningAction SilentlyContinue
        $merged.steamFolder | Should -Be 'D:\Steam'
        $merged.launchOptions.recoverAfterSeconds | Should -Be 42
        $merged.launchOptions.startupTimeoutSeconds | Should -Be 180
        $merged.launchOptions.discord.textTemplates.serverRecoveryFailed | Should -Not -BeNullOrEmpty
    }

    It 'does not inject entries into user map translations and does not warn about them' {
        $source = [pscustomobject]@{ additionalMapTranslations = [pscustomobject]@{ classic = [pscustomobject]@{ sample = 'Sample' } } }
        $target = [pscustomobject]@{ additionalMapTranslations = [pscustomobject]@{ classic = [pscustomobject]@{ mine = 'My Map' }; bf2 = [pscustomobject]@{} } }
        $merged = Merge-LauncherConfig -Source $source -Target $target -WarningVariable warnings -WarningAction SilentlyContinue
        @($merged.additionalMapTranslations.classic.PSObject.Properties.Name) | Should -Be @('mine')
        $warnings | Should -BeNullOrEmpty
    }

    It 'warns about unknown settings' {
        $target = [pscustomobject]@{ launchOptions = [pscustomobject]@{ typoSetting = 1 } }
        [void](Merge-LauncherConfig -Source (Get-DefaultLauncherConfig) -Target $target -WarningVariable warnings -WarningAction SilentlyContinue)
        "$warnings" | Should -Match 'launchOptions.typoSetting'
    }

    It 'migrates the misspelled webookUrl to webhookUrl' {
        $config = '{ "launchOptions": { "discord": { "webookUrl": "https://discord.com/api/webhooks/1/abc" } } }' | ConvertFrom-Json
        $config = Convert-LegacyLauncherConfig -Config $config
        $config.launchOptions.discord.webhookUrl | Should -Be 'https://discord.com/api/webhooks/1/abc'
        $config.launchOptions.discord.PSObject.Properties['webookUrl'] | Should -BeNullOrEmpty
    }

    It 'reports invalid settings' {
        $config = Get-DefaultLauncherConfig
        $config.launchOptions.game = 'unknownGame'
        $config.launchOptions.autoRestart.restartTime = '6 Uhr'
        $config.launchOptions.discord.enabled = $true
        $problems = @(Test-LauncherConfig -Config $config)
        "$problems" | Should -Match 'unknownGame'
        "$problems" | Should -Match 'restartTime'
        "$problems" | Should -Match 'webhook'
    }

    It 'imports an old style config (v1.0.x) without errors' {
        $file = Join-Path -Path $TestDrive -ChildPath 'launcher.config.json'
        @'
{
    "steamFolder": "C:\\Gaming\\Steam",
    "additionalMapTranslations": { "classic": { "test1": "test1 map" }, "classicCollection": {} },
    "gameConfigs": {
        "classic": { "gameFolderSuffix": "Star Wars Battlefront (Classic 2004)\\GameData", "executable": "Battlefront.exe", "appID": "1058020" }
    },
    "launchOptions": {
        "recoverAfterSeconds": 5,
        "game": "classic",
        "discord": {
            "enabled": true,
            "webookUrl": "https://discord.com/api/webhooks/1234567890/abcdef",
            "announcements": { "serverCrash": true, "serverRestart": false, "configChange": true },
            "textTemplates": { "serverCrash": "Custom crash {serverName}" },
            "changeDetection": { "maps": true, "arguments": false }
        },
        "autoRestart": { "enabled": true, "restartTime": "15:52", "timeZone": "CET" }
    }
}
'@ | Set-Content -LiteralPath $file
        $settings = ConvertTo-LauncherSetting -Config (Import-LauncherConfig -Path $file)
        $settings.WebhookUrl | Should -Be 'https://discord.com/api/webhooks/1234567890/abcdef'
        $settings.Templates['serverCrash'] | Should -Be 'Custom crash {serverName}'
        $settings.Templates['serverRecoveryFailed'] | Should -Not -BeNullOrEmpty
        $settings.Announcements['serverRestart'] | Should -BeFalse
        $settings.Announcements['serverRestartingNow'] | Should -BeFalse
        $settings.Announcements['serverRecovered'] | Should -BeTrue
        $settings.DetectArgumentChanges | Should -BeFalse
        $settings.MapNames['test1'] | Should -Be 'test1 map'
        $settings.AnnounceMinutesBefore | Should -Be @(60, 30, 15, 10, 5, 1)
        $settings.SteamExecutable | Should -Be 'C:\Gaming\Steam\steam.exe'
    }

    It 'throws a readable error for broken JSON' {
        $file = Join-Path -Path $TestDrive -ChildPath 'broken.json'
        Set-Content -LiteralPath $file -Value '{ "steamFolder": '
        { Import-LauncherConfig -Path $file } | Should -Throw '*not valid JSON*'
    }
}

Describe 'Send-DiscordWebhook' {
    BeforeAll {
        Mock -ModuleName SWBFLauncher -CommandName Start-Sleep -MockWith { }
        Mock -ModuleName SWBFLauncher -CommandName Write-LauncherLog -MockWith { }
    }

    It 'posts the message as JSON and returns $true' {
        Mock -ModuleName SWBFLauncher -CommandName Invoke-RestMethod -MockWith { }
        Send-DiscordWebhook -Uri 'https://discord.com/api/webhooks/1/x' -Content "H$([char]0xE4)llo" | Should -BeTrue
        Should -Invoke -ModuleName SWBFLauncher -CommandName Invoke-RestMethod -Times 1 -Exactly -ParameterFilter {
            $Method -eq 'Post' -and [System.Text.Encoding]::UTF8.GetString($Body) -eq "{`"content`":`"H$([char]0xE4)llo`"}"
        }
    }

    It 'uses basic parsing so Windows PowerShell 5.1 never asks about Internet Explorer (regression: blocked the restart)' {
        Mock -ModuleName SWBFLauncher -CommandName Invoke-RestMethod -MockWith { }
        [void](Send-DiscordWebhook -Uri 'https://discord.com/api/webhooks/1/x' -Content 'test')
        Should -Invoke -ModuleName SWBFLauncher -CommandName Invoke-RestMethod -Times 1 -Exactly -ParameterFilter {
            $UseBasicParsing -and $TimeoutSec -gt 0
        }
    }

    It 'truncates messages longer than 2000 characters' {
        Mock -ModuleName SWBFLauncher -CommandName Invoke-RestMethod -MockWith { }
        Send-DiscordWebhook -Uri 'https://discord.com/api/webhooks/1/x' -Content ('x' * 3000) | Should -BeTrue
        Should -Invoke -ModuleName SWBFLauncher -CommandName Invoke-RestMethod -Times 1 -Exactly -ParameterFilter {
            ([System.Text.Encoding]::UTF8.GetString($Body) | ConvertFrom-Json).content.Length -le 2000
        }
    }

    It 'retries on errors and returns $false without throwing' {
        Mock -ModuleName SWBFLauncher -CommandName Invoke-RestMethod -MockWith { throw 'network down' }
        Send-DiscordWebhook -Uri 'https://discord.com/api/webhooks/1/x' -Content 'test' -MaxAttempts 3 | Should -BeFalse
        Should -Invoke -ModuleName SWBFLauncher -CommandName Invoke-RestMethod -Times 3 -Exactly
    }
}

Describe 'Web requests' {
    It 'every Invoke-WebRequest / Invoke-RestMethod call in src uses -UseBasicParsing' {
        $files = Get-ChildItem -Path $script:SrcDirectory -Include '*.ps1', '*.psm1' -Recurse
        $calls = foreach ($file in $files) {
            $ast = [System.Management.Automation.Language.Parser]::ParseFile($file.FullName, [ref]$null, [ref]$null)
            $ast.FindAll({
                    param($node)
                    $node -is [System.Management.Automation.Language.CommandAst] -and
                    @('Invoke-WebRequest', 'Invoke-RestMethod', 'iwr', 'irm', 'curl', 'wget') -contains $node.GetCommandName()
                }, $true)
        }
        @($calls).Count | Should -BeGreaterThan 0
        foreach ($call in $calls) {
            $call.Extent.Text | Should -Match '-UseBasicParsing' -Because "line $($call.Extent.StartLineNumber) in $($call.Extent.File)"
        }
    }
}

Describe 'Get-LauncherMutexName' {
    It 'is stable for the same directory regardless of case and trailing slash' {
        Get-LauncherMutexName -Directory 'C:\SWBF\Launcher' | Should -Be (Get-LauncherMutexName -Directory 'c:\swbf\launcher\')
    }
    It 'differs between directories' {
        Get-LauncherMutexName -Directory 'C:\A' | Should -Not -Be (Get-LauncherMutexName -Directory 'C:\B')
    }
}
