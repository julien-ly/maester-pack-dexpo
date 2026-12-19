function Get-MtDexpoSearchMode {
    <#
    .SYNOPSIS
    Returns whether Restricted SharePoint Search is on in the tenant: On, Off, NotRead, or nothing without SharePoint.

    .DESCRIPTION
    When it is on, organization-wide search only covers the sites on a list, and what the account already uses. What the
    witness finds then says little about what is open. One read, with the connection of SharePoint administration.

    Microsoft documents two answers, Enabled and Disabled. Any other answer is taken as not read, never as off.

    .LINK
    https://learn.microsoft.com/sharepoint/restricted-sharepoint-search
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        # The results kept for this run.
        [Parameter(Mandatory)]
        [object] $Run
    )

    if (-not $Run.SharePoint) { return }
    try {
        Import-MtDexpoSharePointModule
        $mode = $null
        for ($attempt = 1; ; $attempt++) {
            Assert-MtDexpoSharePointGo -Run $Run
            try { $mode = [string](Get-SPOTenantRestrictedSearchMode -ErrorAction Stop); break } catch {
                if (-not (Wait-MtDexpoThrottle -ErrorRecord $_ -Run $Run -Attempt $attempt)) { throw }
            }
        }
        switch -CaseSensitive ($mode.Trim()) { 'Enabled' { 'On' } 'Disabled' { 'Off' } default { Write-Verbose "Restricted SharePoint Search answered: $mode"; 'NotRead' } }
    } catch {
        Write-Verbose "The mode of Restricted SharePoint Search was not read: $($_.Exception.Message)"
        'NotRead'
    }
}
