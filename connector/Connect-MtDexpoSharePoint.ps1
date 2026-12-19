function Connect-MtDexpoSharePoint {
    <#
    .SYNOPSIS
    Signs in to SharePoint Online administration. Connect-Maester -Service DEXPO.SharePointAdmin calls it.

    .DESCRIPTION
    The pack uses Microsoft's SharePoint Online PowerShell module, which you install yourself, with the account that you choose
    in the browser. No application and no consent are added to the tenant. On one lab tenant, an account with the Global
    Reader role, and no other, could sign in, list the sites and read their details; SharePoint refused it the
    permissions of every site. That was observed, not documented: Microsoft says that Get-SPOSite takes a SharePoint
    Administrator who is also an administrator of the site collection. Use SharePoint Administrator if the tenant
    refuses. Whatever the role, SharePoint returns the permissions of the sites that the account administers only.

    The session must be in the same tenant as Microsoft Graph. A session that this console already has on the same
    address is used as it is, and stays open after Disconnect-Maester.

    Its parameter comes from -ServiceSetting, from Connections.DEXPO.SharePointAdmin in maester-config.json, or from the
    MAESTER_DEXPO_SHAREPOINTADMIN_ADMINURL environment variable.

    .LINK
    https://learn.microsoft.com/entra/identity/role-based-access-control/permissions-reference#global-reader

    .LINK
    https://learn.microsoft.com/powershell/module/microsoft.online.sharepoint.powershell/connect-sposervice
    #>
    [CmdletBinding()]
    param(
        # The address of SharePoint administration, such as https://contoso-admin.sharepoint.com.
        [string] $AdminUrl
    )

    $null = Clear-MtDexpoSharePointSession
    if (-not $AdminUrl) { throw (Get-MtDexpoRefusal -Reason 'AdminUrlMissing') }
    if ($AdminUrl.Trim() -notmatch '^https://(?<name>[A-Za-z0-9-]+)-admin\.sharepoint\.com/?$') { throw (Get-MtDexpoRefusal -Reason 'AdminUrlNotValid') }
    $address = "https://$($Matches.name.ToLowerInvariant())-admin.sharepoint.com"

    $context = Get-MgContext
    if (-not $context) { throw (Get-MtDexpoRefusal -Reason 'SharePointNeedsGraph') }
    if ($context.Environment -ne 'Global') { throw (Get-MtDexpoRefusal -Reason 'SharePointCloudNotSupported') }

    Import-MtDexpoSharePointModule
    $session = Get-MtDexpoSharePointSession
    $isOwned = -not $session
    if ($session -and $session.Url -ne $address) { throw (Get-MtDexpoRefusal -Reason 'OtherSharePointSession') }
    if ($isOwned) {
        Write-Host 'A browser opens for SharePoint Online. Choose the account that you prepared for it, not the witness.'
        try { Connect-SPOService -Url $address -UseSystemBrowser $true -ErrorAction Stop } catch {
            Write-Verbose "The sign-in to SharePoint Online failed: $($_.Exception.GetBaseException().Message)"
            throw (Get-MtDexpoRefusal -Reason 'SharePointSignInFailed')
        }
        $session = Get-MtDexpoSharePointSession
    }

    # An account or a tenant that cannot be read is refused, as for the witness, and so is a session on another address
    # than the one asked for.
    $reason = if (-not $session -or -not $session.Account -or -not $session.TenantId) { 'SharePointSessionNotRead' } elseif ($session.Url -ne $address) { 'OtherSharePointSession' } elseif ($session.TenantId -ne $context.TenantId) { 'WrongSharePointTenant' }
    if ($reason) {
        if ($isOwned) { try { Disconnect-SPOService -ErrorAction Stop } catch { Write-Verbose "The SharePoint Online session was not closed: $($_.Exception.Message)" } }
        throw (Get-MtDexpoRefusal -Reason $reason)
    }

    # The witness takes its SharePoint address from this state only, once it is saved and checked again. Context is
    # the session object itself: only that one is closed later.
    $state = @{ AdminUrl = $address; TenantId = $session.TenantId; Account = $session.Account; UserId = $session.UserId; IsOwned = $isOwned; Context = $session.Context }
    Set-MtConnectionState -Service 'DEXPO.SharePointAdmin' -Value $state -Account $session.Account -Tenant $address
}

function Test-MtDexpoSharePoint {
    <#
    .SYNOPSIS
    Returns $true while the SharePoint Online session is the one that was checked, in the tenant of Microsoft Graph.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $state = Get-MtConnectionState -Service 'DEXPO.SharePointAdmin'
    if (-not $state) { return $false }
    $session = Get-MtDexpoSharePointSession
    $context = Get-MgContext
    [bool]($session -and $context -and $session.Url -eq $state.AdminUrl -and $session.Account -eq $state.Account -and $session.TenantId -eq $state.TenantId -and $context.TenantId -eq $state.TenantId)
}

function Disconnect-MtDexpoSharePoint {
    <#
    .SYNOPSIS
    Closes the SharePoint Online session that the pack opened, and forgets the connection.
    #>
    [CmdletBinding()]
    param()

    Clear-MtDexpoSharePointSession
}
