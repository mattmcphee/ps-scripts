
function Reset-UserProfile {
    <#
    .SYNOPSIS
        Removes a local Windows user profile, optionally backing up its files first.

    .DESCRIPTION
        Removes the Win32_UserProfile instance for the specified SID. This deletes
        the local profile, not the user account. Keep the user signed out during
        the operation. Windows creates a new profile when the user next signs in.
        Loaded and special system profiles are not eligible for removal.

    .PARAMETER Reset
        Explicitly requests the reset. The switch must be set to true.

    .PARAMETER SID
        The security identifier of the user whose local profile will be removed.

    .PARAMETER BackupRoot
        An existing, access-restricted filesystem directory outside the profile.
        When specified, the function copies files into a timestamped SID directory and
        writes Profile.json alongside the Profile subdirectory. Robocopy skips
        junctions, copies symbolic links as links, and does not copy ACLs.
        The profile and backup directories cannot be reached through reparse
        points. The reset stops if the backup is declined or fails. If omitted,
        the profile is deleted without a backup.

    .PARAMETER ComputerName
        The remote computer whose profile will be removed. The profile is queried
        and removed over CIM (WinRM). Backups are copied from the computer's
        administrative share (for example \\PC01\C$) to BackupRoot, which is
        resolved on the local machine. If omitted, the local computer is used.

    .EXAMPLE
        Reset-UserProfile -Reset -SID 'S-1-5-21-1000-2000-3000-1001' -WhatIf

        Previews removing the profile without creating a backup.

    .EXAMPLE
        Reset-UserProfile -Reset -SID 'S-1-5-21-1000-2000-3000-1001'

        Removes the profile after confirmation. No backup is created.

    .EXAMPLE
        Reset-UserProfile -Reset -SID 'S-1-5-21-1000-2000-3000-1001' -BackupRoot 'D:\ProfileBackups'

        Offers to back up the profile before asking for deletion confirmation.

    .EXAMPLE
        Reset-UserProfile -Reset -SID 'S-1-5-21-1000-2000-3000-1001' -ComputerName 'PC01' -BackupRoot 'D:\ProfileBackups'

        Backs up the profile on PC01 through \\PC01\C$ to the local D:\ProfileBackups,
        then removes it from PC01 after confirmation.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
        Returns SID, OriginalPath, BackupPath, and Status after verified removal
        (ProfileRemoved) or after a completed backup if deletion is declined
        (BackupComplete). BackupPath is null when no backup was created.

    .NOTES
        Run PowerShell as administrator to make changes. Use -WhatIf to preview
        the actions without copying or deleting files. With -ComputerName, you
        need administrator rights on the remote computer, WinRM must be enabled
        on it, and its administrative shares must be reachable for backups.
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    param (
        [Parameter(Mandatory)]
        [switch]$Reset,

        [Parameter(Mandatory)]
        [string]$SID,

        [ValidateNotNullOrEmpty()]
        [string]$BackupRoot,

        [ValidateNotNullOrEmpty()]
        [string]$ComputerName
    )

    $ErrorActionPreference = 'Stop'

    if (-not $Reset) {
        throw 'Specify -Reset to request a profile reset.'
    }

    $isRemote = $PSBoundParameters.ContainsKey('ComputerName')
    $cimParams = @{}
    $targetComputer = $env:COMPUTERNAME
    if ($isRemote) {
        $cimParams.ComputerName = $ComputerName
        $targetComputer = $ComputerName
    }

    # Remote permissions are enforced by the target computer.
    if (-not $isRemote -and -not $WhatIfPreference) {
        $principal = New-Object Security.Principal.WindowsPrincipal(
            [Security.Principal.WindowsIdentity]::GetCurrent()
        )
        if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
            throw 'Run PowerShell as administrator to reset a user profile.'
        }
    }

    function Get-TargetProfile {
        param ([string]$TargetSID)

        $userProfile = Get-CimInstance -ClassName Win32_UserProfile @cimParams |
            Where-Object { $_.SID -eq $TargetSID }

        if (-not $userProfile) {
            throw "Profile not found: $TargetSID"
        }

        if ($userProfile.Special) {
            throw 'Cannot modify a special system profile.'
        }

        if ($userProfile.Loaded) {
            throw 'Profile is currently loaded. Sign the user out first.'
        }

        return $userProfile
    }

    $userProfile = Get-TargetProfile -TargetSID $SID
    $originalPath = $userProfile.LocalPath
    $profileTarget = if ($isRemote) { "$ComputerName ($originalPath)" } else { $originalPath }
    $backupPath = $null
    $metadata = $null
    $status = $null

    if ($PSBoundParameters.ContainsKey('BackupRoot')) {
        $root = Get-Item -LiteralPath $BackupRoot -Force
        if ($root -isnot [IO.DirectoryInfo]) {
            throw 'BackupRoot must be an existing filesystem directory.'
        }

        $sourceLocation = $originalPath
        if ($isRemote) {
            if ($originalPath -notmatch '^([A-Za-z]):\\(.*)$') {
                throw "Cannot map remote profile path to an administrative share: $originalPath"
            }
            $sourceLocation = "\\$ComputerName\$($Matches[1])`$\$($Matches[2])"
        }

        $source = Get-Item -LiteralPath $sourceLocation -Force
        if ($source -isnot [IO.DirectoryInfo]) {
            throw "Profile path is not a filesystem directory: $originalPath"
        }

        $sourcePath = $source.FullName.TrimEnd('\')
        $rootPath = $root.FullName.TrimEnd('\')
        if (
            $rootPath.Equals($sourcePath, [StringComparison]::OrdinalIgnoreCase) -or
            $rootPath.StartsWith("$sourcePath\", [StringComparison]::OrdinalIgnoreCase)
        ) {
            throw 'Backup location cannot be inside the profile.'
        }

        # A junction or symlink in either path can defeat the containment check.
        foreach ($directory in @($root, $source)) {
            for ($item = $directory; $null -ne $item; $item = $item.Parent) {
                if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) {
                    throw "Profile and backup paths must not traverse reparse points: $($item.FullName)"
                }
            }
        }

        $timestamp = Get-Date -Format 'yyyyMMdd-HHmmss'
        $backupPath = Join-Path $root.FullName "$SID-$timestamp"
        $dataPath = Join-Path $backupPath 'Profile'
        $metadataPath = Join-Path $backupPath 'Profile.json'

        if (Test-Path -LiteralPath $backupPath) {
            throw "Backup path already exists: $backupPath"
        }

        if ($PSCmdlet.ShouldProcess(
            $profileTarget,
            "Back up profile to $backupPath"
        )) {
            # Do not reuse a backup directory if another process creates it first.
            New-Item -Path $backupPath -ItemType Directory -Confirm:$false | Out-Null
            New-Item -Path $dataPath -ItemType Directory -Confirm:$false | Out-Null

            # Robocopy uses exit codes 0-7 for non-failure outcomes.
            $PSNativeCommandUseErrorActionPreference = $false
            Write-Verbose "Backing up $($source.FullName)"
            & robocopy.exe $source.FullName $dataPath /E /XJ /SL /COPY:DAT /DCOPY:DAT /R:1 /W:1 /MT:8 /NP | Out-Host
            if ($LASTEXITCODE -ge 8) {
                throw "Robocopy failed with exit code $LASTEXITCODE while backing up to '$backupPath'."
            }

            $status = 'BackupComplete'
            $metadata = [ordered]@{
                ComputerName = $targetComputer
                SID          = $SID
                OriginalPath = $originalPath
                BackupDate   = (Get-Date).ToString('o')
                Status       = $status
            }

            $metadata |
                ConvertTo-Json |
                Set-Content -LiteralPath $metadataPath -Encoding UTF8 -Confirm:$false

            Write-Host "Backup completed: $backupPath" -ForegroundColor Green
        } elseif (-not $WhatIfPreference) {
            # A declined backup aborts the reset; WhatIf still previews deletion.
            return
        }
    }

    if ($PSCmdlet.ShouldProcess($profileTarget, 'Delete existing Windows user profile')) {
        # Recheck before deletion in case the user signed in or the path changed.
        $userProfile = Get-TargetProfile -TargetSID $SID
        if ($userProfile.LocalPath -ne $originalPath) {
            throw "Profile path changed for SID $SID. No profile was removed."
        }

        $userProfile | Remove-CimInstance @cimParams -Confirm:$false

        $remainingProfile = Get-CimInstance -ClassName Win32_UserProfile @cimParams |
            Where-Object { $_.SID -eq $SID }
        if ($remainingProfile) {
            throw "Profile removal could not be verified for SID $SID."
        }

        $status = 'ProfileRemoved'
        Write-Host 'Profile removed successfully.' -ForegroundColor Green

        if ($metadata) {
            $metadata.Status = $status
            $metadata |
                ConvertTo-Json |
                Set-Content -LiteralPath $metadataPath -Encoding UTF8 -Confirm:$false
        }

        Write-Host 'The user can now sign in.'
    }

    if ($status) {
        return [PSCustomObject]@{
            SID          = $SID
            OriginalPath = $originalPath
            BackupPath   = $backupPath
            Status       = $status
        }
    }
}
