function Invoke-MtDexpoBuiltInCheck {
    <#
    .SYNOPSIS
    Runs one check that ships with Maester and reports its verdict as the result of the calling test.

    .DESCRIPTION
    This pack copies no check of Maester. It runs the check with Invoke-MtTest, which is Maester's way to reuse one: the
    check gets the configuration of the current run, its own parameters included.

    The verdict is the one of the check: passed, failed or to investigate. Everything else is a skip with the reason, so
    that a missing connection, license or permission is never read as a failure: a check that this version of Maester
    does not have, a check that was skipped, and access denied. Any other error ends the calling test in error.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        # The ID of the check, such as CIS.M365.1.2.1.
        [Parameter(Mandatory)]
        [string] $Id,

        # What a pass shows, and what it does not show. Written above the result of the check when it passes.
        [Parameter(Mandatory)]
        [string] $Passed,

        # A parameter of the check that a later version of Maester adds.
        [Parameter()]
        [string] $LaterParameter,

        # The sentence to write when the check does not pass and does not have that parameter yet.
        [Parameter()]
        [string] $LaterText,

        # Adds how many Microsoft 365 groups the check read, after its verdict. Read only when the check gave one.
        [Parameter()]
        [switch] $GroupNote
    )

    $check = Get-MtDexpoBuiltInResult -Id $Id
    if (-not $check) { return $null }
    $text = "Result of the Maester check **$Id**: $($check.Result.ToLowerInvariant())."
    if ($check.Result -ne 'Passed' -and $LaterParameter -and @($check.Parameters | Where-Object { $_.Name -eq $LaterParameter }).Count -eq 0) { $text += " $LaterText" }
    $verdict = $check.Result
    if ($GroupNote) {
        # A pass needs groups that were read, each with a visibility.
        $count = Get-MtDexpoGroupCount
        if ($verdict -eq 'Passed' -and $count.IsRead -and $count.Total -eq 0) {
            Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason "The Maester check $Id read no Microsoft 365 group: there is nothing to pass."
            return $null
        }
        $text += " $(Format-MtDexpoGroupCountNote -Count $count)"
        if ($verdict -eq 'Passed' -and (-not $count.IsRead -or $count.Unknown -gt 0)) {
            $verdict = 'Investigate'
            $reason = if (-not $count.IsRead) { 'The pack could not count the groups that the check read.' } else { 'A group with no reported visibility could be public.' }
            $text = "$reason`n`n$text"
        }
    }
    if ($verdict -eq 'Passed') { $text = "$Passed`n`n$text" }
    if ($check.Body -and $verdict -eq $check.Result) { $text += "`n`n$($check.Body)" }
    $detail = Get-MtDexpoResultDetail -Text $text
    if ($verdict -eq 'Investigate') { Add-MtTestResultDetail -Investigate @detail } else { Add-MtTestResultDetail @detail }
    $verdict -eq 'Passed'
}

