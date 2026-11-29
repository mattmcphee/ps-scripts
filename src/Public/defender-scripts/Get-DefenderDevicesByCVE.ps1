function Get-DefenderDevicesByCVE {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [ValidatePattern('^CVE-\d{4}-\d{4,}$')]
        [string]$CveId
    )

    $uri = "https://graph.microsoft.com/beta/security/runHuntingQuery"

    $query = @(
        "DeviceTvmSoftwareVulnerabilities"
        "| where CveId =~ '$CveId'"
        "| join kind=leftouter ("
        "    DeviceInfo"
        "    | summarize arg_max(Timestamp, *) by DeviceId"
        "    | project DeviceId, LastSeen = Timestamp, OSBuild, OSVersionInfo"
        ") on DeviceId"
        "| project DeviceName, DeviceId, OSPlatform, OSVersionInfo, OSBuild, SoftwareVendor, SoftwareName, SoftwareVersion, CveId, VulnerabilitySeverityLevel, RecommendedSecurityUpdate, LastSeen"
        "| order by DeviceName asc"
    ) -join "`n"

    $body = @{
        Query = $query
    } | ConvertTo-Json

    $reqArgs = @{
        Method      = "POST"
        Uri         = $uri
        Body        = $body
        ContentType = "application/json"
    }
    $response = Invoke-MgGraphRequest @reqArgs

    foreach ($row in $response.results) {
        $obj = [ordered]@{ PSTypeName = 'Defender.DeviceByCve' }

        foreach ($column in $response.schema) {
            $value = $row[$column.Name]

            if ($column.Type -eq 'DateTime' -and $value) {
                $value = [datetime]$value
            }

            $obj[$column.Name] = $value
        }

        [PSCustomObject]$obj
    }
}
