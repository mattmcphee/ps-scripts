<#
.SYNOPSIS
    Searches a log file, or all log files in a folder, for entries containing a text string.
.DESCRIPTION
    Returns each matching line along with a configurable number of lines before and after it.
    The search text is matched literally (not as a regex) and is case-insensitive.
.EXAMPLE
    Find-LogEntries -Text 'error' -Path 'C:\Windows\CCM\Logs\AppEnforce.log' -Context 3
.EXAMPLE
    Find-LogEntries -Text '0x87d00324' -Path 'C:\Windows\CCM\Logs' -Context 5
.EXAMPLE
    Find-LogEntries -Text 'error' -Path 'C:\Windows\CCM\Logs' -Context 3 -ComputerName 'PC01'
#>
function Find-LogEntries {
    [CmdletBinding()]
    param (
        # Text - the text string to search for
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$Text,

        # Path - path to a log file or a folder containing log files
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$Path,

        # Context - number of lines to return before and after each matching entry
        [ValidateRange(0, [int]::MaxValue)]
        [int]$Context = 0,

        # Filter - file name filter used when Path is a folder
        [string]$Filter = '*.log',

        # ComputerName - remote computer to search. Path is read via its admin share (e.g. \\PC01\C$\...)
        [string]$ComputerName
    )

    if ($ComputerName) {
        if ($Path -notmatch '^([A-Za-z]):\\(.*)$') {
            throw "Path: '$Path' must be a local drive path (e.g. C:\Windows\CCM\Logs) when ComputerName is supplied."
        }
        $Path = "\\$ComputerName\$($Matches[1])`$\$($Matches[2])"
    }

    if (-not (Test-Path -LiteralPath $Path)) {
        throw "Path: '$Path' does not exist or is not accessible."
    }

    if (Test-Path -LiteralPath $Path -PathType Container) {
        $logFiles = Get-ChildItem -LiteralPath $Path -Filter $Filter -File
    } else {
        $logFiles = Get-Item -LiteralPath $Path
    }

    if (-not $logFiles) {
        Write-Warning "No log files matching '$Filter' found in '$Path'."
        return
    }

    foreach ($logFile in $logFiles) {
        Write-Verbose "Searching '$($logFile.FullName)'"
    }

    # SimpleMatch treats Text literally so characters like [ ] ( ) . aren't interpreted as regex
    $logFiles | Select-String -Pattern $Text -SimpleMatch -Context $Context
}
