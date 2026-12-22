function Get-MtDexpoSiteFact {
    <#
    .SYNOPSIS
    Returns what helps to decide about one site: its owner, its label, its last change, whether Restricted Content
    Discovery is on, and the signals that add up.

    .DESCRIPTION
    A signal is a reason to look at the site sooner: guests can get in, nobody owns it, every owner of its Microsoft 365
    group is a disabled account, it has no sensitivity label, or nothing changed in it for a long time. Two signals or
    more make the level High, one makes it Medium, none makes it Low. What could not be read is never a signal.

    Restricted Content Discovery (RCD) is a protection, not a signal. It comes with the read that gives the label and the
    owner. Only On is ever written: the SharePoint Online module gives the same answer when the setting is off and when
    SharePoint does not return it.

    Returns Owner, People (the owners that are people, so that a result can record them), Label, LastChange, Rcd,
    Rac, InformationBarriersMode, DetailsRead, Signals and Level. Access restrictions can override a permission.

    .LINK
    https://learn.microsoft.com/sharepoint/restricted-content-discovery
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        # The address of the site.
        [Parameter(Mandatory)]
        [string] $Url,

        # The results kept for this run.
        [Parameter(Mandatory)]
        [object] $Run,

        # The number of days without a change before a site is considered stale.
        [Parameter(Mandatory)]
        [int] $StaleDays,

        # Takes what the list of sites says and reads nothing more, when a limit was reached: there can be thousands of sites.
        [Parameter()]
        [switch] $FromList
    )

    $key = Get-MtDexpoSiteKey -Url $Url
    $opening = $Run.Openings[$key]
    $status = if ($opening) { [string]$opening.Status } else { '' }
    # A test with another number of days reads the site again: the signals depend on it.
    if ($Run.Facts.ContainsKey($key) -and $Run.Facts[$key].StaleDays -eq $StaleDays) {
        $known = $Run.Facts[$key]
        # The permissions were read since: the signal that comes from them is computed again, nothing is read again.
        if ($known.OpeningStatus -ne $status) { Update-MtDexpoSiteSignal -Fact $known -Opening $opening -Status $status }
        return $known
    }
    if (-not $FromList -and $status -ne 'Read') { $Run.UnreadFacts++ }
    $signals = [System.Collections.Generic.List[string]]::new()
    $entry = $Run.Catalog[$key]

    # The list of sites leaves out the label, and the owner when it is a group or a role, so it takes a read of its own.
    # Restricted Content Discovery comes with it.
    $detail = $null
    # Assert-MtDexpoSharePointGo stops the read once SharePoint kept asking to slow down.
    for ($attempt = 1; $entry -and -not $detail -and -not $FromList; $attempt++) {
        try { Assert-MtDexpoSharePointGo -Run $Run; $detail = Get-SPOSite -Identity $entry.Url -ErrorAction Stop } catch {
            if (Wait-MtDexpoThrottle -ErrorRecord $_ -Run $Run -Attempt $attempt) { continue }
            Write-Verbose "The site $Url was not read: $($_.Exception.Message)"
        }
        break
    }
    $owner = if ($entry -and -not $FromList) { Get-MtDexpoSiteOwner -Entry $entry -Detail $detail } else { [pscustomobject]@{ Text = 'Not read'; People = @(); State = 'NotRead' } }
    # Only an owner that SharePoint returned as empty is an absence. Graph can leave the owners of a group out.
    if ($owner.State -eq 'NoOwnerConfirmed') { $signals.Add('no owner') } elseif ($owner.IsInactive) { $signals.Add('no active owner') }

    $label = 'Not read'
    if ($detail -and $detail.PSObject.Properties['SensitivityLabel']) {
        $value = [string]$detail.SensitivityLabel
        $label = if (-not $value -or $value -eq [string][guid]::Empty) { 'None' } elseif ($value -as [guid]) { 'Yes' } else { $value }
    }
    if ($label -eq 'None') { $signals.Add('no label') }
    $rcd = if ($FromList -or -not $detail) { 'Not read' } elseif ($detail -and $detail.RestrictContentOrgWideSearch -eq $true) { 'On' } else { '' }
    $rac = switch ([string]$detail.RestrictedAccessControl) {
        'True' { 'On' }
        'False' { 'Off' }
        default { 'Not read' }
    }
    $mode = if ($detail -and $detail.PSObject.Properties['InformationBarriersMode']) { $detail.InformationBarriersMode }
    $barriers = if ($null -eq $mode) {
        'Not read'
    } elseif ($mode -is [string] -and $mode.Length -eq 0) {
        'Not set'
    } else {
        [string]$mode
    }

    $lastChange = if ($entry -and $entry.LastChange) { $entry.LastChange.ToString('yyyy-MM-dd', [System.Globalization.CultureInfo]::InvariantCulture) } else { 'Not read' }
    if ($entry -and $entry.LastChange -and $entry.LastChange -lt [datetime]::UtcNow.AddDays(-$StaleDays)) { $signals.Add("no change for $StaleDays days") }

    $fact = [pscustomobject]@{
        Owner = $owner.Text; People = $owner.People; OwnerState = $owner.State; Label = $label; LastChange = $lastChange; Rcd = $rcd; RcdCause = $(if ($rcd -eq 'Not read') { if ($FromList -or $Run.IsThrottled) { 'Limit' } else { 'DetailsUnavailable' } })
        Rac = $rac; InformationBarriersMode = $barriers; DetailsRead = [bool]$detail
        BaseSignals = $signals.ToArray(); Signals = @(); Level = 'Low'; StaleDays = $StaleDays; OpeningStatus = $status
    }
    Update-MtDexpoSiteSignal -Fact $fact -Opening $opening -Status $status
    # Not kept when it comes from the list alone: another test can read the site.
    if (-not $FromList) { $Run.Facts[$key] = $fact }
    $fact
}

