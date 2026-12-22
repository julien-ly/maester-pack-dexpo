function Test-MtDexpoDefaultLink {
    <#
    .SYNOPSIS
    Reports CISA.MS.SHAREPOINT.2.1: the link that is selected when somebody shares a file goes to specific people.

    .DESCRIPTION
    This setting decides whether a new share becomes, by default, a link for the whole organization. This test runs the
    Maester check CISA.MS.SHAREPOINT.2.1. It reads the setting, not the links.

    The check reads DefaultSharingLinkType. Microsoft says that CoreDefaultShareLinkScope and
    OneDriveDefaultShareLinkScope replace it. The test shows them, from the same settings, and ends in Investigate when
    they point to another link or the comparison is inconclusive.

    The check reads SharePoint Online through PnP.PowerShell. When Graph is connected, DEXPO.SharePointAdmin or
    DEXPO.Witness provides the address for the tenant comparison. The test declares no service so it can explain
    which connection is missing.
    #>
    [MaesterTest(
        Id             = 'MP.DEXPO.1008',
        Title          = 'Default sharing link',
        Product        = 'sharepoint',
        RelatedProduct = 'microsoft-365',
        Feature        = 'sharing-links',
        Area           = 'data-protection',
        ResourceType   = 'Tenant',
        Severity       = 'Medium',
        Mitre          = 'T1213.002',
        Author         = 'julien-ly'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    if (-not (Test-MtConnection -Service SharePointOnline)) {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason 'This test needs the SharePoint Online connection of Maester, which uses PnP.PowerShell. DEXPO.SharePointAdmin does not replace it. The page of the test says how to read the setting manually.'
        return $null
    }

    $id = 'CISA.MS.SHAREPOINT.2.1'
    $check = Get-MtDexpoBuiltInResult -Id $id
    if (-not $check) { return $null }
    $verdict = "Result of the Maester check **$id**: $($check.Result.ToLowerInvariant()). It reads ``DefaultSharingLinkType``."
    $link = Get-MtDexpoDefaultLink
    $settings = if ($link.IsRead) { Format-MtDexpoDefaultLink -Link $link } else { $link.Note }
    $body = if ($check.Body) { "`n`n$($check.Body)" } else { '' }

    if ($link.Comparison -eq 'Different') {
        # The conclusion of the check is about DefaultSharingLinkType alone: it is not copied when a newer setting says
        # otherwise.
        $text = "**The newer settings of the default link point to another link than the one that the Maester check reads.** Microsoft says that ``CoreDefaultShareLinkScope`` and ``OneDriveDefaultShareLinkScope`` replace ``DefaultSharingLinkType`` ([Set-SPOTenant](https://learn.microsoft.com/powershell/module/microsoft.online.sharepoint.powershell/set-spotenant)). Check in the SharePoint admin center which link people get by default.`n`n$settings`n`n$verdict Its conclusion is not shown here: it reads only ``DefaultSharingLinkType``."
        $detail = Get-MtDexpoResultDetail -Text $text
        Add-MtTestResultDetail -Investigate @detail
        return $false
    }
    if ($link.Comparison -eq 'Unknown') {
        $text = "**Whether the newer settings of the default link point to the same link as the one that the Maester check reads could not be established.** A setting was not returned, or ``DefaultSharingLinkType`` is ``None``, which selects no fixed link. This is not a difference: check in the SharePoint admin center which link people get by default.`n`n$settings`n`n$verdict$body"
        $detail = Get-MtDexpoResultDetail -Text $text
        Add-MtTestResultDetail -Investigate @detail
        return $false
    }
    $text = "$verdict`n`n$settings$body"
    if ($check.Result -eq 'Passed') { $text = "By default, a new share goes to the people that the user names. This says nothing about the links that already exist: the pack does not read them.`n`n$text" }
    $detail = Get-MtDexpoResultDetail -Text $text
    if ($check.Result -eq 'Investigate') { Add-MtTestResultDetail -Investigate @detail } else { Add-MtTestResultDetail @detail }
    $check.Result -eq 'Passed'
}