function Get-MtDexpoBuiltInResult {
    <#
    .SYNOPSIS
    Runs one check that ships with Maester and returns its verdict and its text. Returns nothing when the check gave no
    verdict: the calling test is then skipped, with the reason.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        # The ID of the check, such as CIS.M365.1.2.1.
        [Parameter(Mandatory)]
        [string] $Id
    )

    $known = @(Get-MtTest -Id $Id -ErrorAction SilentlyContinue | Where-Object { $_.Id -eq $Id }) | Select-Object -First 1
    if (-not $known) {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason "This version of Maester does not have the check $Id."
        return $null
    }
    # A session left open on another tenant would put its verdict in this report, and so would one whose tenant is
    # not known.
    $match = @(Get-MtDexpoTenantMatch -Service @($known.Service))
    $other = @($match | Where-Object State -EQ 'OtherTenant' | ForEach-Object Name)
    if ($other.Count -gt 0) {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason "The Maester check $Id was not run: $($other -join ' and ') $(if ($other.Count -gt 1) { 'are' } else { 'is' }) connected to another tenant than Microsoft Graph."
        return $null
    }
    $unknown = @($match | Where-Object State -EQ 'TenantNotVerified' | ForEach-Object Name)
    if ($unknown.Count -gt 0) {
        $reason = "The Maester check $Id was not run. The tenant of this connection could not be verified: $($unknown -join ' and ')."
        if ($unknown -contains 'PnP.PowerShell') { $reason += ' Connect DEXPO.SharePointAdmin or DEXPO.Witness and check the SharePoint address in your PnP connection.' }
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason $reason
        return $null
    }

    $row = $null
    # Invoke-Maester clears these caches itself. A standalone check can inherit data from another tenant.
    if (-not (Test-MtDexpoInvokeMaester)) {
        if ($known.Service -contains 'Graph') { Clear-MtGraphCache }
        # The audit and DLP checks use Get-MtExo. MT.1173 reads the labels directly.
        if ($Id -in 'CIS.M365.3.1.1', 'CIS.M365.3.2.3') { Clear-MtExoCache }
        if ($known.Service -contains 'SharePointOnline') {
            # Get-MtSpo reads the settings immediately. Handle a refusal just like one from the check.
            try { $null = Get-MtSpo -ClearCache -ErrorAction Stop }
            catch { $row = [pscustomobject]@{ Result = 'Error'; ReasonDetail = ''; ErrorRecord = $_ } }
        }
    }
    $problem = ''
    $mtErrors = $null
    if (-not $row) {
        try { $row = @(Invoke-MtTest -Id $Id -ErrorAction SilentlyContinue -ErrorVariable mtErrors) | Where-Object { $_.Id -eq $Id } | Select-Object -First 1 } catch { $problem = [string]$_.Exception.Message }
    }
    if (-not $row) {
        if (-not $problem -and $mtErrors) { $problem = [string]$mtErrors[0].Exception.Message }
        # The message of the error stays out of the result.
        Write-Verbose "The Maester check $Id returned no result: $problem"
        throw "The Maester check $Id returned no result."
    }

    $result = [string]$row.Result
    $reason = [string]$row.ReasonDetail
    if ($result -eq 'Error') {
        $record = if ($row.PSObject.Properties['ErrorRecord']) { $row.ErrorRecord }
        $detail = "$reason $record"
        Write-Verbose "The Maester check $Id ended in error: $detail"
        # Only the kind of refusal is kept: the message of the error can hold an address or an account.
        $kind = switch -Regex ($detail) {
            '\b401\b|\bUnauthorized\b(?! operation)' { 'HTTP 401'; break }
            '\b403\b|Forbidden' { 'HTTP 403'; break }
            'Authorization_RequestDenied' { 'Authorization_RequestDenied'; break }
        }
        if (-not $kind) {
            if (($record -is [System.Management.Automation.ErrorRecord] -and (Test-MtDexpoAccessDenied -ErrorRecord $record)) -or (Test-MtDexpoAccessDenied -Message $detail)) { $kind = 'Access denied' }
            else { throw "The Maester check $Id ended in error." }
        }
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason "The Maester check $Id was refused access ($kind)."
        return $null
    }
    if ($result -notin 'Passed', 'Failed', 'Investigate') {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason "The Maester check $Id gave no verdict ($result). $reason".Trim()
        return $null
    }

    [pscustomobject]@{ Result = $result; Body = [string]$row.ResultDetail.TestResult; Parameters = @($known.Parameters) }
}

function Test-MtDexpoAuditCommand {
    <#
    .SYNOPSIS
    Returns whether an Exchange Online session gives Get-AdminAuditLogConfig: a connected session, other than one of
    Security & Compliance, whose module exports the command.

    .DESCRIPTION
    Security & Compliance PowerShell exports a command of the same name, which does not give the setting of the unified
    audit log. Returns $false when the sessions cannot be read.

    .LINK
    https://learn.microsoft.com/powershell/module/exchangepowershell/get-adminauditlogconfig
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    try { $sessions = @(Get-ConnectionInformation -ErrorAction Stop) } catch { Write-Verbose "The Exchange Online sessions were not read: $($_.Exception.Message)"; return $false }
    foreach ($session in $sessions) {
        if ($session.IsEopSession -eq $true -or $session.State -ne 'Connected' -or -not $session.ModuleName) { continue }
        $module = Get-Module -Name (Split-Path -Path ([string]$session.ModuleName) -Leaf)
        if (@($module | Where-Object { $_.ExportedCommands.ContainsKey('Get-AdminAuditLogConfig') }).Count -gt 0) { return $true }
    }
    $false
}

