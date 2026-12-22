function Get-MtDexpoSiteCatalog {
    <#
    .SYNOPSIS
    Returns the sites that SharePoint administration lists, by address, read once per run. OneDrive is not in the list.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        # The results kept for this run.
        [Parameter(Mandatory)]
        [object] $Run
    )

    if ($Run.Catalog) { return $Run.Catalog }
    Import-MtDexpoSharePointModule
    $sites = $null
    for ($attempt = 1; $null -eq $sites; $attempt++) {
        Assert-MtDexpoSharePointGo -Run $Run
        try { $sites = @(Get-SPOSite -Limit All -ErrorAction Stop) } catch {
            # The message of the error stays out of the result: only its status, or the stop of the run.
            if (-not (Wait-MtDexpoThrottle -ErrorRecord $_ -Run $Run -Attempt $attempt)) { throw "SharePoint Online did not return the list of sites$(if ($Run.IsThrottled) { ". $(Get-MtDexpoThrottleNote -Run $Run)" } else { " ($(Get-MtDexpoErrorCategory -ErrorRecord $_))." })" }
        }
    }
    $catalog = @{}
    foreach ($site in $sites) {
        # A redirection is what a renamed site leaves behind: it holds nothing.
        if (-not $site.Url -or $site.Template -like 'REDIRECTSITE*') { continue }
        # The host of OneDrive is in the list, without any OneDrive: it holds no content of its own.
        if (([uri]$site.Url).Host -like '*-my.sharepoint.com') { continue }
        $groupId = [string]$site.GroupId
        $catalog[(Get-MtDexpoSiteKey -Url $site.Url)] = [pscustomobject]@{
            Url        = ([string]$site.Url).TrimEnd('/')
            Owner      = [string]$site.Owner
            GroupId    = if ($groupId -and $groupId -ne [string][guid]::Empty) { $groupId } else { $null }
            LastChange = if ($site.LastContentModifiedDate -and ([datetime]$site.LastContentModifiedDate).Year -ge 2000) { [datetime]$site.LastContentModifiedDate } else { $null }
            IsChannel  = $site.Template -like 'TEAMCHANNEL*'
            IsClosed   = $site.LockState -eq 'NoAccess' -or ($site.ArchiveStatus -and [string]$site.ArchiveStatus -ne 'NotArchived')
        }
    }
    $Run.Catalog = $catalog
    $catalog
}

