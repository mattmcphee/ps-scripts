. "$PSScriptRoot\..\src\Public\sccm-scripts\Start-AppEval.ps1"

Describe 'Start-AppEval' {
    BeforeEach {
        $script:testSessionOption = New-CimSessionOption -Protocol Dcom
        $script:testSession = [Microsoft.Management.Infrastructure.CimSession]::Create('PC01')
        Mock New-CimSessionOption { $script:testSessionOption }
        Mock New-CimSession { $script:testSession }
        Mock Remove-CimSession {}
    }

    AfterEach {
        $script:testSession.Dispose()
    }

    It 'triggers the application evaluation schedule on the specified computer' {
        Mock Invoke-CimMethod { [pscustomobject]@{ ReturnValue = 0 } }

        $result = Start-AppEval -ComputerName 'PC01'

        $result.ReturnValue | Should Be 0
        Assert-MockCalled Invoke-CimMethod -Times 1 -Exactly -Scope It -ParameterFilter {
            $CimSession -eq $script:testSession -and
            $Namespace -eq 'root\ccm' -and
            $ClassName -eq 'SMS_Client' -and
            $MethodName -eq 'TriggerSchedule' -and
            $Arguments.sScheduleID -eq '{00000000-0000-0000-0000-000000000121}'
        }
        Assert-MockCalled New-CimSessionOption -Times 1 -Exactly -Scope It -ParameterFilter {
            $Protocol -eq 'Dcom'
        }
        Assert-MockCalled New-CimSession -Times 1 -Exactly -Scope It -ParameterFilter {
            $ComputerName -eq 'PC01' -and $SessionOption -eq $script:testSessionOption
        }
        Assert-MockCalled Remove-CimSession -Times 1 -Exactly -Scope It -ParameterFilter {
            $CimSession -eq $script:testSession
        }
    }

    It 'does not contact the computer when WhatIf is specified' {
        Mock Invoke-CimMethod { throw 'Unexpected CIM call' }

        $result = Start-AppEval -ComputerName 'PC01' -WhatIf

        $result | Should BeNullOrEmpty
        Assert-MockCalled New-CimSession -Times 0 -Exactly -Scope It
        Assert-MockCalled Invoke-CimMethod -Times 0 -Exactly -Scope It
    }

    It 'reports a nonzero client return code' {
        Mock Invoke-CimMethod { [pscustomobject]@{ ReturnValue = 5 } }

        { Start-AppEval -ComputerName 'PC01' } | Should Throw "SCCM application evaluation request failed on 'PC01' with return code '5'."
    }

    It 'propagates remote CIM errors' {
        Mock Invoke-CimMethod { throw 'Remote CIM connection failed' }

        { Start-AppEval -ComputerName 'PC01' } | Should Throw 'Remote CIM connection failed'
        Assert-MockCalled Remove-CimSession -Times 1 -Exactly -Scope It
    }

    It 'warns when the provider returns no status' {
        Mock Invoke-CimMethod { [pscustomobject]@{ ReturnValue = $null } }

        $warnings = @()
        $result = Start-AppEval -ComputerName 'PC01' -WarningVariable warnings -WarningAction SilentlyContinue

        $result.ReturnValue | Should BeNullOrEmpty
        $warnings.Count | Should Be 1
        $warnings[0].Message | Should Match 'returned no status'
    }

    It 'propagates session creation errors without attempting the method' {
        Mock New-CimSession { throw 'DCOM connection failed' }
        Mock Invoke-CimMethod {}

        { Start-AppEval -ComputerName 'PC01' } | Should Throw 'DCOM connection failed'
        Assert-MockCalled Invoke-CimMethod -Times 0 -Exactly -Scope It
        Assert-MockCalled Remove-CimSession -Times 0 -Exactly -Scope It
    }

    It 'rejects an empty computer name without contacting CIM' {
        Mock Invoke-CimMethod { throw 'Unexpected CIM call' }

        { Start-AppEval -ComputerName '' } | Should Throw
        Assert-MockCalled Invoke-CimMethod -Times 0 -Exactly -Scope It
    }
}
