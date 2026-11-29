function Split-UnrealEngine {
    <#
    .SYNOPSIS
        Extracts an Unreal Engine installer ZIP and creates a two-part 7-Zip archive.
    .DESCRIPTION
        Extracts the ZIP beside the original file, then archives the
        UnrealEngineInstaller.Components folder without compression. The archive is
        split into two parts with maximum size of 17GB each.
    .EXAMPLE
        Split-UnrealEngine -Path 'C:\sources\staging\UnrealEngineInstaller584.zip'
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param (
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$Path
    )

    $zip = Get-Item -LiteralPath $Path -ErrorAction Stop
    if ($zip.PSIsContainer -or $zip.Name -notlike 'UnrealEngineInstaller*.zip') {
        throw "Expected a ZIP file named UnrealEngineInstaller*.zip: '$Path'."
    }

    $zipPath = $zip.FullName
    $archiveName = "UnrealEngineComponents.7z"
    $outputDir = $zip.DirectoryName
    $componentsFolderName = 'UnrealEngineInstaller.Components'
    $componentsPath = Join-Path $outputDir $componentsFolderName
    $archivePath = Join-Path $outputDir $archiveName

    $sevenZip = Get-Command '7z.exe' -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1 -ExpandProperty Source
    if (-not $sevenZip) {
        $sevenZip = Join-Path $env:ProgramFiles '7-Zip\7z.exe'
        if (-not (Test-Path -LiteralPath $sevenZip -PathType Leaf)) {
            throw '7z.exe was not found on PATH or in the standard 7-Zip installation outputDir.'
        }
    }

    if (Test-Path -LiteralPath $componentsPath) {
        throw "Extraction target already exists: '$componentsPath'."
    }

    if ((Test-Path -LiteralPath $archivePath) -or
        (Get-ChildItem -LiteralPath $outputDir -Filter "$archiveName.*" -Force)) {
        throw "Archive or archive parts already exist for '$archivePath'."
    }

    if (-not $PSCmdlet.ShouldProcess($zip.FullName, "Extract installer and create two parts of $archiveName")) {
        return
    }

    # extract to folder
    try {
        # extract files using 7z
        & $sevenZip x "$zipPath" -o"$outputDir" -y
    } catch {
        throw "Failed to extract zip '$zipPath' to '$outputDir': $_"
    }

    # add extracted UnrealEngineInstaller.Components folder to multi-volume archive
    try {
        & $sevenZip a -t7z -mx=0 -v17g "$archivePath" "$componentsPath" -y
    } catch {
        throw "Failed to add '$componentsPath' to multi-volume archive '$archivePath': $_"
    }
}
