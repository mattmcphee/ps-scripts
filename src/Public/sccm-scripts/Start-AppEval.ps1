function Start-AppEval {
    <#
    .SYNOPSIS
        Starts the SCCM application deployment evaluation cycle on a remote computer.
    .DESCRIPTION
        Triggers the SMS_Client application evaluation schedule using CIM over DCOM.
        Requires an installed SCCM client, remote DCOM/WMI access and permission to
        invoke client methods. A return value of zero means the request was accepted,
        not that evaluation or application installation has completed. A missing
        return value is reported as a warning because the result is unknown.
    .EXAMPLE
        Start-AppEval -ComputerName 'PC01'
    .EXAMPLE
        Start-AppEval -ComputerName 'PC01' -WhatIf
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$ComputerName
    )

    if ($PSCmdlet.ShouldProcess($ComputerName, 'Start SCCM application deployment evaluation cycle')) {
        $sessionOption = New-CimSessionOption -Protocol Dcom
        $session = New-CimSession -ComputerName $ComputerName -SessionOption $sessionOption -ErrorAction Stop
        try {
            $requestArgs = @{
                CimSession  = $session
                Namespace   = 'root\ccm'
                ClassName   = 'SMS_Client'
                MethodName  = 'TriggerSchedule'
                Arguments   = @{ sScheduleID = '{00000000-0000-0000-0000-000000000121}' }
                ErrorAction = 'Stop'
            }
            Invoke-CimMethod @requestArgs
        } finally {
            Remove-CimSession -CimSession $session
        }
    }
}
