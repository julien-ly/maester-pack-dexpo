function Get-MtDexpoGroupInfo {
    <#
    .SYNOPSIS
    Returns what the pack needs to know about a group: its name, its type, its size and whether it lets guests in.

    .DESCRIPTION
    Each group is read once per run. An ID found in a site can also be a directory role, which is not a group and never
    holds the whole company.

    Returns Id, State (Group, NotGroup, Deleted or NotRead), Name, Type, Visibility, Rule, IsPaused, IsHidden, Size,
    SizeFailure, IsWide, Guests and SeenIn. IsWide is $null when the size could not be read, and SizeFailure says why
    (Measure-MtDexpoGroup). A group whose size was not read counts as not read, never as small.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        # The object ID of the group.
        [Parameter(Mandatory)]
        [string] $GroupId,

        # The results kept for this run.
        [Parameter(Mandatory)]
        [object] $Run,

        # Where the group was met: Dynamic, Site or Witness.
        [Parameter(Mandatory)]
        [ValidateSet('Dynamic', 'Site', 'Witness')]
        [string] $SeenIn,

        # The group, when it was already read with the properties this function needs.
        [Parameter()]
        [AllowNull()]
        [object] $Group
    )

    $key = $GroupId.ToLowerInvariant()
    if ($Run.Groups.ContainsKey($key)) {
        $known = $Run.Groups[$key]
        if ($known.SeenIn -notcontains $SeenIn) { $known.SeenIn = @($known.SeenIn) + $SeenIn }
        return $known
    }

    $info = [pscustomobject]@{ Id = $GroupId; State = 'NotRead'; Name = $null; Type = $null; Visibility = $null; Rule = $null; IsPaused = $false; IsHidden = $false; Size = $null; SizeFailure = $null; IsWide = $null; Guests = $null; SeenIn = @($SeenIn) }
    $Run.Groups[$key] = $info
    if (-not $Group) {
        try {
            $Group = Invoke-MtGraphRequest -RelativeUri "groups/$GroupId" -Select 'id', 'displayName', 'groupTypes', 'visibility', 'membershipRule', 'membershipRuleProcessingState' -ErrorAction Stop
        } catch {
            $missing = (Get-MtDexpoHttpStatus -ErrorRecord $_) -eq 404
            Write-Verbose "The group $GroupId was not read: $($_.Exception.Message)"
            try {
                $type = [string](Invoke-MtGraphRequest -RelativeUri "directoryObjects/$GroupId" -ErrorAction Stop).'@odata.type'
                if ($type -and $type -ne '#microsoft.graph.group') { $info.State = 'NotGroup' }
            } catch {
                if ($missing -and (Get-MtDexpoHttpStatus -ErrorRecord $_) -eq 404) { $info.State = 'Deleted' }
                Write-Verbose "The object $GroupId was not read: $($_.Exception.Message)"
            }
            return $info
        }
    }
    if (-not $Group -or -not $Group.id) { return $info }

    $info.State = 'Group'
    $info.Name = if ($Group.displayName) { [string]$Group.displayName } else { $GroupId }
    $info.Visibility = [string]$Group.visibility
    $info.Type = "$(if ($Group.groupTypes -contains 'DynamicMembership') { 'Dynamic' } else { 'Assigned' }) $(if ($Group.groupTypes -contains 'Unified') { 'Microsoft 365 group' } else { 'group' })"
    if ($Group.groupTypes -contains 'DynamicMembership') {
        $info.Rule = [string]$Group.membershipRule
        if ($Group.membershipRuleProcessingState -eq 'Paused') { $info.Type += ', paused'; $info.IsPaused = $true }
    }
    $info.IsHidden = $info.Visibility -eq 'HiddenMembership'
    $measure = Measure-MtDexpoGroup -GroupId $GroupId -IsHidden:$info.IsHidden
    $info.Size = $measure.Size
    $info.SizeFailure = $measure.Failure
    if ($info.Size) { $info.IsWide = $info.Size.Percent -ge $Run.WholeCompanyPercent }
    # Guests matter only where the group is large.
    if ($info.IsWide) { $info.Guests = Get-MtDexpoGuestAccess -GroupId $GroupId -Rule $info.Rule -Paused:$info.IsPaused }
    $info
}

function Get-MtDexpoGuestAccess {
    <#
    .SYNOPSIS
    Returns whether a group lets guests in, from its membership rule and from the guests it holds today.

    .DESCRIPTION
    The guests that are in the group today are a fact, so they come first. Without any, the rule of a dynamic group says
    whether the next guest gets in, but only while Microsoft Entra ID processes it: a paused rule confirms nothing, in
    either direction. A rule that keeps guests out confirms nothing either when the guests were not counted. Returns
    Included ($true, $false or $null when nothing says) and Text.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        # The object ID of the group.
        [Parameter(Mandatory)]
        [string] $GroupId,

        # The membership rule, for a dynamic group.
        [Parameter()]
        [AllowNull()]
        [AllowEmptyString()]
        [string] $Rule,

        # The processing of the rule is paused: the members are those of the last processing.
        [Parameter()]
        [switch] $Paused
    )

    $guests = $null
    try {
        $guests = Get-MtDexpoUserCount -RelativeUri "groups/$GroupId/transitiveMembers/microsoft.graph.user" -Filter "accountEnabled eq true and userType eq 'Guest'"
    } catch { Write-Verbose "The guests of the group $GroupId were not counted: $($_.Exception.Message)" }

    $byRule = Test-MtDexpoGuestRule -Rule $Rule
    if ($guests -gt 0) { return [pscustomobject]@{ Included = $true; Text = "Yes, $guests today" } }
    $missingCount = if ($null -eq $guests) { ', but its guests were not counted' }
    if ($null -ne $byRule -and $Paused) { return [pscustomobject]@{ Included = $null; Text = "Not confirmed: its rule $(if ($byRule) { 'lets guests in' } else { 'keeps guests out' }), but its processing is paused$(if ($missingCount) { ' and its guests were not counted' })" } }
    if ($byRule -eq $true) { return [pscustomobject]@{ Included = $true; Text = "Yes, by its rule$missingCount" } }
    if ($byRule -eq $false -and $null -eq $guests) { return [pscustomobject]@{ Included = $null; Text = 'Not confirmed: its rule keeps guests out, but its guests were not counted' } }
    if ($byRule -eq $false) { return [pscustomobject]@{ Included = $false; Text = 'No, by its rule' } }
    if ($null -eq $guests) { return [pscustomobject]@{ Included = $null; Text = 'Not read' } }
    if ($Rule) { return [pscustomobject]@{ Included = $null; Text = 'None today, its rule does not say' } }
    [pscustomobject]@{ Included = $false; Text = 'None today' }
}
