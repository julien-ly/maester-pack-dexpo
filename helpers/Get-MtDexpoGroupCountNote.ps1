function Get-MtDexpoGroupCount {
    <#
    .SYNOPSIS
    Counts the Microsoft 365 groups that CIS.M365.1.2.1 reads: how many, how many hide their membership, and how many
    have no visibility that can be read.

    .DESCRIPTION
    Sends the same request as the check, which Maester answers from its cache. Microsoft Graph documents visibility as
    nullable: a group without it is neither public nor private for the pack. Returns Total, Hidden, Unknown and IsRead,
    which is $false when the request failed.

    .LINK
    https://learn.microsoft.com/graph/api/resources/group
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param()

    try { $groups = @(Invoke-MtGraphRequest -RelativeUri 'groups' -ApiVersion v1.0 -Filter "groupTypes/any(c:c eq 'Unified')" -ErrorAction Stop | Where-Object { $_ }) } catch {
        Write-Verbose "The Microsoft 365 groups were not counted: $($_.Exception.Message)"
        return [pscustomobject]@{ Total = $null; Hidden = $null; Unknown = $null; IsRead = $false }
    }
    [pscustomobject]@{
        Total   = $groups.Count
        Hidden  = @($groups | Where-Object { [string]$_.visibility -eq 'HiddenMembership' }).Count
        Unknown = @($groups | Where-Object { -not $_.PSObject.Properties['visibility'] -or [string]::IsNullOrWhiteSpace([string]$_.visibility) }).Count
        IsRead  = $true
    }
}

function Format-MtDexpoGroupCountNote {
    <#
    .SYNOPSIS
    Says how many Microsoft 365 groups CIS.M365.1.2.1 read, and how many of them hide their membership.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        # The count, from Get-MtDexpoGroupCount.
        [Parameter(Mandatory)]
        [object] $Count
    )

    if (-not $Count.IsRead) { return 'How many Microsoft 365 groups it read could not be counted.' }
    $hidden = $Count.Hidden
    $text = "It read $($Count.Total) Microsoft 365 group$(if ($Count.Total -ne 1) { 's' }) and lists the public ones, the first 50 in its table. A group with hidden membership is not public: $(if ($hidden -eq 0) { 'none here' } elseif ($hidden -eq 1) { 'one here, not listed' } else { "$hidden here, not listed" })."
    if ($Count.Unknown -gt 0) { $text += " Microsoft Graph returned no visibility for $($Count.Unknown) of them." }
    $text
}