function Get-MtDexpoSiteOpening {
    <#
    .SYNOPSIS
    Reads the rights given on one site and returns those that open it to the whole company.

    .DESCRIPTION
    Every right given on the site itself is read, through a site group or directly. The list of users of the site is not:
    a new site already holds "Everyone" there while nothing is open.

    What the right allows decides, never its name, its type or the name of the group:

    - a wide group whose right includes ViewListItems (View Items) opens the site;
    - a wide group with any other right does not open the site. With Limited Access (type 1), something below the site
      level is shared with it: SharePoint gives Limited Access by itself when one item is shared. With another right, the
      pack says only that the right does not show the items of the site. Type 9 is one of them: Microsoft does not
      document it, and in a lab SharePoint returned it for Web-Only Limited Access. That was only observed, so no share
      is deduced from it.

    The name and the type of the right are kept to be shown. SharePoint writes the name in the language of the site.

    Returns Status (Read, Closed, AccessDenied, SessionEnded, NoAnswer, Failed, or a reason of Get-MtDexpoStop),
    Openings, Below (Limited Access) and NoItems (another right without View Items). Unknown holds unresolved entries
    with View Items, including SizeNotRead and Deleted. UnknownLimited holds those without View Items. Candidates keeps
    the rights of measured groups for a change of threshold. SiteGroup is empty for a direct grant. Kind and
    PrincipalId say who holds the right: they sort, signal and merge the entries, never the name.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        # The address of the site.
        [Parameter(Mandatory)]
        [string] $Url,

        # The results kept for this run.
        [Parameter(Mandatory)]
        [object] $Run
    )

    $key = Get-MtDexpoSiteKey -Url $Url
    if ($Run.Openings.ContainsKey($key)) { return $Run.Openings[$key] }
    $opening = [pscustomobject]@{
        Status = 'Read'; Openings = @(); Below = @(); NoItems = @(); Candidates = @()
        Unknown = @(); SizeNotRead = @(); Deleted = @(); UnknownLimited = @()
    }

    $entry = $Run.Catalog[$key]
    if ($entry -and $entry.IsClosed) { $opening.Status = 'Closed'; $Run.Openings[$key] = $opening; return $opening }
    # Not kept: a later test of the run can have a higher limit.
    $stop = Get-MtDexpoStop -Key $key -Run $Run
    if ($stop) { $opening.Status = $stop; return $opening }
    $Run.SitesAsked++
    $Run.OwnLeft.Remove($key)

    try { $permissions = @(Read-MtDexpoSitePermission -Url $Url -Run $Run) } catch {
        if ($Run.IsThrottled) { $opening.Status = 'Throttled'; return $opening }
        $Run.Openings[$key] = $opening
        $opening.Status = Get-MtDexpoSiteReadFailure -ErrorRecord $_
        Write-Verbose "The rights on $Url were not read ($($opening.Status)): $($_.Exception.Message)"
        return $opening
    }

    # The site counts as read only once every entry has been looked at: an error on the way leaves it not read.
    $candidates = [System.Collections.Generic.List[object]]::new()
    $unknown = [System.Collections.Generic.List[string]]::new()
    $sizeNotRead = [System.Collections.Generic.List[string]]::new()
    $deleted = [System.Collections.Generic.List[string]]::new()
    $unknownLimited = [System.Collections.Generic.List[string]]::new()
    try {
        foreach ($permission in $permissions) {
            # An empty site group is an answer. A right given directly needs a holder, and every holder needs a name: an
            # entry without one can be anyone, so the site is not read. Read-MtDexpoSiteRight refuses it first.
            $logins = @($permission.Logins | Where-Object { $null -ne $_ } | Select-Object -Unique)
            if (-not $permission.SiteGroup -and $logins.Count -eq 0) { throw 'SharePoint returned a right without the name of its holder.' }
            foreach ($login in $logins) {
                if ([string]::IsNullOrWhiteSpace([string]$login)) { throw 'SharePoint returned a right without the name of its holder.' }
                $member = Resolve-MtDexpoSiteMember -LoginName $login
                $group = $null
                $candidate = $null
                $cause = $null
                switch ($member.Kind) {
                    'EveryoneExceptExternal' { $candidate = [pscustomobject]@{ Name = 'Everyone except external users'; Share = $null; Guests = [pscustomobject]@{ Included = $false; Text = 'No' } } }
                    'Everyone' { $candidate = [pscustomobject]@{ Name = 'Everyone'; Share = $null; Guests = (Get-MtDexpoEveryoneGuest -Run $Run) } }
                    'DirectoryObject' {
                        $group = Get-MtDexpoGroupInfo -GroupId $member.Id -Run $Run -SeenIn 'Site'
                        if ($group.State -in 'NotRead', 'Deleted') { $cause = $group.State }
                        elseif ($group.State -eq 'Group' -and $null -eq $group.IsWide) { $cause = 'SizeNotRead' }
                        elseif ($group.State -eq 'Group') { $candidate = [pscustomobject]@{ Name = $group.Name; Share = $group.Size.Percent; Guests = $group.Guests } }
                    }
                    'Unknown' { $cause = 'NotRead' }
                }
                # Without View Items the entry still belongs in the report, but cannot open the site.
                if ($cause) {
                    if (-not $permission.CanViewItems) { $unknownLimited.Add($login); continue }
                    $unknown.Add($login)
                    if ($cause -eq 'SizeNotRead') { $sizeNotRead.Add($login) }
                    if ($cause -eq 'Deleted') { $deleted.Add($login) }
                }
                if (-not $candidate) { continue }
                $holder = [pscustomobject]@{
                    SiteGroup = [string]$permission.SiteGroup; Right = [string]$permission.Right; Types = $permission.Types
                    Kind = [string]$member.Kind; PrincipalId = $(if ($member.Kind -eq 'DirectoryObject') { ([string]$member.Id).ToLowerInvariant() } else { [string]$member.Kind })
                    Name = $candidate.Name; Share = $candidate.Share; Guests = $candidate.Guests
                }
                $candidates.Add([pscustomobject]@{ Holder = $holder; Group = $group; CanViewItems = $permission.CanViewItems })
            }
        }
    } catch {
        $opening.Status = Get-MtDexpoSiteReadFailure -ErrorRecord $_
        $Run.Openings[$key] = $opening
        Write-Verbose "The rights on $Url were not read in full: $($_.Exception.Message)"
        return $opening
    }
    $Run.SitesRead++
    $Run.Openings[$key] = $opening
    $opening.Candidates = $candidates.ToArray()
    $opening.Unknown = [string[]]@($unknown | Select-Object -Unique)
    $opening.SizeNotRead = [string[]]@($sizeNotRead | Select-Object -Unique)
    $opening.Deleted = [string[]]@($deleted | Select-Object -Unique)
    $opening.UnknownLimited = [string[]]@($unknownLimited | Select-Object -Unique)
    Update-MtDexpoSiteOpening -Run $Run -SiteKey $key
    $opening
}

