function Resolve-MtDexpoSharePointUrl {
    <#
    .SYNOPSIS
    Returns the SharePoint address of the tenant, such as https://contoso.sharepoint.com, or refuses the witness.

    .DESCRIPTION
    The witness's token is sent to this address, so it must be the root of a *.sharepoint.com host over HTTPS wherever
    it comes from. It is -SharePointUrl when it is set. Otherwise it is read from Microsoft Graph, which takes
    Sites.Read.All, a permission Maester does not ask for by default. When Graph refuses, it is the address given to
    DEXPO.SharePointAdmin for the same tenant, without '-admin'. It is never guessed from a domain name: the guess is wrong
    after SharePoint was renamed.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        # The address from the settings.
        [Parameter()]
        [AllowEmptyString()]
        [string] $SharePointUrl
    )

    $address = $SharePointUrl
    if (-not $address) {
        try {
            $address = [string](Invoke-MtGraphRequest -RelativeUri 'sites/root' -Select 'webUrl' -DisableCache -ErrorAction Stop).webUrl
        } catch {
            Write-Verbose "The root site was not read: $($_.Exception.Message)"
        }
        # Only from the saved connection, checked again now: the same session, in the tenant of Microsoft Graph.
        if (-not $address -and (Test-MtDexpoSharePoint)) {
            $address = (Get-MtConnectionState -Service 'DEXPO.SharePointAdmin').AdminUrl -replace '-admin\.sharepoint\.com$', '.sharepoint.com'
        }
        if (-not $address) { throw (Get-MtDexpoRefusal -Reason 'AddressNotRead') }
    }
    if ($address.Trim() -notmatch '^https://(?<name>[A-Za-z0-9-]+)\.sharepoint\.com/?$' -or $Matches.name -match '-(admin|my)$') {
        throw (Get-MtDexpoRefusal -Reason 'AddressNotValid')
    }
    "https://$($Matches.name.ToLowerInvariant()).sharepoint.com"
}

function Get-MtDexpoSearchScope {
    <#
    .SYNOPSIS
    Returns the full name of the one SharePoint right the witness needs.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        # The SharePoint address of the tenant.
        [Parameter(Mandatory)]
        [string] $SharePointUrl
    )

    "$SharePointUrl/Sites.Search.All"
}
