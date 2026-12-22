function Get-MtDexpoRun {
    <#
    .SYNOPSIS
    Returns the results that the tests of one run share, so that each site and each group is read once.

    .DESCRIPTION
    Reading a site takes several seconds, so MP.DEXPO.1001, 1002 and 1003 use the same results. They are kept in memory
    only. A second call by the same test, a new tenant or another SharePoint connection starts a fresh set of reads.
    A new witness invalidates its search and memberships. A new threshold reclassifies the readings already made.
    Invoke-Maester starts a new result dictionary on each run. Its reference marks that run. A test outside Invoke-Maester
    reuses readings for half an hour after their last use and says so in the result. A fresh set of readings outside
    Invoke-Maester clears the Microsoft Graph cache too.

    The counters of what was asked from SharePoint (sites read, sites asked for, waits, and whether SharePoint kept
    asking to slow down) count real requests: they belong to the run, not to the witness or to the threshold. When
    results are made again in the same run, for another witness or another threshold, the counters go on. When two
    tests set different limits, the lowest applies, and LimitNote says so.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        # The test that asks.
        [Parameter(Mandatory)]
        [string] $TestId,

        # The share of the active members, in percent, from which a group is reported as large.
        [Parameter(Mandatory)]
        [int] $WholeCompanyPercent,

        # How many sites can be read.
        [Parameter()]
        [int] $MaximumSites = 0,

        # How many sites SharePoint can be asked for, the refused ones included.
        [Parameter()]
        [int] $MaximumSiteAttempts = 0
    )

    $context = Get-MgContext
    $tenant = [string]$context.TenantId
    $witness = Get-MtConnectionState -Service 'DEXPO.Witness'
    $witnessNote = $null
    if ($witness -and -not (Test-MtDexpoWitness)) {
        if (-not $context -or $witness.TenantId -ne $tenant) {
            $witnessNote = 'The witness was left aside because Microsoft Graph is not connected to its tenant.'
        } elseif ($context.Account -and $context.Account -eq $witness.Witness.UserPrincipalName) {
            $witnessNote = 'The witness was left aside because Microsoft Graph is using the witness account.'
        } else {
            try {
                Update-MtDexpoWitness -ErrorAction Stop
                $witness = Get-MtConnectionState -Service 'DEXPO.Witness'
                if (-not (Test-MtDexpoWitness)) { $witness = $null }
            } catch {
                Write-Verbose "The witness session could not be renewed: $($_.Exception.GetBaseException().Message)"
                $witness = $null
            }
            if (-not $witness) { $witnessNote = 'The witness session could not be renewed. Reconnect DEXPO.Witness.' }
        }
        if ($witnessNote) { $witness = $null }
    }
    $sharePoint = if (Test-MtDexpoSharePoint) { Get-MtConnectionState -Service 'DEXPO.SharePointAdmin' } else { $null }
    $marker = (Get-MtSession).TestResultDetail
    $inRun = Test-MtDexpoInvokeMaester
    $run = $script:MtDexpoRun
    $sameRun = $run -and $run.TestIds -notcontains $TestId -and $run.TenantId -eq $tenant -and [object]::ReferenceEquals($run.Marker, $marker) -and
        ($inRun -or ([datetime]::UtcNow - $run.UsedAt).TotalMinutes -lt 30)
    $same = $sameRun -and [object]::ReferenceEquals($run.SharePoint, $sharePoint)
    $reuseNote = $null
    if ($same -and -not $inRun) {
        $ids = @($run.TestIds)
        $names = if ($ids.Count -gt 1) { "$($ids[0..($ids.Count - 2)] -join ', ') and $($ids[-1])" } else { $ids[0] }
        $minutes = [int][math]::Floor(([datetime]::UtcNow - $run.CreatedAt).TotalMinutes)
        $ago = if ($minutes -lt 1) { 'less than a minute ago' } elseif ($minutes -eq 1) { '1 minute ago' } else { "$minutes minutes ago" }
        $reuseNote = "This test ran outside Invoke-Maester and reused what $names read in this PowerShell session $ago. A run of Invoke-Maester reads everything again."
    }
    if (-not $same) {
        if (-not $inRun) { Clear-MtGraphCache }
        $previous = $run
        $run = @{
            TestIds = @(); TenantId = $tenant; Marker = $marker; CreatedAt = [datetime]::UtcNow; Witness = $witness; SharePoint = $sharePoint; WholeCompanyPercent = $WholeCompanyPercent
            MaximumSites = 0; MaximumSiteAttempts = 0; SitesRead = 0; SitesAsked = 0; OwnLeft = $null; UnreadFacts = 0; IsThrottled = $false; WaitedSeconds = 0; RetryAfterOverBudget = $false
            Found = $null; Catalog = $null; Openings = @{}; Facts = @{}; Groups = @{}; EveryoneGuests = $null
            PublicGroups = $null; IsPublicGroupRead = $null; WitnessGroups = $null; WitnessGroupObjects = $null; IsWitnessGroupRead = $null; IsOwnedGroupRead = $null; Plan = $null
        }
        # Reconnecting SharePoint in the same run does not reset its request budgets.
        if ($sameRun) { foreach ($counter in 'SitesRead', 'SitesAsked', 'UnreadFacts', 'IsThrottled', 'RetryAfterOverBudget', 'WaitedSeconds', 'MaximumSites', 'MaximumSiteAttempts', 'Limits') { $run[$counter] = $previous[$counter] } }
        $script:MtDexpoRun = $run
    } else {
        if (-not [object]::ReferenceEquals($run.Witness, $witness)) {
            $run.Witness = $witness
            $run.Found = $run.WitnessGroups = $run.WitnessGroupObjects = $run.IsWitnessGroupRead = $null
            if ($run.Plan) { $run.Plan.HasFound = $null }
            # Keep group measurements for reuse but do not attribute the previous witness's memberships to this one.
            foreach ($group in $run.Groups.Values) { $group.SeenIn = @($group.SeenIn | Where-Object { $_ -ne 'Witness' }) }
        }
        if ($run.WholeCompanyPercent -ne $WholeCompanyPercent) {
            $run.WholeCompanyPercent = $WholeCompanyPercent
            foreach ($group in $run.Groups.Values) {
                if (-not $group.Size) { continue }
                $group.IsWide = $group.Size.Percent -ge $WholeCompanyPercent
                if ($group.IsWide -and -not $group.Guests) {
                    $group.Guests = Get-MtDexpoGuestAccess -GroupId $group.Id -Rule $group.Rule -Paused:$group.IsPaused
                }
            }
            Update-MtDexpoSiteOpening -Run $run
            if ($run.Found) { Update-MtDexpoFoundThreshold -Run $run }
        }
    }
    $run.TestIds += $TestId
    $run.WitnessNote = $witnessNote
    $run.ReuseNote = $reuseNote
    $run.UsedAt = [datetime]::UtcNow
    # The lowest limit that a test of the run asked for applies.
    if (-not $run.Limits) { $run.Limits = @() }
    if ($MaximumSites -gt 0 -or $MaximumSiteAttempts -gt 0) { $run.Limits = @($run.Limits) + [pscustomobject]@{ Sites = $MaximumSites; Attempts = $MaximumSiteAttempts } }
    if ($MaximumSites -gt 0 -and ($run.MaximumSites -eq 0 -or $MaximumSites -lt $run.MaximumSites)) { $run.MaximumSites = $MaximumSites }
    if ($MaximumSiteAttempts -gt 0 -and ($run.MaximumSiteAttempts -eq 0 -or $MaximumSiteAttempts -lt $run.MaximumSiteAttempts)) { $run.MaximumSiteAttempts = $MaximumSiteAttempts }
    $differ = @($run.Limits | ForEach-Object Sites | Select-Object -Unique).Count -gt 1 -or @($run.Limits | ForEach-Object Attempts | Select-Object -Unique).Count -gt 1
    $run.LimitNote = if ($differ) { "Tests of this run set different limits on SharePoint: the lowest applies, $($run.MaximumSites) sites read and $($run.MaximumSiteAttempts) sites asked for at most." }
    $run
}

