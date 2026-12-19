function Get-MtDexpoLabelScope {
    <#
    .SYNOPSIS
    Returns who gets the sensitivity labels for files: one row for each label policy that is on and publishes one.

    .DESCRIPTION
    The Maester check MT.1173 says that such a policy exists. It does not read who the policy is for. This reads it, in
    numbers only, never with a name:

    - Named: accounts, and groups, that ExchangeLocation names. The values that were seen do not tell one from the other;
    - Groups: Microsoft 365 groups that ModernGroupLocation names;
    - Exceptions: accounts and groups that ExchangeLocationException leaves out. ModernGroupLocationException is not
      counted: Microsoft documents it as reserved for internal use. A policy where it holds values is not read in full,
      because what they leave out is not known;
    - Scopes: adaptive scopes, their exceptions included;
    - Units: administrative units.

    Each number has three states: the property was not returned ('Not read'), it is empty (0), or it holds values.

    IsEveryone is true only when ExchangeLocation is All, with no exception, no adaptive scope and no administrative unit.
    IsRead is false, and IsEveryone never true, when Security & Compliance does not return one of these properties, when
    a value of ExchangeLocation cannot be read as All or as an account (a plain text, or All next to other values), or
    when a label of the policy is not identified without doubt, or none of them is a label for files. A policy whose
    labels are all identified, and none for files, is left out.

    A label of the policy is matched by its immutable ID, then by a name that only one label has. A policy is on, and a
    label is for files, as MT.1173 has it.

    .LINK
    https://learn.microsoft.com/powershell/module/exchangepowershell/new-labelpolicy
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param()

    $labels = @(Get-Label -ErrorAction Stop)
    $needed = 'ExchangeLocation', 'ExchangeLocationException', 'ModernGroupLocation', 'ExchangeAdaptiveScopes', 'ExchangeAdaptiveScopesException', 'PolicyRBACScopes'

    foreach ($policy in @(Get-LabelPolicy -ErrorAction Stop -WarningAction SilentlyContinue)) {
        $properties = $policy.PSObject.Properties
        if ($policy.Mode -ne 'Enforce' -or ($properties['Enabled'] -and -not $policy.Enabled)) { continue }
        $kinds = @($policy.Labels | ForEach-Object { Resolve-MtDexpoPolicyLabel -Value $_ -Label $labels })
        # Left out only when every label is known, and none is for files.
        if ($kinds.Count -eq 0 -or @($kinds | Where-Object { $_ -ne 'NotFile' }).Count -eq 0) { continue }
        $isFile = $kinds -contains 'File' -and $kinds -notcontains 'Unknown' -and $kinds -notcontains 'Ambiguous'

        $named = @($policy.ExchangeLocation | Where-Object { $_ })
        $all = @($named | ForEach-Object { Test-MtDexpoAllLocation -Location $_ })
        $isAll = $all -contains $true
        # All stands alone: next to other values, or in a form that is not read, the policy is not read in full.
        $isClear = $all -notcontains $null -and -not ($isAll -and $named.Count -gt 1)
        $row = [pscustomobject]@{
            Name       = [string]$policy.Name
            IsRead     = @($needed | Where-Object { -not $properties[$_] }).Count -eq 0 -and $isClear -and $isFile -and @($policy.ModernGroupLocationException | Where-Object { $_ }).Count -eq 0
            IsAll      = $isAll
            IsEveryone = $false
            Named      = if (-not $properties['ExchangeLocation']) { 'Not read' } elseif ($isAll) { 0 } else { $named.Count }
            Groups     = Get-MtDexpoPolicyCount -Policy $policy -Property 'ModernGroupLocation'
            Exceptions = Get-MtDexpoPolicyCount -Policy $policy -Property 'ExchangeLocationException'
            Scopes     = Get-MtDexpoPolicyCount -Policy $policy -Property 'ExchangeAdaptiveScopes', 'ExchangeAdaptiveScopesException'
            Units      = Get-MtDexpoPolicyCount -Policy $policy -Property 'PolicyRBACScopes'
        }
        $row.IsEveryone = $row.IsRead -and $isAll -and ($row.Exceptions + $row.Scopes + $row.Units) -eq 0
        $row
    }
}

