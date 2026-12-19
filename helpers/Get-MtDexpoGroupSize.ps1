function Get-MtDexpoUserCount {
    <#
    .SYNOPSIS
    Returns how many users a Microsoft Graph address holds with a filter, without reading them. Throws when it cannot be read.
    #>
    [CmdletBinding()]
    [OutputType([int])]
    param(
        # The Graph address, without its version.
        [Parameter(Mandatory)]
        [string] $RelativeUri,

        # The users to count.
        [Parameter(Mandatory)]
        [string] $Filter
    )

    $query = @{ '$count' = 'true'; '$top' = '1' }
    $count = (Invoke-MtGraphRequest -RelativeUri $RelativeUri -Filter $Filter -Select 'id' -QueryParameters $query -DisablePaging -ErrorAction Stop).'@odata.count'
    if ($null -eq $count) { throw "Microsoft Graph returned no count for $RelativeUri." }
    [int]$count
}

function Get-MtDexpoGroupSize {
    <#
    .SYNOPSIS
    Returns which share of the company's active members a group holds, or nothing when that cannot be read.

    .DESCRIPTION
    Both numbers count the same people: the members of the tenant whose account is enabled. A disabled account in the
    group is left out of the group as it is left out of the company, and so is a guest. Counting every member of the
    group against the active members of the tenant would make a group with many disabled accounts look larger than it is.

    Returns ActiveMembers, CompanyMembers and Percent.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        # The object ID of the group.
        [Parameter(Mandatory)]
        [string] $GroupId
    )

    (Measure-MtDexpoGroup -GroupId $GroupId).Size
}

function Measure-MtDexpoGroup {
    <#
    .SYNOPSIS
    Measures a group, and says why when its size could not be read.

    .DESCRIPTION
    Every measure of a group goes through this function, in every test. Microsoft Graph lists the members of a group
    with hidden membership only with Member.Read.Hidden: when the session is known not to have it, the group is not
    measured. Returns Size (ActiveMembers, CompanyMembers and Percent, or nothing) and Failure: MemberReadHidden when
    the permission is known to be missing, Graph when a read failed, NoActiveMember when the tenant has no active member
    to compare with, or nothing.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        # The object ID of the group.
        [Parameter(Mandatory)]
        [string] $GroupId,

        # The group hides its members (visibility HiddenMembership).
        [Parameter()]
        [switch] $IsHidden
    )

    if ($IsHidden) {
        $context = Get-MgContext
        # The permission is missing only when the session lists its permissions and this one is not among them.
        if ($context -and $null -ne $context.Scopes -and @($context.Scopes) -notcontains 'Member.Read.Hidden') { return [pscustomobject]@{ Size = $null; Failure = 'MemberReadHidden' } }
    }
    # One filter for the two counts, so that they cannot drift apart.
    $activeMember = "accountEnabled eq true and userType eq 'Member'"
    try {
        $company = Get-MtDexpoUserCount -RelativeUri 'users' -Filter $activeMember
        $members = Get-MtDexpoUserCount -RelativeUri "groups/$GroupId/transitiveMembers/microsoft.graph.user" -Filter $activeMember
    } catch {
        Write-Verbose "The size of the group $GroupId was not read: $($_.Exception.Message)"
        return [pscustomobject]@{ Size = $null; Failure = 'Graph' }
    }
    if ($company -eq 0) { return [pscustomobject]@{ Size = $null; Failure = 'NoActiveMember' } }
    [pscustomobject]@{ Size = [pscustomobject]@{ ActiveMembers = $members; CompanyMembers = $company; Percent = 100 * $members / $company }; Failure = $null }
}

function Test-MtDexpoWholeCompanyGroup {
    <#
    .SYNOPSIS
    Returns whether a group holds at least the share of the active members of the tenant set by
    Dexpo.WholeCompanyPercent, or $null when that cannot be read.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        # The object ID of the group.
        [Parameter(Mandatory)]
        [string] $GroupId,

        # The share of the active members, in percent, from which a group is reported as large.
        [Parameter(Mandatory)]
        [int] $WholeCompanyPercent,

        # The group hides its members (visibility HiddenMembership).
        [Parameter()]
        [switch] $IsHidden
    )

    $size = (Measure-MtDexpoGroup -GroupId $GroupId -IsHidden:$IsHidden).Size
    if ($size) { $size.Percent -ge $WholeCompanyPercent } else { $null }
}