function Test-MtDexpoInvokeMaester {
    <#
    .SYNOPSIS
    Returns whether the calling test runs inside Invoke-Maester, and not alone, with Invoke-MtTest for example.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    [bool](Get-PSCallStack | Where-Object { $_.Command -eq 'Invoke-Maester' } | Select-Object -First 1)
}

function Get-MtDexpoRunFound {
    <#
    .SYNOPSIS
    Returns the sites the witness finds, searched once per run, without those it owns when SharePoint can tell.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        # The results kept for this run.
        [Parameter(Mandatory)]
        [object] $Run
    )

    $found = if ($Run.Found) { $Run.Found } else { Get-MtDexpoFoundSite -State $Run.Witness -WholeCompanyPercent $Run.WholeCompanyPercent -Run $Run }
    # The catalog can become available after the search, when the next test retries the list of sites.
    if ($Run.Catalog) {
        $name = $Run.Witness.Witness.UserPrincipalName
        foreach ($site in $found.Sites) {
            $entry = $Run.Catalog[(Get-MtDexpoSiteKey -Url $site.Url)]
            # The owner of the site in the list of sites: its primary admin, not the owner of its group. As in the plan of reads.
            if ($entry -and $entry.Owner -and ([string]$entry.Owner -split '\|')[-1] -eq $name) { $site.LeftOut = 'Owned' }
        }
        $found.LeftOut = @(@($found.LeftOut) + @($found.Sites | Where-Object { $_.LeftOut }) | Sort-Object Url)
        $found.Sites = @($found.Sites | Where-Object { -not $_.LeftOut })
    }
    $Run.Found = $found
    $found
}

function Get-MtDexpoSiteKey {
    <#
    .SYNOPSIS
    Returns the address of a site in the one form used to compare the search with SharePoint administration.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        # The address of the site.
        [Parameter(Mandatory)]
        [string] $Url
    )

    [uri]::UnescapeDataString($Url).TrimEnd('/').ToLowerInvariant()
}

function Get-MtDexpoThrottleNote {
    <#
    .SYNOPSIS
    Explains which SharePoint retry limit stopped the run.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [object] $Run
    )

    if (-not $Run.IsThrottled) { return '' }
    if ($Run.RetryAfterOverBudget) {
        return 'The wait SharePoint requested would exceed the 10-minute limit for this run, so the pack stopped asking. Run the test again at a quiet time.'
    }
    'SharePoint kept asking the pack to slow down, even after the waits it requested, so the pack stopped asking. Run the test again at a quiet time, such as the evening.'
}
