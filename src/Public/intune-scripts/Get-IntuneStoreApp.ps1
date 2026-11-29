function Get-IntuneStoreApp {
    [CmdletBinding()]
    param(
        # ApplicationName - supports wildcards, e.g. 'VL*'. Without wildcards an exact name match is required.
        [Parameter(Mandatory=$false)]
        [string]$ApplicationName
    )

    # Microsoft Store app (new) apps are winGetApp objects
    $uri = "https://graph.microsoft.com/beta/deviceAppManagement/mobileApps" +
        "?`$filter=isof('microsoft.graph.winGetApp')" +
        "&`$select=id,displayName,publisher"

    while ($uri) {
        $response = Invoke-MgGraphRequest -Method GET -Uri $uri -ErrorAction Stop

        foreach ($app in $response.value) {
            if ($ApplicationName -and $app.displayName -notlike $ApplicationName) {
                continue
            }

            [PSCustomObject]@{
                ID                = $app.id
                DisplayName       = $app.displayName
                Publisher         = $app.publisher
            }
        }

        $uri = $response.'@odata.nextLink'
    }
}