function Get-MtDexpoTenantMatch {
    <#
    .SYNOPSIS
    Returns, for each connected service of a check, whether it is in the tenant of Microsoft Graph: SameTenant,
    OtherTenant or TenantNotVerified.

    .DESCRIPTION
    Microsoft Graph gives the tenant of reference. Without it, nothing is compared and nothing is returned. A service
    that is not connected is not returned either: Maester skips its check.

    Exchange Online and Security & Compliance give their tenant through Get-ConnectionInformation. A session that does
    not give it, or sessions that cannot be read, are TenantNotVerified. For PnP.PowerShell, the name in the address of
    its connection is compared with the name of the SharePoint address that the pack already checked, through
    DEXPO.SharePointAdmin or the witness. Without one of them, PnP.PowerShell is TenantNotVerified. Returns Name and
    State.

    .LINK
    https://learn.microsoft.com/powershell/module/exchangepowershell/get-connectioninformation
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        # The services of the check.
        [Parameter()]
        [AllowEmptyCollection()]
        [string[]] $Service = @()
    )

    $tenant = [string](Get-MgContext).TenantId
    if (-not $tenant) { return }
    $names = @{ ExchangeOnline = 'Exchange Online'; SecurityCompliance = 'Security & Compliance'; SharePointOnline = 'PnP.PowerShell' }
    $states = [ordered]@{}
    $exchange = @($Service | Where-Object { $_ -in 'ExchangeOnline', 'SecurityCompliance' })
    if ($exchange.Count -gt 0 -and (Get-Command -Name Get-ConnectionInformation -ErrorAction SilentlyContinue)) {
        $read = $true
        $sessions = @(try { Get-ConnectionInformation -ErrorAction Stop } catch { Write-Verbose "The Exchange sessions were not read: $($_.Exception.Message)"; $read = $false })
        if (-not $read) { foreach ($kind in $exchange) { Set-MtDexpoTenantState -States $states -Kind $kind -State 'TenantNotVerified' } }
        foreach ($session in @($sessions | Where-Object { $_ -and [string]$_.State -eq 'Connected' })) {
            $kind = if ($session.IsEopSession) { 'SecurityCompliance' } else { 'ExchangeOnline' }
            if ($kind -notin $exchange) { continue }
            Set-MtDexpoTenantState -States $states -Kind $kind -State $(if (-not [string]$session.TenantID) { 'TenantNotVerified' } elseif ([string]$session.TenantID -ne $tenant) { 'OtherTenant' } else { 'SameTenant' })
        }
    }
    if ($Service -contains 'SharePointOnline' -and (Get-Command -Name Get-PnPConnection -ErrorAction SilentlyContinue)) {
        $pnp = try { Get-PnPConnection -ErrorAction Stop } catch { $null }
        if ($pnp) {
            $own = @(if (Test-MtDexpoSharePoint) { (Get-MtConnectionState -Service 'DEXPO.SharePointAdmin').AdminUrl }) + @(if (Test-MtDexpoWitness) { (Get-MtConnectionState -Service 'DEXPO.Witness').SharePointUrl })
            $own = @($own | Where-Object { $_ } | ForEach-Object { Get-MtDexpoSharePointName -Url $_ } | Select-Object -Unique)
            $name = if ($pnp.Url) { Get-MtDexpoSharePointName -Url $pnp.Url } else { '' }
            Set-MtDexpoTenantState -States $states -Kind 'SharePointOnline' -State $(if ($own.Count -eq 0 -or -not $name) { 'TenantNotVerified' } elseif ($name -notin $own) { 'OtherTenant' } else { 'SameTenant' })
        }
    }
    foreach ($kind in $states.Keys) { [pscustomobject]@{ Name = $names[$kind]; State = $states[$kind] } }
}

function Set-MtDexpoTenantState {
    <#
    .SYNOPSIS
    Keeps the worst state of a service: another tenant, then a tenant that could not be verified, then the same tenant.
    #>
    [CmdletBinding()]
    param(
        # The states, by service.
        [Parameter(Mandatory)]
        [System.Collections.Specialized.OrderedDictionary] $States,

        # The service.
        [Parameter(Mandatory)]
        [string] $Kind,

        # SameTenant, OtherTenant or TenantNotVerified.
        [Parameter(Mandatory)]
        [ValidateSet('SameTenant', 'OtherTenant', 'TenantNotVerified')]
        [string] $State
    )

    if (-not $States.Contains($Kind) -or $State -eq 'OtherTenant' -or ($State -eq 'TenantNotVerified' -and $States[$Kind] -eq 'SameTenant')) { $States[$Kind] = $State }
}

function Get-MtDexpoSharePointName {
    <#
    .SYNOPSIS
    Returns the name of a tenant in a SharePoint address: contoso for https://contoso-admin.sharepoint.com.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        # The address.
        [Parameter(Mandatory)]
        [string] $Url
    )

    $address = $Url -as [uri]
    if (-not $address -or -not $address.IsAbsoluteUri) { return '' }
    $address.Host.ToLowerInvariant() -replace '(-admin|-my)?\.sharepoint\.com$'
}
