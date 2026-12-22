function Get-MtDexpoFoundSite {
    <#
    .SYNOPSIS
    Returns the sites that Microsoft Search shows to the witness, with their document counts, and those left out.

    .DESCRIPTION
    The list of sites comes from the two content queries: everything the witness finds, then the documents alone. The
    third query only links a site to its Microsoft 365 group. It never adds or removes a site, because it does not
    return a site where the witness can open a few files but not the site itself.

    Left out, because any employee is expected to see them:
    - the witness's own OneDrive;
    - the site of a private group the witness was added to, unless that group holds at least the share of the active
      members of the tenant set by Dexpo.WholeCompanyPercent.

    The site of a public group stays in the list, even when the witness is a member: it is open to the whole company.
    A site whose group, visibility or size cannot be read stays too.

    The groups of the witness are those read during the run, as in MP.DEXPO.1002. When they cannot be read, those read at
    its sign-in are used, and GroupNote says so.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        # The connection that Connect-MtDexpoWitness kept.
        [Parameter(Mandatory)]
        [object] $State,

        # The share of the active members, in percent, from which a group is reported as large.
        [Parameter()]
        [ValidateRange(1, 100)]
        [int] $WholeCompanyPercent = 50,

        # The largest number of sites the search can count.
        [Parameter()]
        [ValidateRange(1, 500)]
        [int] $MaximumSites = 500,

        # The results kept for this run, which hold the waiting budget.
        [Parameter()]
        [object] $Run
    )

    $everything = Invoke-MtDexpoSearch -State $State -Run $Run -Query '*' -MaximumSites $MaximumSites
    # Site pages count as documents for the search, so they are taken out.
    $documents = Invoke-MtDexpoSearch -State $State -Run $Run -Query 'IsDocument:true NOT contentclass:STS_ListItem_WebPageLibrary' -MaximumSites $MaximumSites

    # The state of each count, before they are merged: a count that holds items without any site cannot be explained by
    # the other one.
    $queries = @(foreach ($answer in $everything, $documents) {
            $sites = @($answer.Sites | Where-Object { -not [string]::IsNullOrWhiteSpace($_.Url) })
            [pscustomobject]@{ Sites = $sites; Unlinked = $sites.Count -lt $answer.Sites.Count -or ($answer.Total -gt 0 -and $sites.Count -eq 0) }
        })
    $found = @{}
    foreach ($site in $queries[0].Sites) { $found[$site.Url.ToLowerInvariant()] = [pscustomobject]@{ Url = $site.Url; Documents = [long]0; GroupId = $null; LeftOut = $null } }
    foreach ($site in $queries[1].Sites) {
        $key = $site.Url.ToLowerInvariant()
        if (-not $found.ContainsKey($key)) { $found[$key] = [pscustomobject]@{ Url = $site.Url; Documents = [long]0; GroupId = $null; LeftOut = $null } }
        $found[$key].Documents = $site.Count
    }
    # Each count has its own limit: when the count of documents reached it, a site outside it has an unknown number.
    if ($documents.Sites.Count -ge $MaximumSites) {
        $counted = @{}; foreach ($site in $queries[1].Sites) { $counted[$site.Url.ToLowerInvariant()] = $true }
        foreach ($site in $found.Values) { if (-not $counted.ContainsKey($site.Url.ToLowerInvariant())) { $site | Add-Member -NotePropertyName DocumentsKnown -NotePropertyValue $false -Force } }
    }
    # A partial answer or a missing site address can leave documents out of the count for a site.
    if ($documents.IsPartial -or $queries[1].Unlinked) { foreach ($site in $found.Values) { if ($site.Documents -eq 0) { $site | Add-Member -NotePropertyName DocumentsKnown -NotePropertyValue $false -Force } } }

    # The groups the witness was added to by name, which are the only ones that can leave a site out. Read now: a
    # membership can change after the sign-in.
    $groupNote = ''
    $list = Get-MtDexpoWitnessGroupList -Run $Run -State $State
    $witnessGroups = $list.Groups
    if ($list.IsFallback) { $groupNote = 'The groups of the witness were not read during the run: those read at its sign-in were used to leave sites out.' }
    $ownGroups = @{}
    foreach ($group in $witnessGroups) {
        if ($group.groupTypes -contains 'Unified' -and $group.groupTypes -notcontains 'DynamicMembership' -and $group.visibility -in 'Private', 'HiddenMembership') { $ownGroups[[string]$group.id] = $group }
    }
    # The rows that link a site to its group come in pages: a partial page, or pages that stop at the limit of the
    # search, leave the link incomplete. A site left out on such a link cannot lead to a pass.
    $isGroupLinkPartial = $false
    if ($ownGroups.Count -gt 0 -and $found.Count -gt 0) {
        $start = 0
        do {
            $page = Invoke-MtDexpoSearch -State $State -Run $Run -Query 'contentclass:STS_Site' -Property 'SPSiteURL', 'GroupId' -StartRow $start
            if ($page.IsPartial) { $isGroupLinkPartial = $true }
            foreach ($row in $page.Rows) {
                $key = ([string]$row['SPSiteURL']).TrimEnd('/').ToLowerInvariant()
                if ($row['GroupId'] -and $found.ContainsKey($key)) { $found[$key].GroupId = [string]$row['GroupId'] }
            }
            $start += 500
        } while ($page.Rows.Count -eq 500 -and $start -le 50000)
        if ($page.Rows.Count -eq 500) { $isGroupLinkPartial = $true }
    }

    # Only the exact address can be left out, and only when SharePoint administration confirms its owner: another account
    # can give the same address, such as new.hire and new_hire. With a number or an ID at the end, it can be another
    # person's OneDrive too. Such a site stays, and cannot lead to a pass.
    $personal = Get-MtDexpoPersonalSitePattern -UserPrincipalName $State.Witness.UserPrincipalName -SharePointUrl $State.SharePointUrl
    $variant = Get-MtDexpoPersonalSitePattern -UserPrincipalName $State.Witness.UserPrincipalName -SharePointUrl $State.SharePointUrl -WithSuffix
    $ownerReadFailed = $false
    $privateSizes = @{}
    foreach ($site in $found.Values) {
        if ($site.Url -match $personal) {
            if (Test-MtDexpoWitnessOneDrive -Url $site.Url -UserPrincipalName $State.Witness.UserPrincipalName -Run $Run -ReadFailed ([ref]$ownerReadFailed)) { $site.LeftOut = 'OneDrive' }
            else { $site | Add-Member -NotePropertyName MaybeWitnessOneDrive -NotePropertyValue $true -Force }
            continue
        }
        if ($site.Url -match $variant) { $site | Add-Member -NotePropertyName MaybeWitnessOneDrive -NotePropertyValue $true -Force; continue }
        if (-not $site.GroupId -or -not $ownGroups.ContainsKey($site.GroupId)) { continue }
        $id = $site.GroupId
        $hidden = $ownGroups[$id].visibility -eq 'HiddenMembership'
        if ($null -eq $Run.Groups) {
            $wide = Test-MtDexpoWholeCompanyGroup -GroupId $id -WholeCompanyPercent $WholeCompanyPercent -IsHidden:$hidden
        } else {
            if (-not $privateSizes.ContainsKey($id)) {
                $known = $Run.Groups[$id]
                $size = if ($known) { $known.Size } else { (Measure-MtDexpoGroup -GroupId $id -IsHidden:$hidden).Size }
                $privateSizes[$id] = $size
            }
            $wide = if ($privateSizes[$id]) { $privateSizes[$id].Percent -ge $WholeCompanyPercent }
        }
        if ($wide -eq $false) { $site.LeftOut = 'PrivateGroup' }
    }

    [pscustomobject]@{
        Sites        = @($found.Values | Where-Object { -not $_.LeftOut } | Sort-Object @{ Expression = 'Documents'; Descending = $true }, Url)
        LeftOut      = @($found.Values | Where-Object { $_.LeftOut } | Sort-Object Url)
        ItemCount    = [math]::Max([long]$everything.Total, [long]$documents.Total)
        OwnerReadFailed = $ownerReadFailed
        PrivateSizes = $privateSizes
        LimitReached = $everything.Sites.Count -ge $MaximumSites -or $documents.Sites.Count -ge $MaximumSites
        IsPartial    = $everything.IsPartial -or $documents.IsPartial
        GroupNote    = $groupNote
        HasUnlinkedItems = $queries[0].Unlinked -or $queries[1].Unlinked
        IsGroupLinkPartial = $isGroupLinkPartial
    }
}

