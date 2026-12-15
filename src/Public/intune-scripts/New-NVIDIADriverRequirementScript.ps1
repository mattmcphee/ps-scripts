<#
.SYNOPSIS
    Generates an Intune requirement script for NVIDIA graphics hardware.
.DESCRIPTION
    Searches the specified directory and its subdirectories for Display-class
    NVIDIA driver INF files, then creates a PowerShell script that checks whether
    a present NVIDIA device reports a hardware ID supported by those files. The
    generated script writes 1 and exits with code 0 when compatible hardware is
    found; otherwise, it writes 0 and exits with code 0.
.PARAMETER InfPath
    The directory containing the NVIDIA driver INF files. The directory is
    searched recursively.
.PARAMETER OutputPath
    The path where the generated requirement script will be written.
.EXAMPLE
    New-NVIDIADriverRequirementScript -InfPath 'C:\Drivers\NVIDIA' `
        -OutputPath '.\Requirement-NVIDIAGraphicsDriver.ps1'
    Generates a requirement script using the NVIDIA INF files under
    C:\Drivers\NVIDIA.
#>
function New-NVIDIADriverRequirementScript {
    param(
        [Parameter(Mandatory)]
        [string]$InfPath,

        [Parameter(Mandatory)]
        [string]$OutputPath
    )

    $ErrorActionPreference = 'Stop'

    $SupportedHardwareIds = Get-ChildItem -LiteralPath $InfPath -Filter '*.inf' -Recurse |
        Where-Object {
            (Get-Content -LiteralPath $_.FullName -Raw) -match '(?im)^\s*Class\s*=\s*Display\s*(?:;.*)?$'
        } |
        ForEach-Object {
            Get-Content -LiteralPath $_.FullName | ForEach-Object {
                if ($_ -match '^\s*%[^%]+%\s*=') {
                    [regex]::Matches(
                        ($_ -split ';', 2)[0],
                        'PCI\\VEN_10DE(?:&[A-Z0-9_]+)+',
                        'IgnoreCase'
                    ) | ForEach-Object {
                        $_.Value.ToUpperInvariant()
                    }
                }
            }
        } |
        Sort-Object -Unique

    # Every device also reports its VEN&DEV ID, so more specific IDs are redundant when that is listed
    $SupportedHardwareIds = $SupportedHardwareIds | Where-Object {
        $DeviceId = ($_ -split '&')[0..1] -join '&'
        $_ -eq $DeviceId -or $DeviceId -notin $SupportedHardwareIds
    }

    if (-not $SupportedHardwareIds) {
        throw 'No supported NVIDIA hardware IDs were found.'
    }

    $HardwareIdLines = ($SupportedHardwareIds | ForEach-Object {
        "    '$_'"
    }) -join "`r`n"

    $Template = @'
$ErrorActionPreference = 'Stop'

$SupportedHardwareIds = @(
__HARDWARE_IDS__
)

try {
    # No -Class filter: a GPU without a driver yet isn't in the Display class
    $Devices = Get-PnpDevice -PresentOnly |
        Where-Object InstanceId -like 'PCI\VEN_10DE*'

    foreach ($Device in $Devices) {
        $Properties = Get-PnpDeviceProperty `
            -InstanceId $Device.InstanceId `
            -KeyName @(
                'DEVPKEY_Device_HardwareIds'
                'DEVPKEY_Device_CompatibleIds'
            )

        foreach ($Property in $Properties) {
            foreach ($HardwareId in $Property.Data) {
                if ($HardwareId -in $SupportedHardwareIds) {
                    Write-Output 1
                    exit 0
                }
            }
        }
    }

    Write-Output 0
    exit 0
}
catch {
    Write-Output 0
    exit 1
}
'@

    $ScriptContent = $Template.Replace(
        '__HARDWARE_IDS__',
        $HardwareIdLines
    )

    Set-Content -LiteralPath $OutputPath `
        -Value $ScriptContent -Encoding UTF8

    Write-Host "Supported hardware IDs: $($SupportedHardwareIds.Count)"
    Write-Host "Requirement script generated: $OutputPath"
}
