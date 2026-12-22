function Test-MtDexpoWitnessSearch {
    <#
    .SYNOPSIS
    Reads what Microsoft Search returns to an ordinary employee, site by site.

    .DESCRIPTION
    Runs the searches as the witness, a test account that looks like a new hire, and lists the sites that come back with
    an order of magnitude of their documents. It opens no site and no file, and shows no file name. The witness's own
    OneDrive and the private groups it was added to are left out.

    When DEXPO.SharePointAdmin is connected too, the result also says what the permissions show, who owns it, whether it has a
    label and when it last changed, and the sites with the most signals come first.

    A site in the list is not a problem in itself: somebody has to say whether the whole company should see it. So the
    result is Investigate while a site is left or when a private group site was left out based on membership read only
    at sign-in. An empty search also needs investigation to check that search works for this account.

    When SharePoint is connected, the result also says whether Restricted SharePoint Search is on. Microsoft says that it
    limits organization-wide search and Copilot; whether the search API of this test applies it is not documented. It
    hides what is open underneath, so the test never passes then.
    #>
    [MaesterTest(
        Id             = 'MP.DEXPO.1001',
        Title          = 'What Microsoft Search returns to an ordinary employee',
        Product        = 'sharepoint',
        RelatedProduct = 'microsoft-365',
        Feature        = 'access-control',
        Area           = 'data-protection',
        ResourceType   = 'Site',
        Severity       = 'Medium',
        Mitre          = 'T1213.002',
        Service        = ('Graph', 'DEXPO.Witness'),
        Permission     = ('Graph:Scope:Directory.Read.All', 'DEXPO.Witness:Scope:Sites.Search.All'),
        Author         = 'julien-ly'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        # The share of the active members, in percent, from which a group is reported as large.
        [MaesterParameter(Setting = 'Dexpo.WholeCompanyPercent')]
        [ValidateRange(1, 100)]
        [int] $WholeCompanyPercent = 50,

        # How many sites can be read through SharePoint, when DEXPO.SharePointAdmin is connected.
        [MaesterParameter(Setting = 'Dexpo.MaximumSites')]
        [ValidateRange(1, 10000)]
        [int] $MaximumSites = 200,

        # How many sites SharePoint can be asked for, the refused ones included.
        [MaesterParameter(Setting = 'Dexpo.MaximumSiteAttempts')]
        [ValidateRange(1, 100000)]
        [int] $MaximumSiteAttempts = 2000,

        # The number of days without a change before a site is considered stale.
        [MaesterParameter(Setting = 'Dexpo.StaleDays')]
        [ValidateRange(1, 3650)]
        [int] $StaleDays = 180
    )

    $maximumRows = 25
    $run = Get-MtDexpoRun -TestId 'MP.DEXPO.1001' -WholeCompanyPercent $WholeCompanyPercent -MaximumSites $MaximumSites -MaximumSiteAttempts $MaximumSiteAttempts
    if (-not $run.Witness) {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason $(if ($run.WitnessNote) { $run.WitnessNote } else { 'The witness is not connected.' })
        return $null
    }
    $notes = [System.Collections.Generic.List[string]]::new()
    # What could not be checked on the witness at its connection.
    foreach ($note in @($run.Witness.Witness.Notes)) { $notes.Add($note) }
    if ($run.ReuseNote) { $notes.Add($run.ReuseNote) }
    if ($run.LimitNote) { $notes.Add($run.LimitNote) }
    # SharePoint adds the reasons. Without it, the search still answers the question of this test.
    $hasReason = $false
    if ($run.SharePoint) {
        try { $null = Get-MtDexpoSiteCatalog -Run $run; $hasReason = $true } catch {
            Write-Verbose "The list of sites was not read: $($_.Exception.Message)"
            $notes.Add('SharePoint Online did not return the list of sites, so the reasons are missing.')
        }
    }
    try { $found = Get-MtDexpoRunFound -Run $run } catch {
        # Once SharePoint kept asking to slow down, nothing more is asked in this run, the search included.
        if (-not $run.IsThrottled) { throw }
        Add-MtTestResultDetail -Investigate -Result "The witness could not complete its search. $(Get-MtDexpoThrottleNote -Run $run)$(if ($notes.Count) { "`n`n" + (($notes | ForEach-Object { "- $_" }) -join "`n") })"
        return $false
    }
    $searchMode = Get-MtDexpoSearchMode -Run $run
    $restrictedText = if ($searchMode -eq 'On') { ' **Restricted SharePoint Search is on in this tenant.** Microsoft says that it limits organization-wide search and Copilot. Whether the search API of this test applies it is not documented. It hides what is open underneath. Microsoft is retiring it. When it runs, `MP.DEXPO.1002` shows what the permissions open.' } else { '' }

    $oneDrive = @($found.LeftOut | Where-Object LeftOut -EQ 'OneDrive').Count
    $private = @($found.LeftOut | Where-Object LeftOut -EQ 'PrivateGroup').Count
    $owned = @($found.LeftOut | Where-Object LeftOut -EQ 'Owned').Count
    if ($found.LeftOut.Count -gt 0) {
        $reasons = @(if ($oneDrive) { "the account's own OneDrive" }) + @(if ($private) { "$private private group$(if ($private -gt 1) { 's' }) it was added to" }) + @(if ($owned) { "$owned site$(if ($owned -gt 1) { 's' }) it owns" })
        $notes.Add("Sites left out: $($found.LeftOut.Count), for $($reasons -join ' and ').")
    } else { $notes.Add('No site was left out.') }
    if (-not $hasReason) { $notes.Add('Sites that the account owns could not be told apart.') }
    if ($found.GroupNote) { $notes.Add($(if ($private) { $found.GroupNote } else { 'The groups of the witness were not read during the run. The list from sign-in did not exclude any site.' })) }
    $maybeOwn = @($found.Sites | Where-Object { $_.PSObject.Properties['MaybeWitnessOneDrive'] -and $_.MaybeWitnessOneDrive }).Count
    if ($found.OwnerReadFailed) { $notes.Add('The OneDrive owner could not be read. The site stays in the result.') }
    elseif ($maybeOwn -gt 0) { $notes.Add("$maybeOwn OneDrive$(if ($maybeOwn -gt 1) { 's' }) may be the witness's own OneDrive, but its owner was not confirmed by SharePoint administration: OneDrive adds a number or an ID to an address that is already taken, and another account can give the same address. They stay in the result, which cannot pass with them.") }
    if ($found.IsGroupLinkPartial) { $notes.Add('The rows that link the sites to their Microsoft 365 groups came back partial, or stopped at the limit of the search: a site left out for a private group of the witness rests on them.') }
    if ($found.LimitReached) { $notes.Add('The search reached its limit of 500 sites in one of its counts: there may be more than this result shows.') }
    if (@($found.Sites | Where-Object { $_.PSObject.Properties['DocumentsKnown'] -and $_.DocumentsKnown -eq $false }).Count -gt 0) { $notes.Add('Unknown: the count of documents reached its limit of 500 sites before this one, the answer was partial, or the search returned documents without a site address.') }
    if ($found.IsPartial) { $notes.Add('SharePoint said that its answer was partial: these figures can be too low.') }
    if ($searchMode -eq 'NotRead') { $notes.Add('Whether Restricted SharePoint Search is on in the tenant was not read.') }
    elseif (-not $searchMode) { $notes.Add('Whether Restricted SharePoint Search is on in the tenant was not read: it takes `DEXPO.SharePointAdmin`.') }
    if ($run.IsThrottled -and (-not $hasReason -or $found.Sites.Count -eq 0)) { $notes.Add((Get-MtDexpoThrottleNote -Run $run)) }
    $notes.Add('The figures are those the search index returns at the time of the query. A recent change may not be in them yet.')
    $footer = "`n`n" + (($notes | ForEach-Object { "- $_" }) -join "`n")

    # Nothing comes back, not even a page: the search is in doubt, so this cannot be a pass. A missing OneDrive says
    # nothing here: a new hire often has none, or an empty one.
    if ($found.ItemCount -eq 0 -and $found.Sites.Count -eq 0 -and $found.LeftOut.Count -eq 0) {
        $result = 'Microsoft Search returned nothing to the witness account, not even a page. Before you read this as a good result, check that search works for this account:'
        $plans = $null
        try { $plans = (Invoke-MtGraphRequest -RelativeUri "users/$($run.Witness.Witness.Id)" -Select 'assignedPlans' -DisableCache -ErrorAction Stop).assignedPlans }
        catch { Write-Verbose "The license of the witness was not read: $($_.Exception.Message)" }
        $status = @($plans | Where-Object { $_.service -eq 'SharePoint' } | ForEach-Object { $_.capabilityStatus })
        $license = if ($null -eq $plans) { 'The current license was not read. Check the SharePoint plan.' }
        elseif ($status -contains 'Enabled') { 'SharePoint is active in the license of the account.' }
        elseif ($status -contains 'Warning') { 'SharePoint is in a grace period (Warning). It remains available until the subscription is suspended.' }
        else { 'The account has no active SharePoint plan.' }
        $result += "`n`n- **License**: $license"
        $result += "`n- **Restricted SharePoint Search**: $(switch ($searchMode) { 'On' { 'it is on in this tenant, and Microsoft says that it keeps most sites out of organization-wide search and of Copilot. Microsoft is retiring it. When it runs, `MP.DEXPO.1002` shows what the permissions open.' } 'Off' { 'it is off in this tenant, so it is not the reason.' } default { 'when it is on in the tenant, it keeps most sites out of search.' } })"
        $result += "`n- **Index**: content the account can open has been indexed. A recent site or a recent right may not be in it yet."
        # The common notes stay: what could not be checked on the witness, and whether the answer was partial.
        Add-MtTestResultDetail -Investigate -Result "$result$footer"
        return $false
    }

    if ($found.Sites.Count -eq 0) {
        if ($searchMode -eq 'On') {
            Add-MtTestResultDetail -Investigate -Result "Microsoft Search returned no site beyond those this account is expected to see, but this is not a pass.$restrictedText$footer"
            return $false
        }
        # A pass needs a complete answer, a list of sites that matches it, and Restricted SharePoint Search read as off.
        $doubts = @(
            if ($found.IsPartial) { 'SharePoint said that its answer was partial' }
            if ($private -and $found.GroupNote) { 'a private group site was left out based on membership read only at sign-in' }
            if ($found.LimitReached) { 'the search reached its limit of 500 sites' }
            if ($found.ItemCount -gt 0 -and $found.LeftOut.Count -eq 0) { "the search counted $(if ($found.ItemCount -ge 10) { 'about ' })$(Format-MtDexpoCount -Count $found.ItemCount) items but returned no site for them" }
            elseif ($found.PSObject.Properties['HasUnlinkedItems'] -and $found.HasUnlinkedItems) { 'one of the two counts of the search returned items without any site for them' }
            if ($found.PSObject.Properties['IsGroupLinkPartial'] -and $found.IsGroupLinkPartial -and @($found.LeftOut | Where-Object LeftOut -EQ 'PrivateGroup').Count -gt 0) { 'a site was left out on rows of the search that came back partial or stopped at its limit' }
            if ($searchMode -ne 'Off') { 'whether Restricted SharePoint Search is on was not read' }
        )
        if ($doubts.Count -gt 0) {
            Add-MtTestResultDetail -Investigate -Result "Microsoft Search returned no site beyond those this account is expected to see, but this is not a pass: $($doubts -join '; ').$footer"
            return $false
        }
        Add-MtTestResultDetail -Result "Microsoft Search returned no site beyond those this account is expected to see. This does not prove that nothing is open.$footer"
        return $true
    }

    $documents = [long]($found.Sites | Measure-Object -Property Documents -Sum).Sum
    $amount = Format-MtDexpoCount -Count $documents
    $holding = @($found.Sites | Where-Object Documents -GT 0).Count
    # A count that is not known is neither a document nor its absence.
    $unknownCount = @($found.Sites | Where-Object { $_.Documents -eq 0 -and $_.PSObject.Properties['DocumentsKnown'] -and $_.DocumentsKnown -eq $false }).Count
    $empty = $found.Sites.Count - $holding - $unknownCount
    $holdingText = "$holding site$(if ($holding -gt 1) { 's' })"
    $emptyText = "$empty site$(if ($empty -gt 1) { 's' })"
    if ($holding -eq 0 -and $unknownCount -eq 0) { $result = "Microsoft Search returned no document to an ordinary employee account, but other items in $emptyText." }
    elseif ($holding -eq 0) { $result = "Microsoft Search returned items to an ordinary employee account in $($found.Sites.Count) site$(if ($found.Sites.Count -gt 1) { 's' }). The number of documents is not known for $unknownCount of them$(if ($empty) { ", and $emptyText hold$(if ($empty -eq 1) { 's' }) other items, without a document" })." }
    else {
        $result = "Microsoft Search returned $(if ($documents -ge 10) { 'about ' })$amount documents in $holdingText to an ordinary employee account."
        if ($empty) { $result += " It also returned other items, without a document, in $emptyText." }
        if ($unknownCount) { $result += " For $unknownCount site$(if ($unknownCount -gt 1) { 's' }), the number of documents is not known." }
    }
    $result += " These figures are orders of magnitude.$restrictedText"
    if ($hasReason) {
        # The reason is read first: it decides whether guests count as a signal.
        $rows = foreach ($site in $found.Sites) {
            $reason = Get-MtDexpoSiteReason -Url $site.Url -Run $run
            $fact = Get-MtDexpoSiteFact -Url $site.Url -Run $run -StaleDays $StaleDays
            [pscustomobject]@{ Url = $site.Url; Documents = $site.Documents; DocumentsKnown = -not ($site.PSObject.Properties['DocumentsKnown'] -and $site.DocumentsKnown -eq $false); Reason = $reason; Fact = $fact; Order = (-@($fact.Signals).Count) }
        }
        $result += "`n`n| Site | Documents (about) | What the permissions show | Owner | Label | Last change |`n| --- | --- | --- | --- | --- | --- |`n"
        foreach ($row in ($rows | Sort-Object Order, @{ Expression = 'Documents'; Descending = $true }, Url | Select-Object -First $maximumRows)) {
            $result += "| $(Format-MtDexpoSitePath -Url $row.Url) | $(Format-MtDexpoDocuments -Site $row) | $(Format-MtDexpoTenantText -Text $row.Reason) | $(Format-MtDexpoOwner -Fact $row.Fact) | $(Format-MtDexpoTenantText -Text $row.Fact.Label) | $($row.Fact.LastChange) |`n"
        }
        $result += "`nSites with the most signals come first: guests can get in, no owner or no active one, no label, no change for $StaleDays days."
        $notes.Add('Restricted access control and information barriers can limit access even when site permissions allow it.')
        if ($run.IsPublicGroupRead -eq $false) { $notes.Insert(0, 'The Microsoft 365 groups were not read, so the pack could not identify public groups for sites whose permissions were not read.') }
        $visibilityUnknown = @($rows | Where-Object { $_.Reason -like 'Not read: *. Microsoft 365 group visibility unknown' }).Count
        if ($visibilityUnknown) { $notes.Insert(0, "Microsoft 365 group visibility unknown for $visibilityUnknown site$(if ($visibilityUnknown -gt 1) { 's' }).") }
        if (@($rows | Where-Object { $_.Reason -like 'Shared below*' }).Count -gt 0) {
            $notes.Insert(0, "Shared below the site level: Everyone, Everyone except external users or a group that holds $WholeCompanyPercent% or more of the active members has Limited Access on the site, which SharePoint gives when a file, a folder or a list in it is shared.")
        }
        $reserved = @($rows | Where-Object { $_.Reason -like 'Not read: the remaining places are reserved*' }).Count
        if ($reserved) { $notes.Insert(0, "The pack left $reserved site$(if ($reserved -gt 1) { 's' }) unread because the remaining places were reserved for sites you administer.") }
        $stopped = @($rows | Where-Object { $_.Reason -match '^Not read: (over the limit|SharePoint asked)' }).Count
        if ($stopped -gt 0) { $notes.Insert(0, "The reason was not read for $stopped site$(if ($stopped -gt 1) { 's' }): a limit was reached, or SharePoint asked to slow down. When it runs, ``MP.DEXPO.1002`` says which.") }
        if (@($rows | Where-Object { $_.Reason -like 'Unresolved permission: an entry of its permissions was not identified*' }).Count -gt 0) {
            $notes.Insert(0, 'Unresolved permission: an entry of the permissions of the site was not identified, so whether a wide group has a right on it is not known.')
        }
        if (@($rows | Where-Object { $_.Reason -like 'Not explained*' }).Count -gt 0) {
            $notes.Insert(0, 'Not explained: no wide group has a right on the site. A smaller group that the account is in, an organization link that it has opened, or a subsite that has permissions of its own can explain it.')
        }
        if ($run.IsThrottled) { $notes.Add((Get-MtDexpoThrottleNote -Run $run)) }
        $footer = "`n`n" + (($notes | ForEach-Object { "- $_" }) -join "`n")
    } else {
        $result += "`n`n| Site | Documents (about) |`n| --- | --- |`n"
        foreach ($site in ($found.Sites | Select-Object -First $maximumRows)) { $result += "| $(Format-MtDexpoSitePath -Url $site.Url) | $(Format-MtDexpoDocuments -Site $site) |`n" }
    }
    # The people that the result names, so that Maester can replace them in a report made with -RedactUserIdentity.
    # With SharePoint, MP.DEXPO.1002 adds the page: it knows the open sites too.
    if (-not $run.SharePoint) { Add-MtDexpoExposedSitePage -Run $run -StaleDays $StaleDays }
    $result += Format-MtDexpoHiddenSite -Count $found.Sites.Count -Shown $maximumRows -FromOpenSite:([bool]$run.SharePoint)
    $detail = Get-MtDexpoResultDetail -Text "$result$footer" -Site $(if ($hasReason) { $rows } else { $found.Sites })
    Add-MtTestResultDetail -Investigate @detail
    $false
}
