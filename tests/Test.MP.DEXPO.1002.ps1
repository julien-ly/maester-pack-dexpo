function Test-MtDexpoOpenSite {
    <#
    .SYNOPSIS
    Reads the rights given on the sites you administer and lists the sites that one of them opens to the whole company.

    .DESCRIPTION
    Looks for "Everyone except external users", "Everyone", or a group that holds at least Dexpo.WholeCompanyPercent
    percent of the active members of the tenant (default 50), in every site group and among the rights given directly on the site. What the right allows decides, never
    its name, its type or the name of the group: it opens the site when it includes ViewListItems (View Items). A wide
    group with another right, such as Limited Access, does not open the site: something below the site level is shared
    with it, and the site is listed apart.

    The sites that the account administers for sure are read first: those whose Microsoft 365 group it owns, and those that
    it is the primary admin of. Then come the sites that the witness finds, and those that changed last. Two limits stop
    the test: how many sites it reads, and how many it asks for, the refused ones included. It also stops when SharePoint
    keeps asking to slow down. The result says which one was reached.

    When sites were not read, the result starts with how many, and why, and the test never passes. It passes when no site
    is open, even if something below the site level is shared: the first sentence then says in how many sites. The whole
    list of sites is in the page "Exposed sites" of the report.

    A site whose permissions were not read is listed too when its Microsoft 365 group is public, because Microsoft opens
    such a site to the whole company by default. The result says that this is not confirmed, unless the witness finds content
    in the site without being a member or an owner of its group.

    For each site of the result, the test reads whether Restricted Content Discovery (RCD) is on. It keeps the site out of
    organization-wide search and of Copilot, and changes no permission: an open site counts as open all the same.
    #>
    [MaesterTest(
        Id             = 'MP.DEXPO.1002',
        Title          = 'Sites that are open to the whole company',
        Product        = 'sharepoint',
        RelatedProduct = 'microsoft-365',
        Feature        = 'access-control',
        Area           = 'data-protection',
        ResourceType   = 'Site',
        Severity       = 'Medium',
        Mitre          = 'T1213.002',
        Service        = ('Graph', 'DEXPO.SharePointAdmin'),
        Permission     = ('Graph:Scope:Directory.Read.All', 'DEXPO.SharePointAdmin:Role:Global Reader'),
        Author         = 'julien-ly'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        # The share of the active members, in percent, from which a group is reported as large.
        [MaesterParameter(Setting = 'Dexpo.WholeCompanyPercent')]
        [ValidateRange(1, 100)]
        [int] $WholeCompanyPercent = 50,

        # How many sites can be read.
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
    $run = Get-MtDexpoRun -TestId 'MP.DEXPO.1002' -WholeCompanyPercent $WholeCompanyPercent -MaximumSites $MaximumSites -MaximumSiteAttempts $MaximumSiteAttempts
    $null = Get-MtDexpoSiteCatalog -Run $run
    $notes = [System.Collections.Generic.List[string]]::new()
    if ($run.WitnessNote) { $notes.Add($run.WitnessNote) }
    if ($run.ReuseNote) { $notes.Add($run.ReuseNote) }
    if ($run.LimitNote) { $notes.Add($run.LimitNote) }

    $found = @{}
    $searched = $false
    $searchComplete = $false
    if ($run.Witness) {
        try {
            $answer = Get-MtDexpoRunFound -Run $run
            foreach ($site in @($answer.Sites) + @($answer.LeftOut)) { $found[(Get-MtDexpoSiteKey -Url $site.Url)] = $true }
            $searched = $true
            # A site that the search did not return is known as not found only when the answer was complete.
            $searchComplete = -not $answer.IsPartial -and -not $answer.LimitReached
        } catch {
            Write-Verbose "The witness did not search: $($_.Exception.Message)"
            $notes.Add($(if ($run.IsThrottled) { 'The witness did not search: SharePoint kept asking the pack to slow down, so the pack stopped asking.' } else { 'The witness is connected, but its search did not answer.' }))
        }
    }

    $plan = Get-MtDexpoReadPlan -Run $run
    $sites = $plan.Order
    $read = @(foreach ($site in $sites) {
            $opening = Get-MtDexpoSiteOpening -Url $site.Url -Run $run
            [pscustomobject]@{
                Url = $site.Url; IsFound = $found.ContainsKey((Get-MtDexpoSiteKey -Url $site.Url)); Opening = $opening; IsPublic = (Test-MtDexpoPublicSite -Entry $site -Run $run)
                # A site that was read needs no proof, and one locked with no access, or archived, opens to nobody.
                Access = if ($opening.Status -in 'Read', 'Closed') { '' } else { Get-MtDexpoWitnessAccess -Entry $site -Run $run }
            }
        })
    $count = @{}
    foreach ($group in ($read | Group-Object { $_.Opening.Status })) { $count[$group.Name] = $group.Count }
    $readCount = [int]$count['Read']
    $left = $sites.Count - $readCount

    # How many sites were not read, and why. In most companies this is most of them, so the result starts with it.
    $leftText = $whyText = ''
    if ($left -gt 0) {
        $leftText = if ($sites.Count -eq 1) { 'The permissions of the only site were not read' } elseif ($left -eq $sites.Count) { "The permissions of the $left sites were not read" } else { "The permissions of $left of the $($sites.Count) sites were not read" }
        $whyText = @(
            if ($count['AccessDenied']) { "SharePoint refused $(if ($count['AccessDenied'] -lt $left) { $count['AccessDenied'] } elseif ($left -eq 1) { 'it' } else { 'them' }), most likely because you don't administer $(if ($count['AccessDenied'] -eq 1) { 'it' } else { 'them' })" }
            if ($count['OverLimit']) { "the limit of $($run.MaximumSites) site$(if ($run.MaximumSites -gt 1) { 's' }) read left out $($count['OverLimit'])" }
            if ($count['OverAttempts']) { "the limit of $($run.MaximumSiteAttempts) attempt$(if ($run.MaximumSiteAttempts -gt 1) { 's' }) left out $($count['OverAttempts'])" }
            if ($count['Throttled']) { "SharePoint asked to slow down, which left out $($count['Throttled'])" }
            if ($count['Closed']) { "$($count['Closed']) $(if ($count['Closed'] -gt 1) { 'are' } else { 'is' }) locked with no access, or archived" }
            if ($count['Failed']) { "SharePoint returned an error for $($count['Failed'])" }
        ) -join ', '
        if ($count['AccessDenied']) { $notes.Add('SharePoint returns the permissions of a site only to an account that administers this site, whatever its Microsoft Entra role. The pack adds no account to a site. The page of this test says what covers the other sites.') }
        if ($count['OverLimit']) { $notes.Add("SharePoint returned the permissions of $($run.SitesRead) site$(if ($run.SitesRead -gt 1) { 's' }), the limit of ``Dexpo.MaximumSites``. A refused site does not count in this limit.") }
        if ($count['OverAttempts']) { $notes.Add("SharePoint was asked for $($run.SitesAsked) site$(if ($run.SitesAsked -gt 1) { 's' }), the limit of ``Dexpo.MaximumSiteAttempts``. A refused site counts in this limit, not in the one of ``Dexpo.MaximumSites``.") }
        foreach ($limit in @{ Status = 'OverLimit'; Setting = 'Dexpo.MaximumSites' }, @{ Status = 'OverAttempts'; Setting = 'Dexpo.MaximumSiteAttempts' }) {
            $missed = @($read | Where-Object { $_.Opening.Status -eq $limit.Status -and $plan.Own.ContainsKey((Get-MtDexpoSiteKey -Url $_.Url)) }).Count
            if ($missed -gt 0) { $notes.Add("The limit left out $missed site$(if ($missed -gt 1) { 's' }) that you administer. Raise ``$($limit.Setting)`` to read $(if ($missed -gt 1) { 'them' } else { 'it' }).") }
        }
    }

    $orderText = ''
    if ($run.IsOwnedGroupRead -eq $false) {
        $orderText = 'Microsoft Graph did not return the groups that the SharePoint account owns, so the sites that it administers through them did not come first.'
        if ($plan.Own.Count -gt 0) { $orderText += ' Sites where it is the primary admin still came first.' }
        $notes.Add($orderText)
    }

    $unknown = @($read | Where-Object { $_.Opening.Unknown.Count -gt 0 })
    if ($unknown.Count -gt 0) { $notes.Add("In $($unknown.Count) site$(if ($unknown.Count -gt 1) { 's' }), an entry of the permissions was not identified or its size was not read: $(Format-MtDexpoTenantText -Text ((@($unknown.Opening.Unknown) | Select-Object -Unique -First 5) -join ', ')).") }
    $notes.Add("Open means a right that includes View Items, given to Everyone, to Everyone except external users, or to a group that holds at least $WholeCompanyPercent% of the active members of the tenant, the share set by ``Dexpo.WholeCompanyPercent`` (default 50). Such a group is listed with its share: only Everyone and Everyone except external users are the whole company.")
    $notes.Add('Not read: sharing links, subsites that have permissions of their own, and OneDrive. A site that is not listed can still be open in one of these ways.')
    $public = @($read | Where-Object IsPublic)
    $witnessFound = @($public | Where-Object Access -EQ 'Found').Count
    if ($witnessFound -gt 0) { $notes.Insert(0, 'Found by the witness: SharePoint search returned content from the site to the witness, which is neither a member nor an owner of its group. The permissions of the site and the access to its files were not checked.') }
    if ($public.Count -gt 0) { $notes.Insert(0, 'Open by default: Microsoft gives "Everyone except external users" the Edit level by default on the site of a public Microsoft 365 group ([Default SharePoint groups](https://learn.microsoft.com/sharepoint/default-sharepoint-groups#special-sharepoint-groups)). The permissions of such a site were not read, and restricted access control, for one, can limit it to the members of its group ([Restrict SharePoint site access](https://learn.microsoft.com/sharepoint/restricted-access-control)).') }
    elseif ($run.IsPublicGroupRead -eq $false) { $notes.Insert(0, 'The Microsoft 365 groups were not read, so the sites of public groups among those that were not read are not listed.') }
    if (@($read | ForEach-Object { $_.Opening.Openings + $_.Opening.Below + $_.Opening.NoItems } | Where-Object { $_.Kind -eq 'Everyone' }).Count -gt 0) {
        $notes.Add('Everyone: the signal "guests" is set, because the pages of Microsoft differ. One says that guests get the Everyone claim only when ShowEveryoneClaim grants it ([Grant the Everyone claim to external users](https://learn.microsoft.com/troubleshoot/microsoft-365/admin/access-management/grant-everyone-claim-to-external-users)). The other says that an item shared with Everyone is open to the guests who accepted an invitation ([Set-SPOTenant](https://learn.microsoft.com/powershell/module/microsoft.online.sharepoint.powershell/set-spotenant)).')
    }
    $footer = "`n`n" + (($notes | ForEach-Object { "- $_" }) -join "`n")
    Add-MtDexpoExposedSitePage -Run $run -StaleDays $StaleDays -NotReadText "$(if ($left -gt 0) { "${leftText}: $whyText." })"

    # Not one site read, and no public group: there is nothing to say about the tenant.
    if ($readCount -eq 0 -and $public.Count -eq 0) {
        $groupText = if ($run.IsPublicGroupRead -eq $false) { ' The Microsoft 365 groups were not read either, so the sites of public groups are not listed.' } else { '' }
        # The notes that say where the reads come from stay with the reason.
        $context = @($run.WitnessNote, $run.ReuseNote, $run.LimitNote | Where-Object { $_ }) -join ' '
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason "$(if ($left -gt 0) { "${leftText}: $whyText. The page of this test says what covers them.$(if ($orderText) { " $orderText" })$groupText" } else { "SharePoint administration listed no site.$groupText" })$(if ($context) { " $context" })"
        return $null
    }

    $readText = "$readCount site$(if ($readCount -gt 1) { 's' }) read"
    $noneText = if ($readCount -eq 1) { 'the only site read is not open' } else { "none of the $readText is open" }
    $open = @($read | Where-Object { $_.Opening.Openings.Count -gt 0 })
    $below = @($read | Where-Object { $_.Opening.Openings.Count -eq 0 -and $_.Opening.Below.Count -gt 0 })
    # The whole company, or a large group: by the kind of the holder, never by its name.
    $belowWho = Format-MtDexpoWideHolder -Entry @($below | ForEach-Object { $_.Opening.Below }) -WholeCompanyPercent $WholeCompanyPercent
    $passed = $open.Count -eq 0 -and $left -eq 0 -and $unknown.Count -eq 0
    $publicText = if ($public.Count -gt 0) { Format-MtDexpoPublicCount -Found $witnessFound -Unconfirmed ($public.Count - $witnessFound) -IsMore:($open.Count -gt 0) } else { '' }
    $others = @($read | Where-Object { -not $_.IsPublic -and $_.Access -eq 'Found' }).Count
    $allText = if ($left -eq 0) { ', and the permissions of every site were read' } else { '' }

    $result = if ($left -gt 0) { "**${leftText}**: $whyText.`n`n" } else { '' }
    if ($open.Count -gt 0) {
        # The whole company is Everyone or Everyone except external users. A large group is named with its share.
        $byGroup = @($open | Where-Object { @($_.Opening.Openings | Where-Object { $_.Kind -in 'Everyone', 'EveryoneExceptExternal' }).Count -eq 0 }).Count
        $openText = if ($byGroup -eq 0) { 'open to the whole company' } elseif ($byGroup -eq $open.Count) { "open to a group that holds $WholeCompanyPercent% or more of the active members" } else { "open: $($open.Count - $byGroup) to the whole company, $byGroup to a group that holds $WholeCompanyPercent% or more of the active members" }
        $result += "**Open sites found**: $($open.Count) of the $readText $(if ($open.Count -gt 1) { 'are' } else { 'is' }) $openText$allText."
        if ($publicText) { $result += " $publicText" }
    } elseif ($public.Count -gt 0) {
        # Nothing that was read is open, so the title does not say "found".
        $result += "**Sites open by default, permissions not read**: $publicText"
        if ($readCount -gt 0) { $result += " $($noneText.Substring(0, 1).ToUpperInvariant())$($noneText.Substring(1))." }
    } else {
        $result += "**No open site found**: $noneText to the whole company"
        $result += if ($left -gt 0) { '. This says nothing about what was not read.' }
        elseif ($unknown.Count -gt 0) { ", but an entry of the permissions was not identified in $($unknown.Count) of them." }
        # A pass says in its first sentence what is still shared, so that the list is not missed.
        elseif ($below.Count -gt 0) { "$allText, but $($below.Count) site$(if ($below.Count -gt 1) { 's share' } else { ' shares' }) something with $belowWho below the site level: see the list." }
        else { "$allText." }
    }
    if ($public.Count -gt 0) { $result += " ``MP.DEXPO.1004`` reports the same group$(if ($public.Count -gt 1) { 's' }) as public." }
    if ($others -gt 0) { $result += " The witness account found content in $others other site$(if ($others -gt 1) { 's' }) whose permissions were not read: ``MP.DEXPO.1001`` lists $(if ($others -gt 1) { 'them' } else { 'it' })." }
    if (-not $passed -and $below.Count -gt 0) { $result += " In $($below.Count) $(if ($open.Count -gt 0) { 'other ' })site$(if ($below.Count -gt 1) { 's' }), something below the site level is shared with $belowWho." }

    if ($open.Count -eq 0 -and $public.Count -eq 0 -and $below.Count -eq 0) {
        if ($run.IsThrottled) { $footer += "`n- " + 'SharePoint kept asking the pack to slow down, even after the waits it requested, so the pack stopped asking. Run the test again at a quiet time, such as the evening.' }
        $detail = Get-MtDexpoResultDetail -Text "$result$footer"
        if ($passed) { Add-MtTestResultDetail @detail } else { Add-MtTestResultDetail -Investigate @detail }
        return $passed
    }

    # The sites that were read come first, then those that their public group opens, confirmed by the witness or not.
    $rows = @(foreach ($site in $open + $public + $below) {
        $fact = Get-MtDexpoSiteFact -Url $site.Url -Run $run -StaleDays $StaleDays -FromList:(-not $site.IsFound -and (Test-MtDexpoFromList -Url $site.Url -Run $run))
        [pscustomobject]@{ Url = $site.Url; IsFound = $site.IsFound; IsPublic = $site.IsPublic; Access = $site.Access; Rank = $(if ($site.Access -eq 'Found') { 1 } elseif ($site.IsPublic) { 2 } elseif ($site.Opening.Openings.Count -gt 0) { 0 } else { 3 }); Opening = $site.Opening; Fact = $fact; Order = (-@($fact.Signals).Count) }
        })
    $result += "`n`n| Site | Open to, or shared with (right) | $(if ($searched) { 'Found by the witness | ' })RCD | Signals | Owner | Last change |`n| --- | --- | $(if ($searched) { '--- | ' })--- | --- | --- | --- |`n"
    foreach ($row in ($rows | Sort-Object Rank, Order, @{ Expression = 'IsFound'; Descending = $true }, Url | Select-Object -First $maximumRows)) {
        $openings = if ($row.IsPublic) { Format-MtDexpoPublicSite -Access $row.Access } elseif ($row.Rank -eq 0) { @($row.Opening.Openings | ForEach-Object { Format-MtDexpoOpening -Opening $_ }) -join '; ' } else { Format-MtDexpoBelow -Below $row.Opening.Below }
        $openings += Format-MtDexpoNotFound -IsOpen ($row.Rank -lt 3) -IsSearched $searchComplete -IsFound $row.IsFound -Fact $row.Fact
        $signals = if ($row.Fact.Signals.Count -gt 0) { $row.Fact.Signals -join ', ' } else { 'none' }
        $result += "| $(Format-MtDexpoSitePath -Url $row.Url) | $(Format-MtDexpoTenantText -Text $openings) | $(if ($searched) { "$(if ($row.IsFound) { 'Yes' } elseif ($searchComplete) { 'No' } else { 'Unknown' }) | " })$($row.Fact.Rcd) | $signals | $(Format-MtDexpoOwner -Fact $row.Fact) | $($row.Fact.LastChange) |`n"
    }
    $result += Format-MtDexpoHiddenSite -Count $rows.Count -Shown $maximumRows
    $result += "`nRCD is Restricted Content Discovery. On a site that has it, Microsoft leaves the content out of organization-wide search and of Copilot, but not out of a search started from the site, nor out of a document already open. Permissions stay the same. An empty cell means not turned on, or not returned by SharePoint.$(if ($rows.Fact.Rcd -contains 'Not read') { ' Not read means that a limit was reached first, or that SharePoint asked to slow down, or that the details of the site were unavailable: the result only has what the list of sites says about this site.' })"
    # The people that the result names, so that Maester can replace them in a report made with -RedactUserIdentity.
    # Written after the last read: the details of a listed site can be the read that SharePoint slows down.
    if ($run.IsThrottled) { $footer += "`n- " + 'SharePoint kept asking the pack to slow down, even after the waits it requested, so the pack stopped asking. Run the test again at a quiet time, such as the evening.' }
    $detail = Get-MtDexpoResultDetail -Text "$result$footer" -Site $rows
    if ($passed) { Add-MtTestResultDetail @detail } else { Add-MtTestResultDetail -Investigate @detail }
    $passed
}