function Update-MtDexpoSiteSignal {
    <#
    .SYNOPSIS
    Sets the signals and the level of a site from what was read on it, the permissions included.

    .DESCRIPTION
    The signal "guests" comes from the permissions: a wide group that lets guests in, or any right given to Everyone,
    a right that does not show the items included. The other signals come from the owner, the label and the last change.
    #>
    [CmdletBinding()]
    param(
        # The facts of the site.
        [Parameter(Mandatory)]
        [object] $Fact,

        # The permissions of the site, as Get-MtDexpoSiteOpening returns them, or nothing.
        [Parameter()]
        [AllowNull()]
        [object] $Opening,

        # The status of that read.
        [Parameter()]
        [AllowEmptyString()]
        [string] $Status = ''
    )

    $signals = [System.Collections.Generic.List[string]]::new()
    $guests = $Opening -and (@(@($Opening.Openings) + @($Opening.Below) | Where-Object { $_.Guests.Included -eq $true }).Count -gt 0 -or @(@($Opening.Openings) + @($Opening.Below) + @($Opening.NoItems) | Where-Object { $_.Kind -eq 'Everyone' }).Count -gt 0)
    if ($guests) { $signals.Add('guests') }
    foreach ($signal in @($Fact.BaseSignals)) { $signals.Add($signal) }
    $Fact.Signals = $signals.ToArray()
    $Fact.Level = if ($signals.Count -ge 2) { 'High' } elseif ($signals.Count -eq 1) { 'Medium' } else { 'Low' }
    $Fact.OpeningStatus = $Status
}

function Test-MtDexpoFromList {
    <#
    .SYNOPSIS
    Returns whether a site that was not read gets only what the list of sites says about it.

    .DESCRIPTION
    Its owner, its label and Restricted Content Discovery take a read of their own. A large company can have thousands of
    public groups, so at most MaximumSites of the sites that were not read get one.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        # The address of the site.
        [Parameter(Mandatory)]
        [string] $Url,

        # The results kept for this run.
        [Parameter(Mandatory)]
        [object] $Run
    )

    $key = Get-MtDexpoSiteKey -Url $Url
    $opening = $Run.Openings[$key]
    if ($Run.Facts.ContainsKey($key) -or ($opening -and $opening.Status -eq 'Read')) { return $false }
    -not $opening -or $Run.UnreadFacts -ge $Run.MaximumSites
}

