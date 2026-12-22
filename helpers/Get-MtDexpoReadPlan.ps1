function Get-MtDexpoReadPlan {
    <#
    .SYNOPSIS
    Returns the sites in the order in which they are read, and those that the account administers for sure.

    .DESCRIPTION
    SharePoint refuses to show a site that the account does not administer, and in a company most sites would be refused.
    So the sites that the account administers for sure come first, then those that the witness finds, then those that
    changed last.

    The plan is made once per run, and again when the witness has searched. It also starts OwnLeft in the run: the sites
    that the account administers for sure and that were not asked for yet. Get-MtDexpoStop keeps a place for each of them.

    Returns Order and Own, the second one by address.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        # The results kept for this run.
        [Parameter(Mandatory)]
        [object] $Run
    )

    if ($Run.Plan -and $Run.Plan.HasFound -eq [bool]$Run.Found) { return $Run.Plan }
    $own = if ($Run.Plan) { $Run.Plan.Own } else { Get-MtDexpoOwnSite -Run $Run }
    $found = @{}
    if ($Run.Found) { foreach ($site in @($Run.Found.Sites) + @($Run.Found.LeftOut)) { if ($site.Url) { $found[(Get-MtDexpoSiteKey -Url $site.Url)] = $true } } }

    $order = @($Run.Catalog.Values | Sort-Object @{ Expression = { -not $own.ContainsKey((Get-MtDexpoSiteKey -Url $_.Url)) } },
        @{ Expression = { -not $found.ContainsKey((Get-MtDexpoSiteKey -Url $_.Url)) } }, @{ Expression = 'LastChange'; Descending = $true }, Url)
    if ($null -eq $Run.OwnLeft) {
        $Run.OwnLeft = @{}
        foreach ($key in $own.Keys) { if (-not $Run.Catalog[$key].IsClosed) { $Run.OwnLeft[$key] = $true } }
    }
    $Run.Plan = [pscustomobject]@{ HasFound = [bool]$Run.Found; Order = $order; Own = $own }
    $Run.Plan
}

function Get-MtDexpoStop {
    <#
    .SYNOPSIS
    Returns why a site is not asked for: OverLimit, OverAttempts, Reserved or Throttled. Returns nothing when it can be.

    .DESCRIPTION
    Two limits, because a refusal is much faster than a read:

    - MaximumSites counts the sites that were read. A refused site does not count;
    - MaximumSiteAttempts counts every site that SharePoint was asked for, refused or not. Without it, a large company
      would see tens of thousands of refusals.

    MP.DEXPO.1001 and 1002 share both. The sites that the account administers for sure keep their place in both until they
    are asked for, so that the first test to run cannot use up the limits on other sites.

    Once SharePoint keeps asking to wait, nothing more is asked in this run.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        # The site, in the form of Get-MtDexpoSiteKey.
        [Parameter(Mandatory)]
        [string] $Key,

        # The results kept for this run.
        [Parameter(Mandatory)]
        [object] $Run
    )

    if ($Run.IsThrottled) { return 'Throttled' }
    $null = Get-MtDexpoReadPlan -Run $Run
    $kept = if ($Run.OwnLeft.ContainsKey($Key)) { 0 } else { $Run.OwnLeft.Count }
    if ($Run.SitesRead -ge $Run.MaximumSites) { return 'OverLimit' }
    if ($Run.SitesAsked -ge $Run.MaximumSiteAttempts) { return 'OverAttempts' }
    if ($Run.SitesRead + $kept -ge $Run.MaximumSites -or $Run.SitesAsked + $kept -ge $Run.MaximumSiteAttempts) { return 'Reserved' }
}

function Get-MtDexpoOwnSite {
    <#
    .SYNOPSIS
    Returns the addresses of the sites that the SharePoint account administers for sure, without reading any of them.

    .DESCRIPTION
    Two ways to know it beforehand:

    - the account owns the Microsoft 365 group of the site: the owners of the group administer its site. One paged GET
      request to Microsoft Graph gives them all, with Directory.Read.All. GroupId links the site to its own group;
    - the account is the primary admin of the site, which the list of sites says.

    The site of a private or shared channel never counts, whatever the list says of it: only the owners and members of the
    channel get in, not the owners of the parent team. RelatedGroupId, which names that team, is never read.

    An account can administer other sites too, as an additional admin or through a role. Nothing says so without reading
    the site, so they keep their place in the order.

    The SharePoint account can be another one than the account of Microsoft Graph, so its own groups are asked for, by its
    object ID. Without this ID, its user principal name is encoded: a "#", as in the name of a guest, would cut the address.

    When the request fails, the primary admin still counts, because the list of sites is enough to know it.
    IsOwnedGroupRead is then $false in the run, so that the result can say what is missing.

    .LINK
    https://learn.microsoft.com/graph/api/user-list-ownedobjects

    .LINK
    https://learn.microsoft.com/sharepoint/dev/transform/modernize-connect-to-office365-group-permissions

    .LINK
    https://learn.microsoft.com/microsoftteams/private-channels#private-channel-sharepoint-sites
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        # The results kept for this run.
        [Parameter(Mandatory)]
        [object] $Run
    )

    $own = @{}
    $account = [string]$Run.SharePoint.Account
    if (-not $account) { return $own }

    $owned = @{}
    if (@($Run.Catalog.Values | Where-Object { $_.GroupId -and -not $_.IsChannel }).Count -gt 0) {
        $user = if ($Run.SharePoint.UserId) { $Run.SharePoint.UserId } else { [uri]::EscapeDataString($account) }
        try {
            foreach ($object in @(Invoke-MtGraphRequest -RelativeUri "users/$user/ownedObjects" -Select 'id' -ErrorAction Stop)) { if ($object.id) { $owned[([string]$object.id).ToLowerInvariant()] = $true } }
            $Run.IsOwnedGroupRead = $true
        } catch {
            Write-Verbose "The groups that the SharePoint account owns were not read: $($_.Exception.Message)"
            $Run.IsOwnedGroupRead = $false
        }
    }
    foreach ($entry in $Run.Catalog.Values) {
        if ($entry.IsChannel) { continue }
        $isOwner = $entry.GroupId -and $owned.ContainsKey($entry.GroupId.ToLowerInvariant())
        if ($isOwner -or ([string]$entry.Owner -split '\|')[-1] -eq $account) { $own[(Get-MtDexpoSiteKey -Url $entry.Url)] = $true }
    }
    $own
}

function Assert-MtDexpoSharePointGo {
    <#
    .SYNOPSIS
    Stops before a request to SharePoint once the run has stopped asking: the one check before every call, the search
    of the witness included.

    .DESCRIPTION
    SharePoint answers 429 or 503 when it gets too many requests, and a refused request counts in its limits too. Once
    the waits it asked for went beyond the budget of the run (Wait-MtDexpoThrottle), nothing more is sent in this run:
    the call throws, with a message that the tests recognize by IsThrottled.

    .LINK
    https://learn.microsoft.com/sharepoint/dev/general-development/how-to-avoid-getting-throttled-or-blocked-in-sharepoint-online#retry-after-header
    #>
    [CmdletBinding()]
    param(
        # The results kept for this run.
        [Parameter()]
        [AllowNull()]
        [object] $Run
    )

    if ($Run -and $Run.IsThrottled) { throw "SharePoint was not asked. $(Get-MtDexpoThrottleNote -Run $Run)" }
}
