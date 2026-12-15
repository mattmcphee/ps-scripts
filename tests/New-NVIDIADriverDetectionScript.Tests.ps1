. "$PSScriptRoot\..\src\Public\intune-scripts\New-NVIDIADriverDetectionScript.ps1"

Describe 'New-NVIDIADriverDetectionScript' {
    BeforeEach {
        $InfDirectory = Join-Path $TestDrive "Display[Driver]-$([guid]::NewGuid())"
        New-Item -ItemType Directory -Path $InfDirectory -Force | Out-Null
        $InfFile = Join-Path $InfDirectory 'nv_disp.inf'
        $OutputPath = Join-Path $InfDirectory 'Detection.ps1'
    }

    It 'extracts the Windows version from a specific INF with whitespace and a comment' {
        Set-Content -LiteralPath $InfFile -Value @(
            '[Version]'
            '  DriverVer = 11/01/2026, 32.0.15.6094 ; NVIDIA driver'
        )

        New-NVIDIADriverDetectionScript -InfPath $InfFile -OutputPath $OutputPath

        $Content = Get-Content -LiteralPath $OutputPath -Raw
        $Content | Should Match ([regex]::Escape("`$TargetVersion = [version]'32.0.15.6094'"))
        $Tokens = $null
        $Errors = $null
        [System.Management.Automation.Language.Parser]::ParseFile(
            $OutputPath, [ref]$Tokens, [ref]$Errors
        ) | Out-Null
        $Errors | Should BeNullOrEmpty
    }

    It 'uses the first INF in a directory and ignores other files' {
        Set-Content -LiteralPath (Join-Path $InfDirectory 'a.inf') -Value 'DriverVer=11/01/2026,32.0.15.6094'
        Set-Content -LiteralPath (Join-Path $InfDirectory 'b.inf') -Value 'DriverVer=11/01/2026,32.0.15.7000'
        Set-Content -LiteralPath (Join-Path $InfDirectory '0.txt') -Value 'Not an INF'

        New-NVIDIADriverDetectionScript -InfPath $InfDirectory -OutputPath $OutputPath

        (Get-Content -LiteralPath $OutputPath -Raw) |
            Should Match ([regex]::Escape("`$TargetVersion = [version]'32.0.15.6094'"))
    }

    It 'rejects a directory without INF files' {
        { New-NVIDIADriverDetectionScript -InfPath $InfDirectory -OutputPath $OutputPath } |
            Should Throw 'No INF file was found'
        Test-Path -LiteralPath $OutputPath | Should Be $false
    }

    It 'rejects missing or malformed DriverVer entries' {
        foreach ($Line in '[Version]', 'DriverVer=11/01/2026,invalid', 'DriverVer=32.0.15.6094') {
            Set-Content -LiteralPath $InfFile -Value $Line

            { New-NVIDIADriverDetectionScript -InfPath $InfFile -OutputPath $OutputPath } |
                Should Throw 'No valid DriverVer version was found'
            Test-Path -LiteralPath $OutputPath | Should Be $false
        }
    }
}
