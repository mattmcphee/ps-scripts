<#
.SYNOPSIS
    Generates an Intune detection script for an NVIDIA graphics driver version.
.DESCRIPTION
    Creates a PowerShell script that checks NVIDIA video controllers for an
    installed driver version equal to or newer than the DriverVer version from an
    INF file. The generated script writes a detection message and exits with code 0
    when a matching driver is found; otherwise, it exits with code 1.
.PARAMETER InfPath
    An INF file or a directory containing INF files. For a directory, the first
    INF file is used without searching subdirectories. Its DriverVer entry supplies
    the Windows driver version to detect, not the NVIDIA marketing version.
.PARAMETER OutputPath
    The path where the generated detection script will be written.
.EXAMPLE
    New-NVIDIADriverDetectionScript -InfPath 'C:\Drivers\NVIDIA\Display.Driver' `
        -OutputPath '.\Detection-NVIDIAGraphicsDriver.ps1'
    Generates a detection script using the first INF file in Display.Driver.
.EXAMPLE
    New-NVIDIADriverDetectionScript -InfPath 'C:\Drivers\NVIDIA\Display.Driver\nv_disp.inf' `
        -OutputPath '.\Detection-NVIDIAGraphicsDriver.ps1'
    Generates a detection script using the specified INF file.
#>
function New-NVIDIADriverDetectionScript {
    param(
        [Parameter(Mandatory)]
        [string]$InfPath,

        [Parameter(Mandatory)]
        [string]$OutputPath
    )

    $ErrorActionPreference = 'Stop'

    $InfFile = Get-Item -LiteralPath $InfPath
    if ($InfFile.PSIsContainer) {
        $InfFile = Get-ChildItem -LiteralPath $InfFile.FullName -Filter '*.inf' -File |
            Select-Object -First 1
    }

    if (-not $InfFile -or $InfFile.Extension -ne '.inf') {
        throw "No INF file was found at '$InfPath'."
    }

    $DriverVerLine = Select-String -LiteralPath $InfFile.FullName -Pattern '^\s*DriverVer\s*=' |
        Select-Object -First 1
    [version]$DriverVersion = $null
    if (-not $DriverVerLine -or
        $DriverVerLine.Line -notmatch ',' -or
        -not [version]::TryParse(
            (($DriverVerLine.Line -split ';', 2)[0] -split ',')[-1].Trim(),
            [ref]$DriverVersion
        )) {
        throw "No valid DriverVer version was found in '$($InfFile.FullName)'."
    }

    $Template = @'
$ErrorActionPreference = 'Stop'

$TargetVersion = [version]'__DRIVER_VERSION__'

try {
    $Controllers = Get-CimInstance -ClassName Win32_VideoController |
        Where-Object PNPDeviceID -like 'PCI\VEN_10DE*'

    foreach ($Controller in $Controllers) {
        if ($Controller.DriverVersion -and
            [version]$Controller.DriverVersion -ge $TargetVersion) {
            Write-Output "Detected NVIDIA driver $($Controller.DriverVersion)"
            exit 0
        }
    }

    exit 1
}
catch {
    exit 1
}
'@

    $ScriptContent = $Template.Replace(
        '__DRIVER_VERSION__',
        $DriverVersion.ToString()
    )

    Set-Content -LiteralPath $OutputPath `
        -Value $ScriptContent -Encoding UTF8

    Write-Host "Target driver version: $DriverVersion"
    Write-Host "Detection script generated: $OutputPath"
}