function Get-MtDexpoSiteOwner {
    <#
    .SYNOPSIS
    Returns the owner of a site as a short text, 'None' when SharePoint returns none (State NoOwnerConfirmed), 'No user
    owner returned' when Graph returns no owner for its group (State NoUserOwnerReturned), and 'Not read' when that is
    not known (State NotRead), with the
    people that the text names, and whether every owner is a disabled account (IsInactive).

    .DESCRIPTION
    The owner of a site can be a person, the owners of its Microsoft 365 group, or a directory role, as on the root site.
    A person is shown by the account. A role or an application is not a person: it keeps its name, and is not recorded.

    Whether an owner is disabled comes with the owners of a group, in the same request. For a site without a group it is
    not known, and IsInactive stays empty. An owner whose state is not returned counts as active, as in MT.1204.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        # The site, from the list of SharePoint administration.
        [Parameter(Mandatory)]
        [object] $Entry,

        # The same site, read on its own, or nothing when that failed.
        [Parameter()]
        [AllowNull()]
        [object] $Detail
    )

    if (-not $Entry.GroupId) {
        $owner = if ($Detail -and $Detail.Owner) { [string]$Detail.Owner } else { $Entry.Owner }
        # The list alone does not prove that a site has no owner.
        # A detail without the property says nothing: only an empty owner that SharePoint returned is an absence.
        if (-not $owner) { return $(if ($Detail -and $Detail.PSObject.Properties['Owner']) { [pscustomobject]@{ Text = 'None'; People = @(); State = 'NoOwnerConfirmed' } } else { [pscustomobject]@{ Text = 'Not read'; People = @(); State = 'NotRead' } }) }
        $id = ($owner -split '\|')[-1]
        if (-not ($id -as [guid])) {
            $person = New-MtDexpoPerson -Account $id
            return [pscustomobject]@{ Text = $person.Text; People = @($person) }
        }
        try { $object = Invoke-MtGraphRequest -RelativeUri "directoryObjects/$id" -ErrorAction Stop } catch { Write-Verbose "The owner $id was not read: $($_.Exception.Message)"; $object = $null }
        return ConvertTo-MtDexpoOwner -Id $id -DirectoryObject $object
    }
    # A site that belongs to a Microsoft 365 group has the owners of the group.
    try { $owners = @(Read-MtDexpoGroupOwner -GroupId $Entry.GroupId) } catch {
        Write-Verbose "The owners of the group $($Entry.GroupId) were not read: $($_.Exception.Message)"
        return [pscustomobject]@{ Text = 'Not read'; People = @(); State = 'NotRead' }
    }
    # Graph returns the owners that it can show: an empty answer means that no user owner was returned, not that the
    # group has none.
    if ($owners.Count -eq 0) { return [pscustomobject]@{ Text = 'No user owner returned'; People = @(); State = 'NoUserOwnerReturned' } }
    $shown = @($owners | Select-Object -First 2 | ForEach-Object { ConvertTo-MtDexpoOwner -Id $_.id -DirectoryObject $_ })
    $names = $shown.Text -join ', '
    [pscustomobject]@{ Text = $(if ($owners.Count -gt 2) { "$names and $($owners.Count - 2) more" } else { $names }); People = @($shown.People); IsInactive = @($owners | Where-Object { $_.accountEnabled -ne $false }).Count -eq 0 }
}

function Read-MtDexpoGroupOwner {
    <#
    .SYNOPSIS
    Reads the owners of a Microsoft 365 group. The request is always the same, so Maester sends it once for each group.
    #>
    [CmdletBinding()]
    param(
        # The ID of the group.
        [Parameter(Mandatory)]
        [string] $GroupId
    )

    Invoke-MtGraphRequest -RelativeUri "groups/$GroupId/owners" -Select 'id', 'displayName', 'userPrincipalName', 'accountEnabled' -ErrorAction Stop | Where-Object { $_.id }
}

function ConvertTo-MtDexpoOwner {
    <#
    .SYNOPSIS
    Returns the text of one owner from Microsoft Entra ID, and the person it names, if it is one.

    .DESCRIPTION
    Microsoft Graph can give the Global Administrator role its old name, "Company Administrator". The role is recognized by
    the ID of its template, never by a name. The name that Graph gives is added when it is another one.

    .LINK
    https://learn.microsoft.com/entra/identity/role-based-access-control/permissions-reference#global-administrator
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        # The ID of the owner.
        [Parameter(Mandatory)]
        [string] $Id,

        # The owner as Microsoft Graph returns it, or nothing when that failed.
        [Parameter()]
        [AllowNull()]
        [object] $DirectoryObject
    )

    if ($DirectoryObject.'@odata.type' -and $DirectoryObject.'@odata.type' -ne '#microsoft.graph.user') {
        $name = [string]$DirectoryObject.displayName
        if ($DirectoryObject.roleTemplateId -eq '62e90394-69f5-4237-9190-012177145e10') {
            $name = if ($name -and $name -ne 'Global Administrator') { "Global Administrator ($name)" } else { 'Global Administrator' }
        }
        return [pscustomobject]@{ Text = $(if ($name) { $name } else { $Id }); People = @() }
    }
    $person = New-MtDexpoPerson -Id $Id -Account $DirectoryObject.userPrincipalName
    [pscustomobject]@{ Text = $person.Text; People = @($person) }
}