function Update-MtDexpoSiteOpening {
    <#
    .SYNOPSIS
    Classifies the rights of one site after a read, or all cached rights after a change of threshold.
    #>
    [CmdletBinding()]
    param(
        # The results kept for this run, with group sizes and guest access already updated.
        [Parameter(Mandatory)]
        [object] $Run,

        # The site just read. Omit to apply a new threshold to every site.
        [Parameter()]
        [string[]] $SiteKey = @($Run.Openings.Keys)
    )

    foreach ($key in $SiteKey) {
        $opening = $Run.Openings[$key]
        if ($opening.Status -ne 'Read' -or $null -eq $opening.Candidates) { continue }
        $openings = [System.Collections.Generic.List[object]]::new()
        $below = [System.Collections.Generic.List[object]]::new()
        $noItems = [System.Collections.Generic.List[object]]::new()
        foreach ($candidate in $opening.Candidates) {
            $found = $candidate.Holder
            if ($candidate.Group) {
                if (-not $candidate.Group.IsWide) { continue }
                $found.Guests = $candidate.Group.Guests
            }
            if ($candidate.CanViewItems) { $openings.Add($found) }
            elseif ($found.Types -contains 1) { $below.Add($found) }
            else { $noItems.Add($found) }
        }
        $opening.Openings = $openings.ToArray()
        # Keep each origin once per holder. A stronger right for that holder still takes precedence.
        $opening.Below = @($below | Where-Object { $_.PrincipalId -notin @($openings | ForEach-Object { $_.PrincipalId }) } | Group-Object -Property PrincipalId, SiteGroup | ForEach-Object { $_.Group[0] })
        $opening.NoItems = @($noItems | Where-Object { $_.PrincipalId -notin @(@($openings) + @($opening.Below) | ForEach-Object { $_.PrincipalId }) } | Group-Object -Property PrincipalId, SiteGroup | ForEach-Object { $_.Group[0] })
        if ($Run.Facts -and $Run.Facts[$key]) { Update-MtDexpoSiteSignal -Fact $Run.Facts[$key] -Opening $opening -Status 'Read' }
    }
}

function Get-MtDexpoSiteReadFailure {
    <#
    .SYNOPSIS
    Returns a safe reason for an incomplete permission read, without any text from the error.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        # The error that stopped this read.
        [Parameter(Mandatory)]
        [System.Management.Automation.ErrorRecord] $ErrorRecord
    )

    if (Test-MtDexpoAccessDenied -ErrorRecord $ErrorRecord) { return 'AccessDenied' }
    $status = Get-MtDexpoHttpStatus -ErrorRecord $ErrorRecord
    if ($status -eq 401) { return 'SessionEnded' }
    for ($ex = $ErrorRecord.Exception; $ex; $ex = $ex.InnerException) {
        if (-not $status -and $ex.Message -match '\(401\)\s*Unauthorized\b') { return 'SessionEnded' }
        if ($ex -is [TimeoutException] -or $ex -is [System.Threading.Tasks.TaskCanceledException] -or $ex.Status -eq [Net.WebExceptionStatus]::Timeout) { return 'NoAnswer' }
    }
    'Failed'
}

