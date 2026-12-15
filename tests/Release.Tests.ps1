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

Describe 'Release tooling' {
    It 'reads the version from the first CHANGELOG section' {
        $result = & (Join-Path -Path $script:Scripts -ChildPath 'createVersion.ps1')
        $result.Version | Should -Match '^\d+\.\d+\.\d+$'
        (Get-Content -LiteralPath (Join-Path -Path $script:RepoRoot -ChildPath 'CHANGELOG.md') -Raw) |
            Should -Match ("(?m)^### v" + [regex]::Escape($result.Version) + '\s*$')
    }

    It 'extracts release notes of a version and stops at the next version' {
        $changelog = Join-Path -Path $TestDrive -ChildPath 'CHANGELOG.md'
        Set-Content -LiteralPath $changelog -Value "## Changelog`n`n### v2.0.0`n* New thing`n`n### v1.0.0`n* Old thing"
        $notes = & (Join-Path -Path $script:Scripts -ChildPath 'parseChanges.ps1') -Version 'v2.0.0' -ChangelogFile $changelog
        $notes | Should -Match 'New thing'
        $notes | Should -Not -Match 'Old thing'
        $last = & (Join-Path -Path $script:Scripts -ChildPath 'parseChanges.ps1') -Version '1.0.0' -ChangelogFile $changelog
        $last | Should -Match 'Old thing'
    }

    It 'has release notes for the current version' {
        $version = (& (Join-Path -Path $script:Scripts -ChildPath 'createVersion.ps1')).Version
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
}