function Format-MtDexpoOwner {
    <#
    .SYNOPSIS
    Writes the owner of a site, safe for a table of the report. The account of a person is shown as it is in the tenant.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        # What Get-MtDexpoSiteFact returned for the site.
        [Parameter(Mandatory)]
        [object] $Fact
    )

    # The pack joins the owners with commas, which stay next to the accounts.
    $safe = Get-MtSafeMarkdown -Text (Add-MtDexpoAccountSpace -Text $Fact.Owner)
    foreach ($person in $Fact.People) { $safe = $safe.Replace((Get-MtSafeMarkdown -Text $person.Text), $person.Text) }
    $safe
}

function Get-MtDexpoSiteReason {
    <#
    .SYNOPSIS
    Says why the witness finds a site, from the surest reason to the least sure.

    .DESCRIPTION
    1. A wide group can see the items of the site, through a site group or directly: read on the site.
    2. A wide group has Limited Access: something below the site level is shared with it. Read on the site. Another
       right that does not show the items is only described: nothing says that something is shared.
    3. Its permissions were not read, and its Microsoft 365 group is public: deduced, because Microsoft opens the site of
       a public group by default. The text says whether the witness confirms it. A site that was read needs no guess.
    4. Not explained: the rights on the site were read, and no wide group has one.
    5. Not read, with the reason.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        # The address of the site.
        [Parameter(Mandatory)]
        [string] $Url,

        # The results kept for this run.
        [Parameter(Mandatory)]
        [object] $Run
    )

    $entry = $Run.Catalog[(Get-MtDexpoSiteKey -Url $Url)]
    $opening = if ($entry) { Get-MtDexpoSiteOpening -Url $entry.Url -Run $Run } else { $null }
    if ($opening -and $opening.Status -eq 'Read') {
        $reason = @(
            if ($opening.Openings.Count -gt 0) { $opening.Openings | ForEach-Object { Format-MtDexpoOpening -Opening $_ } }
            if ($opening.Unknown.Count -gt 0) { Format-MtDexpoUnknown -Opening $opening }
            if ($opening.Openings.Count -eq 0 -and $opening.Unknown.Count -eq 0) {
                if ($opening.Below.Count -gt 0) { Format-MtDexpoBelow -Below $opening.Below }
                elseif ($opening.NoItems.Count -gt 0) { Format-MtDexpoBelow -Below $opening.NoItems -NoItems }
            }
            if ($opening.UnknownLimited.Count -gt 0) { 'Unresolved permission without View Items' }
        )
        if ($reason.Count) { return $reason -join '; ' }
        return 'Not explained: the permissions of the site do not open it to the whole company'
    }

    if (Test-MtDexpoPublicSite -Entry $entry -Run $Run) { return Format-MtDexpoPublicSite -Access (Get-MtDexpoWitnessAccess -Entry $entry -Run $Run) }
    if (-not $entry) { return $(if (([uri]$Url).Host -like '*-my.sharepoint.com') { 'Not read: OneDrive ownership was not verified' } else { 'Not read: SharePoint administration does not list this site' }) }
    $reason = switch ($opening.Status) {
        'Closed' { 'Not read: the site is locked with no access, or archived' }
        'OverLimit' { "Not read: over the limit of $($Run.MaximumSites) sites read" }
        'OverAttempts' { "Not read: over the limit of $($Run.MaximumSiteAttempts) attempts" }
        'Reserved' { 'Not read: the remaining places are reserved for sites you administer' }
        'Throttled' { 'Not read: SharePoint asked to slow down' }
        'AccessDenied' { "Not read: SharePoint refused it, most likely because you don't administer this site" }
        'NoAnswer' { 'Not read: no answer from SharePoint before the timeout' }
        'SessionEnded' { 'Not read: the SharePoint session ended (HTTP 401)' }
        default { 'Not read: the permission read failed' }
    }
    if (Test-MtDexpoPublicSite -Entry $entry -Run $Run -UnknownVisibility) { $reason += '. Microsoft 365 group visibility unknown' }
    $reason
}

function Format-MtDexpoUnknown {
    <#
    .SYNOPSIS
    Says what remains unknown about rights that include View Items.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        # The result of the permission read.
        [Parameter(Mandatory)]
        [object] $Opening
    )

    $reasons = @(
        if ($Opening.Unknown.Count -gt $Opening.SizeNotRead.Count + $Opening.Deleted.Count) { 'an entry of its permissions was not identified' }
        if ($Opening.SizeNotRead.Count) { 'a group was identified but its size was not read' }
        if ($Opening.Deleted.Count) { 'an object is no longer in the directory' }
    )
    if ($reasons.Count) { "Unresolved permission: $($reasons -join '; ')" }
}