function Get-MtDexpoPolicyCount {
    <#
    .SYNOPSIS
    Counts the values of properties of a label policy: 'Not read' when one of them was not returned, never 0.
    #>
    [CmdletBinding()]
    param(
        # The label policy.
        [Parameter(Mandatory)]
        [object] $Policy,

        # The properties to count together.
        [Parameter(Mandatory)]
        [string[]] $Property
    )

    if (@($Property | Where-Object { -not $Policy.PSObject.Properties[$_] }).Count -gt 0) { return 'Not read' }
    @($Property | ForEach-Object { @($Policy.$_) } | Where-Object { $_ }).Count
}

function Test-MtDexpoAllLocation {
    <#
    .SYNOPSIS
    Returns whether a value of ExchangeLocation is All, and not an account or a group with that name.

    .DESCRIPTION
    Microsoft documents the value All. Security & Compliance returns an account as an object: ImmutableIdentity holds its
    ID, Name its address, DisplayName its display name and Type its kind. So All is read in ImmutableIdentity alone, with
    that exact case, and Type has to be Tenant when the property is there, even empty. Name and DisplayName can be "All"
    for a group too.

    Returns $true for All, $false for an account or a group, and $null when the value cannot be read: a plain text, an
    object without ImmutableIdentity, or All with a Type that is not Tenant, empty or unreadable.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        # One value of ExchangeLocation.
        [Parameter(Mandatory)]
        [object] $Location
    )

    if ($Location -is [string]) { return $null }
    $id = [string]$Location.ImmutableIdentity
    if (-not $id) { return $null }
    if ($id -cne 'All') { return $false }
    # Without the property, All stands. Once it is there, it has to say Tenant.
    $typeProperty = $Location.PSObject.Properties['Type']
    if (-not $typeProperty) { return $true }
    # Type is an object with a Value, as on the lab, or a plain text.
    $type = $typeProperty.Value
    if ($null -ne $type -and $type -isnot [string] -and $type.PSObject.Properties['Value']) { $type = $type.Value }
    if ([string]$type -eq 'Tenant') { return $true }
    $null
}

function Resolve-MtDexpoPolicyLabel {
    <#
    .SYNOPSIS
    Matches one label of a label policy to the labels of the tenant: File, NotFile, Ambiguous or Unknown.

    .DESCRIPTION
    The immutable ID, or the GUID, of a label is matched first. Then a name: Name or DisplayName, when only one label has
    it. Two labels with that name give Ambiguous, which confirms nothing.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        # One value of the Labels property of the policy.
        [Parameter(Mandatory)]
        [AllowNull()]
        [object] $Value,

        # Every label of the tenant, from Get-Label.
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [object[]] $Label
    )

    $text = ([string]$Value).Trim()
    if (-not $text) { return 'Unknown' }
    $found = @($Label | Where-Object { [string]$_.ImmutableId -eq $text -or [string]$_.Guid -eq $text })
    if ($found.Count -eq 0) { $found = @($Label | Where-Object { [string]$_.Name -eq $text -or [string]$_.DisplayName -eq $text }) }
    if ($found.Count -eq 0) { return 'Unknown' }
    if ($found.Count -gt 1) { return 'Ambiguous' }
    if ($found[0].ContentType -match 'File') { 'File' } else { 'NotFile' }
}

function Format-MtDexpoLabelScope {
    <#
    .SYNOPSIS
    Writes who gets the labels, as a table with one line for each label policy.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        # The policies, from Get-MtDexpoLabelScope.
        [Parameter(Mandatory)]
        [object[]] $Scope
    )

    $lines = foreach ($row in $Scope) {
        $who = if (-not $row.IsRead) { 'Not read in full' } elseif ($row.IsEveryone) { 'Yes' } else { 'No' }
        "| $(Format-MtDexpoTenantText -Text $row.Name) | $who | $(if ($row.IsAll) { 'All' } else { $row.Named }) | $($row.Groups) | $($row.Exceptions) | $($row.Scopes) | $($row.Units) |"
    }
    "| Label policy | Whole company | Accounts or groups | Microsoft 365 groups | Exceptions | Adaptive scopes | Administrative units |`n| --- | --- | --- | --- | --- | --- | --- |`n$($lines -join "`n")"
}
