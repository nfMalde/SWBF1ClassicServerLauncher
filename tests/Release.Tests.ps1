#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.5.0' }

BeforeAll {
    $script:RepoRoot = Split-Path -Path $PSScriptRoot -Parent
    $script:Scripts = Join-Path -Path $script:RepoRoot -ChildPath '.scripts'
    # Keep GitHub Actions outputs of the scripts out of the real job output.
    $script:SavedGithubOutput = $env:GITHUB_OUTPUT
    $env:GITHUB_OUTPUT = $null
}

AfterAll {
    $env:GITHUB_OUTPUT = $script:SavedGithubOutput
}

Describe 'Release version' {
    BeforeAll {
        $script:CreateVersion = Join-Path -Path $script:Scripts -ChildPath 'createVersion.ps1'
        $script:Changelog = Join-Path -Path $TestDrive -ChildPath 'CHANGELOG.md'
        Set-Content -LiteralPath $script:Changelog -Value "## Changelog`n`n### v2.0.0`n* New`n`n### v1.0.4`n* Fix`n`n### v1.1.0`n* Minor`n`n### v1.0.3`n* Old"
        $script:Tags = @('v1.0.0', 'v1.0.3', 'v1.0.10-beta.1', 'other')
    }

    It 'bumps <Bump> from the highest release tag to <Expected>' -TestCases @(
        @{ Bump = 'patch'; Expected = '1.0.4' }
        @{ Bump = 'minor'; Expected = '1.1.0' }
        @{ Bump = 'major'; Expected = '2.0.0' }
    ) {
        $result = & $script:CreateVersion -Bump $Bump -ExistingTags $script:Tags -ChangelogFile $script:Changelog
        $result.Version | Should -Be $Expected
        $result.Tag | Should -Be "v$Expected"
        $result.Prerelease | Should -BeFalse
        $result.LatestRelease | Should -Be '1.0.3'
    }

    It 'appends a beta suffix for a prerelease and uses the notes of the base version' {
        $result = & $script:CreateVersion -Bump major -Prerelease -RunNumber 42 -ExistingTags $script:Tags -ChangelogFile $script:Changelog
        $result.Version | Should -Be '2.0.0-beta.42'
        $result.Prerelease | Should -BeTrue
        $result.NotesVersion | Should -Be '2.0.0'
    }

    It 'uses an explicit version as it is' {
        $result = & $script:CreateVersion -Version 'v2.0.0' -Bump patch -ExistingTags $script:Tags -ChangelogFile $script:Changelog
        $result.Version | Should -Be '2.0.0'
    }

    It 'starts at 0.0.1 without any release tag' {
        Set-Content -LiteralPath $script:Changelog -Value "### v0.0.1`n* First" -Force
        try {
            (& $script:CreateVersion -ExistingTags @() -ChangelogFile $script:Changelog).Version | Should -Be '0.0.1'
        }
        finally {
            Set-Content -LiteralPath $script:Changelog -Value "## Changelog`n`n### v2.0.0`n* New`n`n### v1.0.4`n* Fix`n`n### v1.1.0`n* Minor`n`n### v1.0.3`n* Old" -Force
        }
    }

    It 'refuses an existing tag' {
        { & $script:CreateVersion -Version '1.0.3' -ExistingTags $script:Tags -ChangelogFile $script:Changelog } | Should -Throw '*already exists*'
    }

    It 'refuses a version without CHANGELOG section' {
        { & $script:CreateVersion -Version '3.0.0' -ExistingTags $script:Tags -ChangelogFile $script:Changelog } | Should -Throw '*no section*'
    }

    It 'refuses an invalid version' {
        { & $script:CreateVersion -Version '2.0' -ExistingTags $script:Tags -ChangelogFile $script:Changelog } | Should -Throw '*not a valid SemVer*'
    }

    It 'reads the CHANGELOG of this repository by default' {
        $result = & $script:CreateVersion -Bump major -ExistingTags @('v1.0.0', 'v1.0.1', 'v1.0.2', 'v1.0.3')
        $result.Version | Should -Be '2.0.0'
    }
}

Describe 'Release tooling' {

    It 'extracts release notes of a version and stops at the next version' {
        $changelog = Join-Path -Path $TestDrive -ChildPath 'CHANGELOG.md'
        Set-Content -LiteralPath $changelog -Value "## Changelog`n`n### v2.0.0`n* New thing`n`n### v1.0.0`n* Old thing"
        $notes = & (Join-Path -Path $script:Scripts -ChildPath 'parseChanges.ps1') -Version 'v2.0.0' -ChangelogFile $changelog
        $notes | Should -Match 'New thing'
        $notes | Should -Not -Match 'Old thing'
        $last = & (Join-Path -Path $script:Scripts -ChildPath 'parseChanges.ps1') -Version '1.0.0' -ChangelogFile $changelog
        $last | Should -Match 'Old thing'
    }

    It 'has release notes for the newest CHANGELOG version' {
        $changelog = Get-Content -LiteralPath (Join-Path -Path $script:RepoRoot -ChildPath 'CHANGELOG.md') -Raw
        $version = [regex]::Match($changelog, '(?m)^###\s+v(\d+\.\d+\.\d+)\s*$').Groups[1].Value
        $version | Should -Not -BeNullOrEmpty
        $notes = & (Join-Path -Path $script:Scripts -ChildPath 'parseChanges.ps1') -Version $version
        ($notes -split "`n" | Where-Object { $_ -match '^\s*[\*\-] ' }).Count | Should -BeGreaterThan 0
    }

    It 'builds a release zip with all files' {
        $zip = & (Join-Path -Path $script:Scripts -ChildPath 'createRelease.ps1') -Version '9.9.9' -OutputFolder (Join-Path -Path $TestDrive -ChildPath 'release')
        Test-Path -LiteralPath $zip | Should -BeTrue
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        $archive = [System.IO.Compression.ZipFile]::OpenRead($zip)
        try {
            $names = @($archive.Entries | ForEach-Object { $_.FullName -replace '\\', '/' })
        }
        finally {
            $archive.Dispose()
        }
        foreach ($file in 'launcher.ps1', 'SWBFLauncher.psm1', 'installOrUpdate.ps1', 'launcher.config.json', 'README.md', 'CHANGELOG.md') {
            $names | Should -Contain "SWBF1ClassicServerLauncher_9.9.9/$file"
        }
    }

    It 'builds a prerelease zip' {
        $zip = & (Join-Path -Path $script:Scripts -ChildPath 'createRelease.ps1') -Version '9.9.9-beta.1' -OutputFolder (Join-Path -Path $TestDrive -ChildPath 'pre')
        Split-Path -Path $zip -Leaf | Should -Be 'SWBF1ClassicServerLauncher_9.9.9-beta.1.zip'
    }
}
