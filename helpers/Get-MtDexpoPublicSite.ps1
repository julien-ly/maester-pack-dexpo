function Get-MtDexpoPublicGroupId {
    <#
    .SYNOPSIS
    Returns the IDs of the public Microsoft 365 groups of the tenant, read once per run.

    .DESCRIPTION
    One paged request for the whole tenant, never one for each site: in a company, thousands of sites may be left unread. It
    is the request of CIS.M365.1.2.1, which MP.DEXPO.1004 runs, so Maester sends it once for both.

    When the groups cannot be read, the list is empty and IsPublicGroupRead says so in the results of the run.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        # The results kept for this run.
        [Parameter(Mandatory)]
        [object] $Run
    )

    if ($Run.PublicGroups) { return $Run.PublicGroups }
    $ids = @{}
    $Run.UnknownVisibility = @{}
    try {
        foreach ($group in @(Invoke-MtGraphRequest -RelativeUri 'groups' -Filter "groupTypes/any(c:c eq 'Unified')" -ErrorAction Stop)) {
            if ($group.id -and $group.visibility -eq 'Public') { $ids[([string]$group.id).ToLowerInvariant()] = $true }
            elseif ($group.id -and [string]::IsNullOrWhiteSpace($group.visibility)) { $Run.UnknownVisibility[([string]$group.id).ToLowerInvariant()] = $true }
        }
        $Run.IsPublicGroupRead = $true
    } catch {
        Write-Verbose "The Microsoft 365 groups were not read: $($_.Exception.Message)"
        $Run.IsPublicGroupRead = $false
    }
    $Run.PublicGroups = $ids
    $ids
}

function Test-MtDexpoPublicSite {
    <#
    .SYNOPSIS
    Returns whether a site whose permissions were not read belongs to a public Microsoft 365 group, which opens it by default.

    .DESCRIPTION
    Deduced from the group, not read on the site: Microsoft gives "Everyone except external users" the Edit level by
    default on the site of a public group. This is not confirmed, since the permissions of the site were not read, and
    restricted access control can limit the site to the members of its group. A site that was read needs no guess.

    Two kinds of sites are never deduced. A site locked with no access, or archived, opens to nobody. The site of a private or shared
    channel has its own members, even in a public team.

    .LINK
    https://learn.microsoft.com/sharepoint/default-sharepoint-groups#special-sharepoint-groups

    .LINK
    https://learn.microsoft.com/microsoftteams/private-channels#private-channel-sharepoint-sites
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        # The site, from the list of SharePoint administration, or nothing when the list does not have it.
        [Parameter(Mandatory)]
        [AllowNull()]
        [object] $Entry,

        # The results kept for this run.
        [Parameter(Mandatory)]
        [object] $Run,

        # Check for a group returned without its visibility, separately from known public groups.
        [Parameter()]
        [switch] $UnknownVisibility
    )

    if (-not $Entry -or -not $Entry.GroupId -or $Entry.IsChannel) { return $false }
    # A site over the limit has no result of its own.
    $opening = $Run.Openings[(Get-MtDexpoSiteKey -Url $Entry.Url)]
    if ($opening -and $opening.Status -in 'Read', 'Closed') { return $false }
    $ids = Get-MtDexpoPublicGroupId -Run $Run
    if ($UnknownVisibility) { return $Run.UnknownVisibility -and $Run.UnknownVisibility.ContainsKey($Entry.GroupId.ToLowerInvariant()) }
    $ids.ContainsKey($Entry.GroupId.ToLowerInvariant())
}

function Get-MtDexpoWitnessAccess {
    <#
    .SYNOPSIS
    Says what the search of the witness shows about a site whose permissions were not read.

    .DESCRIPTION
    SharePoint search returns content to an account that the index lets see it. When the witness finds content in a site
    without a right of its own there, the pack says only that search returned that content to it. It is an observation,
    not a proof of access: the permissions of the site and the access to its files are not checked. With information
    barriers, for example, Microsoft says that a result can show while the file stays refused.

    - Found: the witness finds content in the site, and is neither a member nor an owner of its group, nor the owner of
      the site;
    - Member, Owner: it finds content, and this right is a possible explanation;
    - SiteOwner: it finds content, but it is the owner of the site in the list of sites, its primary admin;
    - MemberNotRead, OwnerNotRead: it finds content, but whether it is a member, or an owner, of the group is not known;
    - NotFound: it finds nothing there, or did not search.

    Both are read during the run, with the Microsoft Graph session of the account that runs the audit: the groups that the
    witness is in, once per run, and the owners of each group. The owners of a group are not always among its members, so
    both are checked.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        # The site, from the list of SharePoint administration.
        [Parameter(Mandatory)]
        [object] $Entry,

        # The results kept for this run.
        [Parameter(Mandatory)]
        [object] $Run
    )

    if (-not $Run.Found) { return 'NotFound' }
    $key = Get-MtDexpoSiteKey -Url $Entry.Url
    $found = @(@($Run.Found.Sites) + @($Run.Found.LeftOut) | Where-Object { $_.Url -and (Get-MtDexpoSiteKey -Url $_.Url) -eq $key }) | Select-Object -First 1
    if (-not $found) { return 'NotFound' }
    if ($found.LeftOut -eq 'Owned') { return 'SiteOwner' }
    if (-not $Entry.GroupId) { return 'Found' }

    $witness = $Run.Witness.Witness
    $groups = Get-MtDexpoWitnessGroupId -Run $Run
    if ($null -eq $groups) { return 'MemberNotRead' }
    if ($groups.ContainsKey($Entry.GroupId.ToLowerInvariant())) { return 'Member' }
    try { $owners = @(Read-MtDexpoGroupOwner -GroupId $Entry.GroupId) } catch {
        Write-Verbose "The owners of the group $($Entry.GroupId) were not read: $($_.Exception.Message)"
        return 'OwnerNotRead'
    }
    if ($owners.id -contains $witness.Id) { 'Owner' } else { 'Found' }
}

