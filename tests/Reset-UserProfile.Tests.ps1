. "$PSScriptRoot\..\src\Public\misc-scripts\Reset-UserProfile.ps1"

Describe 'Reset-UserProfile' {
    function robocopy.exe {
        if ($script:profileRemoved) {
            throw 'Robocopy was called after profile removal.'
        }

        $script:copyArguments = $args
        Set-Variable -Name LASTEXITCODE -Value $script:copyExitCode -Scope 1
    }

    BeforeEach {
        $fixture = New-Item -Path (Join-Path $TestDrive ([guid]::NewGuid())) -ItemType Directory
        $source = New-Item -Path (Join-Path $fixture.FullName 'User Profile') -ItemType Directory
        $backupRoot = (New-Item -Path (Join-Path $fixture.FullName 'Backups[1]') -ItemType Directory).FullName
        $sid = 'S-1-5-21-1000-2000-3000-1001'
        $script:targetProfile = New-CimInstance -ClassName Win32_UserProfile -ClientOnly -Property @{
            SID       = $sid
            LocalPath = $source.FullName
            Loaded    = $false
            Special   = $false
        }
        $script:profileRemoved = $false
        $script:copyExitCode = 1
        $script:copyArguments = $null
        $script:isAdministrator = $true
        $script:principal = [pscustomobject]@{}
        $script:principal | Add-Member -MemberType ScriptMethod -Name IsInRole -Value { $script:isAdministrator }

        Mock New-Object { $script:principal } -ParameterFilter { $TypeName -eq 'Security.Principal.WindowsPrincipal' }
        Mock Get-CimInstance { if (-not $script:profileRemoved) { $script:targetProfile } }
        Mock Remove-CimInstance { $script:profileRemoved = $true }
    }

    It 'removes the profile without looking for files to back up when BackupRoot is omitted' {
        $missingPath = Join-Path $fixture.FullName 'Missing profile folder'
        $script:targetProfile.LocalPath = $missingPath

        $result = Reset-UserProfile -Reset -SID $sid -Confirm:$false

        $result.SID | Should Be $sid
        $result.OriginalPath | Should Be $missingPath
        $result.BackupPath | Should BeNullOrEmpty
        $result.Status | Should Be 'ProfileRemoved'
        $script:copyArguments | Should BeNullOrEmpty
        Assert-MockCalled Remove-CimInstance -Times 1 -Exactly -Scope It
    }

    It 'backs up before removing the profile and updates the backup metadata' {
        $result = Reset-UserProfile -Reset -SID $sid -BackupRoot $backupRoot -Confirm:$false

        $dataPath = Join-Path $result.BackupPath 'Profile'
        Test-Path -LiteralPath $dataPath -PathType Container | Should Be $true
        $script:copyArguments[0] | Should Be $source.FullName
        $script:copyArguments[1] | Should Be $dataPath
        $metadata = Get-Content -LiteralPath (Join-Path $result.BackupPath 'Profile.json') -Raw | ConvertFrom-Json
        $metadata.SID | Should Be $sid
        $metadata.OriginalPath | Should Be $source.FullName
        $metadata.Status | Should Be 'ProfileRemoved'
        $result.Status | Should Be 'ProfileRemoved'
        Assert-MockCalled Remove-CimInstance -Times 1 -Exactly -Scope It
    }

    It 'does not remove the profile when Robocopy reports a failure' {
        $script:copyExitCode = 8

        { Reset-UserProfile -Reset -SID $sid -BackupRoot $backupRoot -Confirm:$false } |
            Should Throw 'Robocopy failed with exit code 8'

        Assert-MockCalled Remove-CimInstance -Times 0 -Exactly -Scope It
    }

    It 'does not remove a profile that changes path after backup' {
        Mock Get-CimInstance {
            if ($script:copyArguments) {
                $script:targetProfile.LocalPath += '-changed'
            }
            $script:targetProfile
        }

        { Reset-UserProfile -Reset -SID $sid -BackupRoot $backupRoot -Confirm:$false } |
            Should Throw 'Profile path changed'

        Assert-MockCalled Remove-CimInstance -Times 0 -Exactly -Scope It
    }

    It 'does not copy or remove anything when previewing with WhatIf' {
        $script:isAdministrator = $false

        $result = Reset-UserProfile -Reset -SID $sid -BackupRoot $backupRoot -WhatIf

        $result | Should BeNullOrEmpty
        Get-ChildItem -LiteralPath $backupRoot -Force | Should BeNullOrEmpty
        $script:copyArguments | Should BeNullOrEmpty
        Assert-MockCalled Remove-CimInstance -Times 0 -Exactly -Scope It
    }

    It 'rejects a backup root reached through a junction into the profile' {
        $nestedRoot = New-Item -Path (Join-Path $source.FullName 'Nested') -ItemType Directory
        $junction = New-Item -Path (Join-Path $fixture.FullName 'Linked') -ItemType Junction -Target $source.FullName

        try {
            $linkedRoot = Join-Path $junction.FullName $nestedRoot.Name
            { Reset-UserProfile -Reset -SID $sid -BackupRoot $linkedRoot -Confirm:$false } |
                Should Throw 'Profile and backup paths must not traverse reparse points'

            $script:copyArguments | Should BeNullOrEmpty
            Assert-MockCalled Remove-CimInstance -Times 0 -Exactly -Scope It
        } finally {
            [IO.Directory]::Delete($junction.FullName)
        }
    }

    It 'rejects a false Reset switch before looking up the profile' {
        { Reset-UserProfile -Reset:$false -SID $sid -Confirm:$false } |
            Should Throw 'Specify -Reset to request a profile reset'

        Assert-MockCalled Get-CimInstance -Times 0 -Exactly -Scope It
        Assert-MockCalled Remove-CimInstance -Times 0 -Exactly -Scope It
    }

    It 'targets the remote computer and backs up through its administrative share' {
        $script:isAdministrator = $false
        $script:targetProfile.LocalPath = 'C:\Users\Remote User'
        Mock Get-Item { [IO.DirectoryInfo]$source.FullName } -ParameterFilter { $LiteralPath -eq '\\PC01\C$\Users\Remote User' }

        $result = Reset-UserProfile -Reset -SID $sid -ComputerName 'PC01' -BackupRoot $backupRoot -Confirm:$false

        $result.Status | Should Be 'ProfileRemoved'
        $metadata = Get-Content -LiteralPath (Join-Path $result.BackupPath 'Profile.json') -Raw | ConvertFrom-Json
        $metadata.ComputerName | Should Be 'PC01'
        Assert-MockCalled Get-Item -Times 1 -Exactly -Scope It -ParameterFilter { $LiteralPath -eq '\\PC01\C$\Users\Remote User' }
        Assert-MockCalled Get-CimInstance -Times 0 -Exactly -Scope It -ParameterFilter { $ComputerName -ne 'PC01' }
        Assert-MockCalled Remove-CimInstance -Times 1 -Exactly -Scope It -ParameterFilter { $ComputerName -eq 'PC01' }
    }

    It 'rejects a live reset without administrator rights' {
        $script:isAdministrator = $false

        { Reset-UserProfile -Reset -SID $sid -Confirm:$false } |
            Should Throw 'Run PowerShell as administrator'

        Assert-MockCalled Get-CimInstance -Times 0 -Exactly -Scope It
        Assert-MockCalled Remove-CimInstance -Times 0 -Exactly -Scope It
    }
}
