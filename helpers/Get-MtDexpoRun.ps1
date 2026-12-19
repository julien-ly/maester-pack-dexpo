function Get-MtDexpoRun {
    <#
    .SYNOPSIS
    Returns the results that the tests of one run share, so that each site and each group is read once.

    .DESCRIPTION
    Reading a site takes several seconds, so MP.DEXPO.1001, 1002 and 1003 use the same results. They are kept in memory
    only, for one run: a test that asks for them a second time, another connection or another setting starts from
    nothing. Invoke-Maester makes a new dictionary of test results at the start of each run, and its reference marks the
    run: the next run starts from nothing too. A test run outside Invoke-Maester reuses them for half an hour after their
    last use, and its result says so. The half hour concerns the results that the pack keeps, not the cache of Maester
    for Microsoft Graph, which Invoke-Maester empties at the start of each run.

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

    $tenant = [string](Get-MgContext).TenantId
    # A witness left in the console from another tenant, or whose session has ended, is never used.
    $witness = Get-MtConnectionState -Service 'DEXPO.Witness'
    $witnessNote = $null
    if ($witness -and -not (Test-MtDexpoWitness)) {
        $witness = $null
        $witnessNote = 'The witness was left aside: its session has ended, or Microsoft Graph is now connected to another tenant.'
    }
    $sharePoint = if (Test-MtDexpoSharePoint) { Get-MtConnectionState -Service 'DEXPO.SharePointAdmin' } else { $null }
    $marker = (Get-MtSession).TestResultDetail
    $inRun = Test-MtDexpoInvokeMaester
    $run = $script:MtDexpoRun
    $same = $run -and $run.TestIds -notcontains $TestId -and $run.TenantId -eq $tenant -and [object]::ReferenceEquals($run.Marker, $marker) -and
        [object]::ReferenceEquals($run.Witness, $witness) -and [object]::ReferenceEquals($run.SharePoint, $sharePoint) -and
        $run.WholeCompanyPercent -eq $WholeCompanyPercent -and ($inRun -or ([datetime]::UtcNow - $run.UsedAt).TotalMinutes -lt 30)
    $reuseNote = $null
    if ($same -and -not $inRun) {
        $ids = @($run.TestIds)
        $names = if ($ids.Count -gt 1) { "$($ids[0..($ids.Count - 2)] -join ', ') and $($ids[-1])" } else { $ids[0] }
        $minutes = [int][math]::Floor(([datetime]::UtcNow - $run.CreatedAt).TotalMinutes)
        $ago = if ($minutes -lt 1) { 'less than a minute ago' } elseif ($minutes -eq 1) { '1 minute ago' } else { "$minutes minutes ago" }
        $reuseNote = "This test ran outside Invoke-Maester and reused what $names read in this PowerShell session $ago. A run of Invoke-Maester reads everything again."
    }
    if (-not $same) {
        $previous = $run
        $run = @{
            TestIds = @(); TenantId = $tenant; Marker = $marker; CreatedAt = [datetime]::UtcNow; Witness = $witness; SharePoint = $sharePoint; WholeCompanyPercent = $WholeCompanyPercent
            MaximumSites = 0; MaximumSiteAttempts = 0; SitesRead = 0; SitesAsked = 0; OwnLeft = $null; UnreadFacts = 0; IsThrottled = $false; WaitedSeconds = 0
            Found = $null; Catalog = $null; Openings = @{}; Facts = @{}; Groups = @{}; EveryoneGuests = $null
            PublicGroups = $null; IsPublicGroupRead = $null; WitnessGroups = $null; WitnessGroupObjects = $null; IsWitnessGroupRead = $null; IsOwnedGroupRead = $null; Plan = $null
        }
        # The same run, made again for another witness or threshold: what was asked from SharePoint still counts.
        $sameRun = $previous -and $previous.TestIds -notcontains $TestId -and $previous.TenantId -eq $tenant -and [object]::ReferenceEquals($previous.Marker, $marker) -and ($inRun -or ([datetime]::UtcNow - $previous.UsedAt).TotalMinutes -lt 30)
        if ($sameRun) { foreach ($counter in 'SitesRead', 'SitesAsked', 'UnreadFacts', 'IsThrottled', 'WaitedSeconds', 'MaximumSites', 'MaximumSiteAttempts', 'Limits') { $run[$counter] = $previous[$counter] } }
        $script:MtDexpoRun = $run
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

    if ($Run.Found) { return $Run.Found }
    $found = Get-MtDexpoFoundSite -State $Run.Witness -WholeCompanyPercent $Run.WholeCompanyPercent -Run $Run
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