function Get-MtDexpoWitnessGroupId {
    <#
    .SYNOPSIS
    Returns the IDs of the groups that the witness is in, read once per run, or nothing when they were not read.

    .DESCRIPTION
    Read when a test needs them, past Maester's cache, and not taken from the sign-in of the witness: a membership can
    change in between. The request lists the groups that the account is in, directly or through another group. The
    groups themselves, with their type and visibility, are kept in WitnessGroupObjects for MP.DEXPO.1001.

    .LINK
    https://learn.microsoft.com/graph/api/user-list-transitivememberof
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        # The results kept for this run.
        [Parameter(Mandatory)]
        [object] $Run
    )

    if ($null -ne $Run.IsWitnessGroupRead) { return $(if ($Run.IsWitnessGroupRead) { $Run.WitnessGroups } else { $null }) }
    $ids = @{}
    try {
        $groups = @(Invoke-MtGraphRequest -RelativeUri "users/$($Run.Witness.Witness.Id)/transitiveMemberOf/microsoft.graph.group" -Select 'id', 'groupTypes', 'visibility' -QueryParameters @{ '$count' = 'true' } -DisableCache -ErrorAction Stop | Where-Object { $_.id })
        foreach ($group in $groups) { $ids[([string]$group.id).ToLowerInvariant()] = $true }
    } catch {
        Write-Verbose "The groups of the witness were not read: $($_.Exception.Message)"
        $Run.IsWitnessGroupRead = $false
        return $null
    }
    $Run.WitnessGroups = $ids
    $Run.WitnessGroupObjects = $groups
    $Run.IsWitnessGroupRead = $true
    $ids
}

function Get-MtDexpoWitnessGroupList {
    <#
    .SYNOPSIS
    Returns the groups of the witness for a test: those read during the run, or else those read at its sign-in.

    .DESCRIPTION
    MP.DEXPO.1001, MP.DEXPO.1002 and MP.DEXPO.1003 use the same groups. Returns Groups and IsFallback, which is $true
    when the groups of the sign-in were used: a membership can have changed since, and the test says so.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        # The results kept for this run.
        [Parameter()]
        [AllowNull()]
        [object] $Run,

        # The state of the witness connection, when the run has none.
        [Parameter()]
        [AllowNull()]
        [object] $State
    )

    if ($Run -and $Run.Witness) {
        $null = Get-MtDexpoWitnessGroupId -Run $Run
        if ($Run.IsWitnessGroupRead) { return [pscustomobject]@{ Groups = @($Run.WitnessGroupObjects); IsFallback = $false } }
        if (-not $State) { $State = $Run.Witness }
    }
    [pscustomobject]@{ Groups = @(if ($State) { $State.Witness.Groups }); IsFallback = $true }
}

function Format-MtDexpoPublicSite {
    <#
    .SYNOPSIS
    Writes why a site whose permissions were not read is listed, and whether the witness confirms it. The words are the
    same in every result.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        # What Get-MtDexpoWitnessAccess returned for the site.
        [Parameter(Mandatory)]
        [string] $Access
    )

    $group = 'Its Microsoft 365 group is public, which opens the site by default'
    if ($Access -eq 'Found') { return "$group. SharePoint search returned content from it to the witness, which is neither a member nor an owner of its group. Its permissions and the access to its files were not checked" }
    $found = switch ($Access) {
        'Member' { '. The witness account found content in it, but it is a member of the group' }
        'Owner' { '. The witness account found content in it, but it is an owner of the group' }
        'SiteOwner' { '. The witness account found content in it, but it is the owner of the site in the list of sites' }
        'MemberNotRead' { '. The witness account found content in it, but the members of the group were not read' }
        'OwnerNotRead' { '. The witness account found content in it, but the owners of the group were not read' }
    }
    "Not confirmed: its permissions were not read. $group$found"
}

function Format-MtDexpoPublicCount {
    <#
    .SYNOPSIS
    Writes how many sites a public group opens by default, and how many of them the witness confirms.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        # How many of these sites the witness confirms.
        [Parameter(Mandatory)]
        [int] $Found,

        # How many are not confirmed.
        [Parameter(Mandatory)]
        [int] $Unconfirmed,

        # Whether these sites come on top of open sites that were read.
        [Parameter()]
        [switch] $IsMore
    )

    $count = $Found + $Unconfirmed
    $more = if ($IsMore) { ' more' } else { '' }
    if ($count -eq 1) {
        $end = if ($Found) { ', but SharePoint search returned content from it to the witness.' } else { ', so this is not confirmed.' }
        return "1$more site has a public Microsoft 365 group, which opens it to the whole company by default. Its permissions were not read$end"
    }
    $end = if (-not $Found) { ', so this is not confirmed.' }
    elseif (-not $Unconfirmed) { ', but SharePoint search returned content from each of them to the witness.' }
    else { ". SharePoint search returned content from $Found of them to the witness. The other$(if ($Unconfirmed -gt 1) { " $Unconfirmed are" } else { ' one is' }) not confirmed." }
    "$count$more sites have a public Microsoft 365 group, which opens them to the whole company by default. Their permissions were not read$end"
}
