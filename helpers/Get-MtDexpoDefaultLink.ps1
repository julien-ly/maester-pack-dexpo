function Get-MtDexpoDefaultLink {
    <#
    .SYNOPSIS
    Reads the newer settings of the default sharing link, next to DefaultSharingLinkType, from the SharePoint Online
    settings that Maester already holds.

    .DESCRIPTION
    The Maester check CISA.MS.SHAREPOINT.2.1 reads DefaultSharingLinkType. Microsoft says that CoreDefaultShareLinkScope,
    for SharePoint sites, and OneDriveDefaultShareLinkScope, for OneDrive, replace it. CoreDefaultLinkToExistingAccess and
    OneDriveDefaultLinkToExistingAccess, when true, make the default a link for the people who already have access.

    This reads them with Get-MtSpo, the same settings that the check read. Each of the four is read on its own, and each
    service, SharePoint sites and OneDrive, is compared on its own: Same, Different or Unknown.

    - DefaultLinkToExistingAccess true makes the default a link for the people who already have access, whatever the
      scope says;
    - otherwise a scope that is set gives the default. When the scope is Uninitialized, the pack assumes
      DefaultSharingLinkType applies;
    - a setting that is not returned, or DefaultSharingLinkType at None, which selects no fixed link, gives Unknown,
      never a difference.

    Returns IsRead, Comparison (Same, Different or Unknown, the worst of the two services: Different, then Unknown),
    Differs, Rows (Setting, ReadByCheck, Where, Value) and Note.

    .LINK
    https://learn.microsoft.com/powershell/module/microsoft.online.sharepoint.powershell/set-spotenant
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param()

    $result = [pscustomobject]@{ IsRead = $false; Comparison = 'Unknown'; Differs = $false; Rows = @(); Note = '' }
    $tenant = $null
    try { $tenant = Get-MtSpo -ErrorAction Stop } catch { Write-Verbose "The settings of SharePoint Online were not read: $($_.Exception.Message)" }
    if ($null -eq $tenant) {
        $result.Note = 'The newer settings of the default link were not read: the settings of SharePoint Online did not come back.'
        return $result
    }
    $properties = $tenant.PSObject.Properties

    # What each value of DefaultSharingLinkType selects, in the words of the newer settings. None selects no fixed link.
    $legacy = if ($properties['DefaultSharingLinkType']) { [string]$tenant.DefaultSharingLinkType } else { '' }
    $same = switch ($legacy) { 'Direct' { 'SpecificPeople' } 'Internal' { 'Organization' } 'AnonymousAccess' { 'Anyone' } default { $null } }
    $rows = [System.Collections.Generic.List[object]]::new()
    $rows.Add([pscustomobject]@{ Setting = 'DefaultSharingLinkType'; ReadByCheck = $true; Where = 'SharePoint and OneDrive'; Value = $(if ($legacy) { $legacy } else { 'Not returned' }) })
    $states = foreach ($place in @(@{ Prefix = 'Core'; Where = 'SharePoint sites' }, @{ Prefix = 'OneDrive'; Where = 'OneDrive' })) {
        $scopeName = "$($place.Prefix)DefaultShareLinkScope"
        $existingName = "$($place.Prefix)DefaultLinkToExistingAccess"
        $scope = if ($properties[$scopeName]) { [string]$tenant.$scopeName } else { '' }
        $existing = if ($properties[$existingName]) { $tenant.$existingName } else { $null }
        $rows.Add([pscustomobject]@{ Setting = $scopeName; ReadByCheck = $false; Where = $place.Where; Value = $(if (-not $scope) { 'Not returned' } elseif ($scope -eq 'Uninitialized') { 'Uninitialized: not set' } else { $scope }) })
        $rows.Add([pscustomobject]@{ Setting = $existingName; ReadByCheck = $false; Where = $place.Where; Value = $(if ($null -eq $existing) { 'Not returned' } else { [string]$existing }) })
        # The link that this service gives by default, when it is known.
        $effective = if ($existing -eq $true) { 'ExistingAccess' } elseif ($null -eq $existing -or -not $scope) { $null } elseif ($scope -eq 'Uninitialized') { $same } else { $scope }
        if (-not $effective -or -not $same) { 'Unknown' } elseif ($effective -eq $same) { 'Same' } else { 'Different' }
    }
    $result.Comparison = if ($states -contains 'Different') { 'Different' } elseif ($states -contains 'Unknown') { 'Unknown' } else { 'Same' }
    $result.Differs = $result.Comparison -eq 'Different'
    $result.IsRead = $true
    $result.Rows = $rows.ToArray()
    $result
}

function Format-MtDexpoDefaultLink {
    <#
    .SYNOPSIS
    Writes the settings of the default link as a table.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        # The settings, from Get-MtDexpoDefaultLink.
        [Parameter(Mandatory)]
        [object] $Link
    )

    $lines = foreach ($row in $Link.Rows) { "| ``$($row.Setting)``$(if ($row.ReadByCheck) { ', read by the Maester check' }) | $($row.Where) | $($row.Value) |" }
    "| Setting | Where | Value |`n| --- | --- | --- |`n$($lines -join "`n")"
}