function Update-MtDexpoFoundThreshold {
    <#
    .SYNOPSIS
    Applies the new threshold to the private group sites already found, without a new search or group count.
    #>
    [CmdletBinding()]
    param(
        # The results kept for this run, with the new threshold.
        [Parameter(Mandatory)]
        [object] $Run
    )

    $found = $Run.Found
    if (-not $found.PrivateSizes) { return }
    $sites = @($found.Sites) + @($found.LeftOut)
    foreach ($site in $sites) {
        if (-not $site.GroupId -or $site.LeftOut -in 'OneDrive', 'Owned') { continue }
        $size = $found.PrivateSizes[$site.GroupId]
        if ($size) { $site.LeftOut = if ($size.Percent -lt $Run.WholeCompanyPercent) { 'PrivateGroup' } }
    }
    $found.Sites = @($sites | Where-Object { -not $_.LeftOut } | Sort-Object @{ Expression = 'Documents'; Descending = $true }, Url)
    $found.LeftOut = @($sites | Where-Object { $_.LeftOut } | Sort-Object Url)
}

function Test-MtDexpoWitnessOneDrive {
    <#
    .SYNOPSIS
    Returns whether SharePoint administration confirms that a OneDrive belongs to the witness, by a read that changes
    nothing. Returns $false when that cannot be read.

    .DESCRIPTION
    The address of a OneDrive comes from the account, with its special characters turned into underscores: two accounts
    can give the same one ([View the list of OneDrive URLs](https://learn.microsoft.com/sharepoint/list-onedrive-urls)).
    The owner of the site is read with the connection of DEXPO.SharePointAdmin.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        # The address of the OneDrive.
        [Parameter(Mandatory)]
        [string] $Url,

        # The account of the witness.
        [Parameter(Mandatory)]
        [string] $UserPrincipalName,

        # The results kept for this run.
        [Parameter()]
        [AllowNull()]
        [object] $Run,

        # Distinguish a failed read from a different owner.
        [Parameter()]
        [ref] $ReadFailed
    )

    if (-not $Run -or -not $Run.SharePoint) { return $false }
    try {
        for ($attempt = 1; ; $attempt++) {
            Assert-MtDexpoSharePointGo -Run $Run
            try { $site = Get-SPOSite -Identity $Url -ErrorAction Stop; break } catch {
                if (-not (Wait-MtDexpoThrottle -ErrorRecord $_ -Run $Run -Attempt $attempt)) { throw }
            }
        }
    } catch {
        if ($ReadFailed) { $ReadFailed.Value = $true }
        Write-Verbose "The owner of a OneDrive was not read: $($_.Exception.Message)"
        return $false
    }
    $owner = ([string]$site.Owner -split '\|')[-1]
    [bool]($owner -and $owner -eq $UserPrincipalName)
}

function Get-MtDexpoPersonalSitePattern {
    <#
    .SYNOPSIS
    Returns the pattern that matches the address of the witness's own OneDrive, or with -WithSuffix the same address
    with a number or a GUID at the end.

    .DESCRIPTION
    OneDrive builds the address from the user principal name, with special characters turned into underscores. It can
    add a number or a GUID at the end when the address is already taken. Such an address can also belong to another
    person whose account gives the same name, such as new.hire and new_hire: it is never left out.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        # The user principal name of the witness.
        [Parameter(Mandatory)]
        [string] $UserPrincipalName,

        # The SharePoint address of the tenant.
        [Parameter(Mandatory)]
        [string] $SharePointUrl,

        # The address with a number or a GUID at the end.
        [Parameter()]
        [switch] $WithSuffix
    )

    $hostName = ([uri]$SharePointUrl).Host -replace '\.sharepoint\.com$', '-my.sharepoint.com'
    $name = [regex]::Replace($UserPrincipalName, '[^A-Za-z0-9-]', '_')
    $base = "^https://$([regex]::Escape($hostName))/personal/$([regex]::Escape($name))"
    if ($WithSuffix) { "$base(\d+|_?[0-9a-f]{8}(-?[0-9a-f]{4}){3}-?[0-9a-f]{12})/?$" } else { "$base/?$" }
}