function Format-MtDexpoOpening {
    <#
    .SYNOPSIS
    Writes who a site is open to, and how: through which site group or directly, with the right as SharePoint shows it
    and its type, for information.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        # One opening, from Get-MtDexpoSiteOpening.
        [Parameter(Mandatory)]
        [object] $Opening
    )

    $share = if ($null -ne $Opening.Share) { " ($([math]::Floor($Opening.Share))% of the active members)" } else { '' }
    $how = if ($Opening.SiteGroup) { "in $($Opening.SiteGroup)" } else { 'directly on the site' }
    "$($Opening.Name)$share, $how ($(Format-MtDexpoRight -Entry $Opening))"
}

function Format-MtDexpoBelow {
    <#
    .SYNOPSIS
    Writes that something below the site level is shared with the whole company, with which group and which right. With
    -NoItems, writes only that the right does not show the items of the site.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        # The groups whose right does not show the items of the site, from Get-MtDexpoSiteOpening.
        [Parameter(Mandatory)]
        [object[]] $Below,

        # The right is not Limited Access: nothing says that something below is shared.
        [Parameter()]
        [switch] $NoItems
    )

    "$(if ($NoItems) { "A right that doesn't show the items of the site" } else { 'Shared below the site level' }): $(@($Below | ForEach-Object { "$($_.Name)$(if ($_.SiteGroup) { " in $($_.SiteGroup)" } else { ' given directly' }) ($(if ($null -ne $_.Share) { "$([math]::Floor($_.Share))% of the active members; " })$(Format-MtDexpoRight -Entry $_))" }) -join ', ')"
}

function Format-MtDexpoRight {
    <#
    .SYNOPSIS
    Writes a right as SharePoint shows it, with its type. The type is there for information: it decides nothing.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        # One entry of Openings or Below, from Get-MtDexpoSiteOpening.
        [Parameter(Mandatory)]
        [object] $Entry
    )

    $types = @($Entry.Types)
    "$($Entry.Right)$(if ($types.Count -gt 0) { ", type$(if ($types.Count -gt 1) { 's' }) $($types -join ', ')" })"
}

function Format-MtDexpoNotFound {
    <#
    .SYNOPSIS
    Writes, for an open site that the witness does not find, that Restricted Content Discovery is on. Empty otherwise.

    .DESCRIPTION
    Two facts side by side, not a proof: the site can also be too recent for the index, or taken out of search in its own
    settings.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        # The site: whether it is open to the whole company, read on the site or deduced from its public group.
        [Parameter(Mandatory)]
        [bool] $IsOpen,

        # Whether the witness searched.
        [Parameter(Mandatory)]
        [bool] $IsSearched,

        # Whether the witness found the site, even when it is left out of the result.
        [Parameter(Mandatory)]
        [bool] $IsFound,

        # What Get-MtDexpoSiteFact returned for the site.
        [Parameter(Mandatory)]
        [object] $Fact
    )

    if ($IsOpen -and $IsSearched -and -not $IsFound -and $Fact.Rcd -eq 'On') { '. Not found by the witness: Restricted Content Discovery is on' } else { '' }
}

function Format-MtDexpoWideHolder {
    <#
    .SYNOPSIS
    Names who holds the rights of a list of entries: the whole company, a large group, or both.

    .DESCRIPTION
    Only Everyone and Everyone except external users are the whole company. A group that holds at least the share set
    by Dexpo.WholeCompanyPercent is named as such, by its kind, never by its name.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        # The entries, with their Kind.
        [Parameter()]
        [AllowEmptyCollection()]
        [object[]] $Entry = @(),

        # The share of the active members, in percent, from which a group is reported as large.
        [Parameter(Mandatory)]
        [int] $WholeCompanyPercent
    )

    $kinds = @($Entry | ForEach-Object { [string]$_.Kind } | Select-Object -Unique)
    $group = "a group that holds $WholeCompanyPercent% or more of the active members"
    if (@($kinds | Where-Object { $_ -eq 'DirectoryObject' }).Count -eq 0) { 'the whole company' }
    elseif (@($kinds | Where-Object { $_ -ne 'DirectoryObject' }).Count -eq 0) { $group }
    else { "the whole company or $group" }
}