function Read-MtDexpoSitePermission {
    <#
    .SYNOPSIS
    Reads the rights given on one site.

    .DESCRIPTION
    Get-SPOSiteGroup returns the name of a right only, and no right given directly on the site. So the rights are read as
    that command reads them, with the connection of the SharePoint Online module and the same account, and nothing else:
    no other token, no other permission. It only loads, it never writes.

    Returns one row for each right: SiteGroup (empty when the right was given directly), Right (its name), Types (its
    types, as numbers, to be shown), CanViewItems (whether it includes ViewListItems) and Logins (the members of the
    group, or the one account or group that has the right).

    A right whose permissions were not returned is an error: the site then counts as not read, never as closed.

    .LINK
    https://learn.microsoft.com/dotnet/api/microsoft.sharepoint.client.permissionkind?view=sharepoint-csom
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        # The address of the site.
        [Parameter(Mandatory)]
        [string] $Url,

        # The results kept for this run.
        [Parameter()]
        [object] $Run = @{ WaitedSeconds = 0 }
    )

    Import-MtDexpoSharePointModule
    $context = (Get-MtDexpoSharePointSession).Context
    $tenantType = 'Microsoft.Online.SharePoint.TenantAdministration.Tenant' -as [type]
    if (-not $context -or -not $tenantType) { throw 'The connection of the SharePoint Online module was not found.' }

    # A read that SharePoint stopped half way starts again from the beginning.
    for ($attempt = 1; ; $attempt++) {
        Assert-MtDexpoSharePointGo -Run $Run
        try { return @(Read-MtDexpoSiteRight -Url $Url -Context $context -TenantType $tenantType) } catch {
            if (-not (Wait-MtDexpoThrottle -ErrorRecord $_ -Run $Run -Attempt $attempt)) { throw }
        }
    }
}

function Read-MtDexpoSiteRight {
    <#
    .SYNOPSIS
    Reads the rights given on one site once, in three requests at most. See Read-MtDexpoSitePermission.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        # The address of the site.
        [Parameter(Mandatory)]
        [string] $Url,

        # The connection of the SharePoint Online module.
        [Parameter(Mandatory)]
        [object] $Context,

        # The type of this module that opens a site from the admin address.
        [Parameter(Mandatory)]
        [type] $TenantType
    )

    $web = $TenantType::new($Context).GetSiteByUrl($Url).RootWeb
    $Context.Load($web.RoleAssignments)
    $Context.ExecuteQuery()
    # A site always has rights, at least those of its owners: none at all is an answer that cannot be read.
    if (@($web.RoleAssignments).Count -eq 0) { throw 'SharePoint returned no right on the site.' }
    foreach ($assignment in $web.RoleAssignments) {
        $Context.Load($assignment.Member)
        $Context.Load($assignment.RoleDefinitionBindings)
        # Asked by name, because the result depends on it. It takes no other request.
        $assignment.RoleDefinitionBindings.RetrieveItems().Retrieve('BasePermissions')
    }
    $Context.ExecuteQuery()

    # A right given to no name can be anyone: the site is not read. An empty site group is an answer.
    foreach ($assignment in $web.RoleAssignments) {
        if ([int]$assignment.Member.PrincipalType -ne 8 -and [string]::IsNullOrWhiteSpace([string]$assignment.Member.LoginName)) { throw 'SharePoint returned a right without the name of its holder.' }
    }

    # 8 is a site group. Its members take one more request, for all the groups at once.
    $members = @{}
    foreach ($assignment in $web.RoleAssignments) {
        if ([int]$assignment.Member.PrincipalType -ne 8) { continue }
        $members[$assignment.PrincipalId] = $web.SiteGroups.GetById($assignment.PrincipalId).Users
        $Context.Load($members[$assignment.PrincipalId])
    }
    if ($members.Count -gt 0) { $Context.ExecuteQuery() }

    @(foreach ($assignment in $web.RoleAssignments) {
            $isGroup = $members.ContainsKey($assignment.PrincipalId)
            $levels = @($assignment.RoleDefinitionBindings)
            if ($levels.Count -eq 0 -or @($levels | Where-Object { $null -eq $_.BasePermissions }).Count -gt 0) { throw 'SharePoint returned a right without its permissions.' }
            [pscustomobject]@{
                SiteGroup    = if ($isGroup) { [string]$assignment.Member.Title } else { '' }
                Right        = @($levels | ForEach-Object { $_.Name }) -join ', '
                Types        = @($levels | ForEach-Object { if ($null -ne $_.RoleTypeKind) { [int]$_.RoleTypeKind } })
                CanViewItems = @($levels | Where-Object { $_.BasePermissions.Has('ViewListItems') }).Count -gt 0
                Logins       = if ($isGroup) {
                    $logins = @($members[$assignment.PrincipalId] | ForEach-Object { $_.LoginName })
                    if (@($logins | Where-Object { [string]::IsNullOrWhiteSpace([string]$_) }).Count -gt 0) { throw 'SharePoint returned a member of a site group without its name.' }
                    $logins
                } else { @($assignment.Member.LoginName) }
            }
        })
}

