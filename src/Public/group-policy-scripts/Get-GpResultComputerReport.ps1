function Get-GpResultComputerReport {
    [CmdletBinding()]
    param (
        # ComputerName
        [Parameter(Mandatory)]
        [string]$ComputerName,

        # OutFile
        [Parameter(Mandatory)]
        [string]$OutFile
    )

    try {
        gpresult /S $ComputerName /SCOPE COMPUTER /H "$OutFile" /F
    } catch {
        throw "Error occurred running gpresult: $_"
    }
}
