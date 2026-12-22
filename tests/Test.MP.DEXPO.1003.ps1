function Test-MtDexpoWholeCompanyGroups {
    <#
    .SYNOPSIS
    Lists the groups that hold at least Dexpo.WholeCompanyPercent percent of the active members of the tenant (default
    50), and says whether they let guests in.

    .DESCRIPTION
    A group like this opens as widely as "Everyone except external users", and it does not look like it. The test
    considers all dynamic user groups, the groups of the witness read during the run, and the groups found in site
    permissions during this run.

    The share compares the active members of the group with the active members of the tenant: a disabled account counts
    on neither side. Whether guests get in is read from the rule of the group, never from its name, and from the guests
    it holds today.
    #>
    [MaesterTest(
        Id             = 'MP.DEXPO.1003',
        Title          = 'Groups that hold most of the company',
        Product        = 'entra',
        RelatedProduct = 'sharepoint',
        Feature        = 'access-control',
        Area           = 'data-protection',
        ResourceType   = 'Group',
        Severity       = 'Low',
        Mitre          = 'T1213.002',
        Service        = 'Graph',
        Permission     = 'Graph:Scope:Directory.Read.All',
        Author         = 'julien-ly'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        # The share of the active members, in percent, from which a group is reported as large.
        [MaesterParameter(Setting = 'Dexpo.WholeCompanyPercent')]
        [ValidateRange(1, 100)]
        [int] $WholeCompanyPercent = 50
    )

    $maximumRows = 25
    $run = Get-MtDexpoRun -TestId 'MP.DEXPO.1003' -WholeCompanyPercent $WholeCompanyPercent
    $fields = 'id', 'displayName', 'groupTypes', 'visibility', 'membershipRule', 'membershipRuleProcessingState'
    $answer = @(Invoke-MtGraphRequest -RelativeUri 'groups' -Filter "groupTypes/any(c:c eq 'DynamicMembership')" -Select $fields -ErrorAction Stop)
    $dynamic = @($answer | Where-Object { $_.id })
    # A group returned without its ID cannot be measured: it counts as not read, never as absent.
    $withoutId = $answer.Count - $dynamic.Count
    $userGroups = 0
    foreach ($group in $dynamic) {
        # A rule about devices has no user to count.
        if ($group.membershipRule -match '\bdevice\.' -and $group.membershipRule -notmatch '\buser\.') { continue }
        $userGroups++
        $null = Get-MtDexpoGroupInfo -GroupId $group.id -Run $run -SeenIn 'Dynamic' -Group $group
    }
    # The groups of the witness are those read during the run, as in MP.DEXPO.1001 and MP.DEXPO.1002.
    $witnessList = if ($run.Witness) { Get-MtDexpoWitnessGroupList -Run $run }
    if ($witnessList) { foreach ($group in $witnessList.Groups) { if ($group.id) { $null = Get-MtDexpoGroupInfo -GroupId $group.id -Run $run -SeenIn 'Witness' } } }

    $current = @($run.Groups.Values | Where-Object { $_.SeenIn.Count -gt 0 })
    $groups = @($current | Where-Object { $_.State -eq 'Group' })
    $deleted = @($current | Where-Object State -EQ 'Deleted').Count
    $measured = @($groups | Where-Object { $_.Size })
    $unread = @($current | Where-Object { $_.State -eq 'NotRead' -or ($_.State -eq 'Group' -and -not $_.Size) }).Count + $withoutId
    $wide = @($groups | Where-Object { $_.IsWide } | Sort-Object @{ Expression = { $_.Size.Percent }; Descending = $true }, Name)

    $notes = [System.Collections.Generic.List[string]]::new()
    if ($run.WitnessNote) { $notes.Add($run.WitnessNote) }
    if ($run.ReuseNote) { $notes.Add($run.ReuseNote) }
    $fallback = $witnessList -and $witnessList.IsFallback
    if ($fallback) { $notes.Add('The groups of the witness were not read during the run: those read at its sign-in were measured. A group it joined since is missing, so the test cannot pass.') }
    if ($unread -gt 0) { $notes.Add("The size of $unread group$(if ($unread -gt 1) { 's' }) could not be read.") }
    if ($deleted) { $notes.Add("$deleted directory object$(if ($deleted -eq 1) { ' is' } else { 's are' }) no longer in the directory. Check for outdated permissions.") }
    # The missing permission is named only for the groups where it was found missing.
    $hidden = @($current | Where-Object { $_.State -eq 'Group' -and $_.SizeFailure -eq 'MemberReadHidden' }).Count
    if ($hidden -gt 0) { $notes.Add("$(if ($hidden -gt 1) { "$hidden of them hide their members" } else { 'One of them hides its members' }): Microsoft Graph lists such members only with Member.Read.Hidden, which this session does not have.") }
    $paused = @($current | Where-Object { $_.State -eq 'Group' -and $_.IsPaused -and $_.IsWide }).Count
    if ($paused -gt 0) { $notes.Add("Paused: Microsoft Entra ID does not process the rule of $(if ($paused -gt 1) { "$paused of these groups" } else { 'one of these groups' }) now, so its members are those of the last processing.") }
    $sources = @('all dynamic user groups') + @(if ($run.Witness) { 'the groups of the witness' }) + @(if (@($current | Where-Object { $_.SeenIn -contains 'Site' }).Count -gt 0) { 'the groups found in site permissions during this run' })
    $considered = $groups.Count + @($current | Where-Object State -EQ 'NotRead').Count + $withoutId + $deleted
    $notes.Add("Groups considered: $($sources -join ', '). Another group that is filled by hand is not. Measured: $($measured.Count) of the $considered group$(if ($considered -ne 1) { 's' }) considered.")
    $notes.Add('The share counts active members only, in the group and in the tenant. Disabled accounts and guests are not counted on either side.')
    $footer = "`n`n" + (($notes | ForEach-Object { "- $_" }) -join "`n")

    if ($wide.Count -eq 0) {
        # Nothing to measure is not a pass: the test says so, and says why when the reads establish it.
        if ($measured.Count -eq 0 -and $unread -eq 0 -and $deleted -eq 0) {
            $why = @(if ($userGroups -eq 0) { 'the tenant has no dynamic group of users' }) + @(if (-not $run.Witness) { if ($run.WitnessNote) { 'the witness was left aside' } else { 'no witness is connected' } } elseif (@($witnessList.Groups).Count -eq 0) { 'the witness is in no group' }) + @('no site that was read holds a group')
            # The notes that say where the reads come from stay with the reason.
            $context = @($run.WitnessNote, $run.ReuseNote, $(if ($fallback) { 'The groups of the witness were not read during the run: those read at its sign-in were used.' }) | Where-Object { $_ })
            Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason "No group to measure: $($why -join ', ').$(if ($context) { ' ' + ($context -join ' ') })"
            return $null
        }
        $result = if ($measured.Count -gt 0) { "None of the $($measured.Count) group$(if ($measured.Count -gt 1) { 's' }) measured holds $WholeCompanyPercent% or more of the active members of the tenant." } elseif ($deleted -and -not $unread) { "No group was measured. Check the permissions for missing directory objects." } else { "No group was measured: the size of $unread group$(if ($unread -gt 1) { 's' }) could not be read." }
        if ($unread -gt 0 -or $deleted -or $fallback -or $run.WitnessNote) {
            Add-MtTestResultDetail -Investigate -Result "$result$(if ($unread -gt 0) { ' This says nothing about the groups that could not be read.' })$footer"
            return $false
        }
        Add-MtTestResultDetail -Result "$result$footer"
        return $true
    }

    $result = "$($wide.Count) group$(if ($wide.Count -gt 1) { 's hold' } else { ' holds' }) $WholeCompanyPercent% or more of the $($wide[0].Size.CompanyMembers) active members of the tenant, out of $($measured.Count) measured."
    $result += "`n`n| Group | Type | Active members | Share | Guests | Membership rule | Met in a site |`n| --- | --- | --- | --- | --- | --- | --- |`n"
    $siteCount = @($run.Openings.Values | Where-Object Status -EQ 'Read').Count
    foreach ($group in ($wide | Select-Object -First $maximumRows)) {
        # The rule can name people, by a name, an account or an ID: only its properties and operators are shown.
        $rule = if ($group.Rule) { Format-MtDexpoRule -Rule $group.Rule } else { 'None' }
        # Cut between two words.
        if ($rule.Length -gt 120) { $rule = "$($rule.Substring(0, 117) -replace '\s+\S*\z')..." }
        $met = if ($group.SeenIn -contains 'Site') { 'Yes' } elseif ($siteCount) { "Not in the $($siteCount) site$(if ($siteCount -ne 1) { 's' }) read" } else { 'Not known' }
        $result += "| $(Format-MtDexpoTenantText -Text $group.Name) | $($group.Type) | $($group.Size.ActiveMembers) | $([math]::Floor($group.Size.Percent))% | $($group.Guests.Text) | $(Format-MtDexpoTenantText -Text $rule) | $met |`n"
    }
    if ($wide.Count -gt $maximumRows) { $result += "`nThe table shows the first $maximumRows groups." }
    $detail = Get-MtDexpoResultDetail -Text "$result$footer"
    Add-MtTestResultDetail -Investigate @detail
    $false
}