function Wait-MtDexpoThrottle {
    <#
    .SYNOPSIS
    Waits when SharePoint asks to slow down, and returns whether the read can be tried again.

    .DESCRIPTION
    SharePoint answers 429 or 503 when it gets too many requests, and says how long to wait. A read is tried four times at
    most, and the run waits ten minutes at most in all. After that IsThrottled is set in the run, so that nothing more is
    asked: a request that is refused this way counts in the limits of SharePoint too.

    Any other error returns false at once.

    .LINK
    https://learn.microsoft.com/sharepoint/dev/general-development/how-to-avoid-getting-throttled-or-blocked-in-sharepoint-online
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        # The error.
        [Parameter(Mandatory)]
        [System.Management.Automation.ErrorRecord] $ErrorRecord,

        # The results kept for this run.
        [Parameter(Mandatory)]
        [object] $Run,

        # How many times this read was tried.
        [Parameter(Mandatory)]
        [int] $Attempt
    )

    $asked = Get-MtDexpoRetryAfter -ErrorRecord $ErrorRecord
    if ($null -eq $asked) { return $false }
    $maximumAttempts = 4
    $maximumWait = 600
    $wait = if ($asked -gt 0) { $asked } else { 5 * [math]::Pow(2, $Attempt) }
    if ($Run.IsThrottled -or $Attempt -ge $maximumAttempts -or $Run.WaitedSeconds + $wait -gt $maximumWait) {
        if (-not $Run.IsThrottled -and $Run.WaitedSeconds + $wait -gt $maximumWait) {
            if ($Run -is [hashtable]) { $Run.RetryAfterOverBudget = $true }
            else { $Run | Add-Member -NotePropertyName RetryAfterOverBudget -NotePropertyValue $true -Force }
        }
        $Run.IsThrottled = $true
        return $false
    }
    Write-Verbose "SharePoint asked to wait: $wait seconds (attempt $Attempt of $maximumAttempts)."
    $Run.WaitedSeconds += $wait
    Start-Sleep -Seconds $wait
    $true
}

function Get-MtDexpoRetryAfter {
    <#
    .SYNOPSIS
    Returns how many seconds SharePoint asks to wait, 0 when it does not say, or nothing when the error is another one.
    #>
    [CmdletBinding()]
    [OutputType([int])]
    param(
        # The error.
        [Parameter(Mandatory)]
        [System.Management.Automation.ErrorRecord] $ErrorRecord
    )

    # PowerShell wraps the error of the library and copies its text: the answer of SharePoint, with the time, is further inside.
    $isThrottle = $false
    for ($exception = $ErrorRecord.Exception; $exception; $exception = $exception.InnerException) {
        $response = $exception.Response
        if ([int]$response.StatusCode -in 429, 503) { return Get-MtDexpoRetryAfterValue -Headers $response.Headers }
        # In the text, the code is between parentheses or followed by its name: an address can hold the same number.
        if ($exception.Message -match '\((429|503)\)|: (429|503) \(') { $isThrottle = $true }
    }
    if ($isThrottle) { return 0 }
}

function Get-MtDexpoRetryAfterValue {
    <#
    .SYNOPSIS
    Returns the seconds of a Retry-After header, in its two forms: a number of seconds, or a date. 0 when there is none.

    .LINK
    https://learn.microsoft.com/sharepoint/dev/general-development/how-to-avoid-getting-throttled-or-blocked-in-sharepoint-online#retry-after-header
    #>
    [CmdletBinding()]
    [OutputType([int])]
    param(
        # The headers of the answer: those of HttpClient, or those of the SharePoint Online module.
        [Parameter()]
        [AllowNull()]
        [object] $Headers
    )

    if (-not $Headers) { return 0 }
    # HttpClient reads the header itself: a delay, or a date.
    if ($Headers.PSObject.Properties['RetryAfter'] -and $Headers.RetryAfter) {
        if ($Headers.RetryAfter.Delta) { return [int][math]::Ceiling($Headers.RetryAfter.Delta.TotalSeconds) }
        if ($Headers.RetryAfter.Date) { return [int][math]::Max(0, [math]::Ceiling(($Headers.RetryAfter.Date.UtcDateTime - [datetime]::UtcNow).TotalSeconds)) }
        return 0
    }
    $text = try { [string]$Headers['Retry-After'] } catch { '' }
    $seconds = 0
    if ([int]::TryParse($text, [ref] $seconds)) { return [math]::Max(0, $seconds) }
    $date = [datetimeoffset]::MinValue
    if ([datetimeoffset]::TryParse($text, [System.Globalization.CultureInfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::AssumeUniversal, [ref] $date)) {
        return [int][math]::Max(0, [math]::Ceiling(($date.UtcDateTime - [datetime]::UtcNow).TotalSeconds))
    }
    0
}

function Test-MtDexpoAccessDenied {
    <#
    .SYNOPSIS
    Returns whether a site read or a built-in check was denied access.

    .DESCRIPTION
    The HTTP status in the structure of the error counts first, then the type of the SharePoint error, then its text,
    which can be in any language. An expired session (401) is not a refusal.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        # The error.
        [Parameter(Mandatory, ParameterSetName = 'Error')]
        [System.Management.Automation.ErrorRecord] $ErrorRecord,

        # The text when the check did not return an error record.
        [Parameter(Mandatory, ParameterSetName = 'Message')]
        [string] $Message
    )

    $pattern = '0x80070005|E_ACCESSDENIED|\(403\)|unauthorized operation|access (is )?denied'
    if ($PSCmdlet.ParameterSetName -eq 'Message') { return $Message -match $pattern }
    $status = Get-MtDexpoHttpStatus -ErrorRecord $ErrorRecord
    if ($status -eq 403) { return $true }
    if ($status -eq 401) { return $false }
    for ($exception = $ErrorRecord.Exception; $exception; $exception = $exception.InnerException) {
        if ($exception.GetType().Name -match 'Unauthorized' -or [string]$exception.ServerErrorTypeName -match 'Unauthorized') { return $true }
        if ($exception.Message -match $pattern) { return $true }
    }
    $false
}

function Resolve-MtDexpoSiteMember {
    <#
    .SYNOPSIS
    Says who has a right, from the login name: everyone, a directory object, a person, or unknown.

    .DESCRIPTION
    SharePoint can write the whole claim or only its last part, so only the last part is read. An entry that has none of
    the known forms is reported as unknown, never taken for a person.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        # The login name, as SharePoint returns it.
        [Parameter(Mandatory)]
        [string] $LoginName
    )

    $name = ($LoginName -split '\|')[-1].Trim()
    $guid = '[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}'
    $kind = switch -Regex ($name) {
        '^spo-grid-all-users/' { 'EveryoneExceptExternal'; break }
        '^true$' { 'Everyone'; break }
        "^$guid$" { 'DirectoryObject'; break }
        # The owners of a Microsoft 365 group, never the whole company.
        "^${guid}_o$" { 'GroupOwners'; break }
        '[@\\]' { 'Person'; break }
        default { 'Unknown' }
    }
    [pscustomobject]@{ Kind = $kind; Id = if ($kind -eq 'DirectoryObject') { $name } else { $null } }
}

function Get-MtDexpoEveryoneGuest {
    <#
    .SYNOPSIS
    Returns whether "Everyone" lets guests in: possibly, always, as the pages of Microsoft differ.

    .DESCRIPTION
    One page says that guests get the Everyone claim only when ShowEveryoneClaim grants it to them. The reference of
    Set-SPOTenant says that this setting only hides "Everyone" in the people picker, and that an item shared with
    "Everyone" is open to the guests who accepted an invitation. The pack keeps the reading that leaves no guest out, and
    reads no setting.

    .LINK
    https://learn.microsoft.com/troubleshoot/microsoft-365/admin/access-management/grant-everyone-claim-to-external-users

    .LINK
    https://learn.microsoft.com/powershell/module/microsoft.online.sharepoint.powershell/set-spotenant
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        # The results kept for this run.
        [Parameter(Mandatory)]
        [object] $Run
    )

    if (-not $Run.EveryoneGuests) { $Run.EveryoneGuests = [pscustomobject]@{ Included = $true; Text = 'Possible: the pages of Microsoft differ' } }
    $Run.EveryoneGuests
}
