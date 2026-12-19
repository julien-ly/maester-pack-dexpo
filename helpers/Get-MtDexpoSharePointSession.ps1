function Import-MtDexpoSharePointModule {
    <#
    .SYNOPSIS
    Loads the SharePoint Online module of Microsoft, or refuses when it is missing or too old to sign in here.

    .DESCRIPTION
    It is loaded only when DEXPO.SharePointAdmin is used, after the modules of Maester: PnP.PowerShell does not load any more
    once this module is in the session.
    #>
    [CmdletBinding()]
    param()

    if (-not (Get-Command -Name 'Get-SPOSite' -ErrorAction SilentlyContinue)) {
        try { Import-Module -Name 'Microsoft.Online.SharePoint.PowerShell' -WarningAction SilentlyContinue -ErrorAction Stop } catch {
            Write-Verbose "The SharePoint Online module was not loaded: $($_.Exception.Message)"
            throw (Get-MtDexpoRefusal -Reason 'SharePointModuleMissing')
        }
    }
    # Loaded with -UseWindowsPowerShell, the module runs in another process: its session cannot be read here.
    if (-not (Test-MtDexpoSharePointInProcess)) { throw (Get-MtDexpoRefusal -Reason 'SharePointModuleProxy') }
    $command = Get-Command -Name 'Connect-SPOService' -ErrorAction SilentlyContinue
    if (-not $command -or -not $command.Parameters.ContainsKey('UseSystemBrowser')) { throw (Get-MtDexpoRefusal -Reason 'SharePointModuleOld') }
}

function Test-MtDexpoSharePointInProcess {
    <#
    .SYNOPSIS
    Returns whether the SharePoint Online module runs in this process: its session type is loaded here, and the
    commands that the pack calls do not go through another process.

    .DESCRIPTION
    After an import without -UseWindowsPowerShell and a Remove-Module, the assembly stays loaded. An import with
    -UseWindowsPowerShell then gives proxy functions, while the type is still found. The commands are therefore checked
    too, as PowerShell resolves them: a command of a module made for implicit remoting, which is how
    -UseWindowsPowerShell loads a module, or a cmdlet from another assembly than the session type, is refused.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        # The type of the session of the module.
        [Parameter()]
        [string] $TypeName = 'Microsoft.Online.SharePoint.PowerShell.SPOService',

        # The commands that the pack calls.
        [Parameter()]
        [string[]] $CommandName = @('Connect-SPOService', 'Get-SPOSite')
    )

    $type = $TypeName -as [type]
    if (-not $type) { return $false }
    foreach ($name in $CommandName) {
        # The command that runs under this name, as PowerShell resolves it: a function or an alias comes first.
        $command = Get-Command -Name $name -ErrorAction SilentlyContinue | Select-Object -First 1
        if (-not $command) { return $false }
        $module = $command.Module
        # A module made for implicit remoting says so in its data, and PowerShell writes it in a folder of its own.
        if ($module -and $module.PrivateData -is [System.Collections.IDictionary] -and $module.PrivateData['ImplicitRemoting']) { return $false }
        if ($module -and [string]$module.Path -match 'remoteIpMoProxy') { return $false }
        if ($command.CommandType -eq 'Cmdlet' -and $command.ImplementingType -and $command.ImplementingType.Assembly -ne $type.Assembly) { return $false }
    }
    $true
}

function Get-MtDexpoSharePointSession {
    <#
    .SYNOPSIS
    Returns the SharePoint Online session of this console: its address, account, account ID and tenant, or nothing without
    a session.

    .DESCRIPTION
    The module has no command that says who is signed in, so these values are read from its own session object, which it
    does not make public. Context is the connection that the commands of the module use. The token is not read. When a later
    version keeps them elsewhere, nothing is returned or the account stays empty, and the connector refuses the session.

    The account ID is the object ID of the account in the tenant. A version of the module without it changes nothing else:
    UserId stays empty.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param()

    $type = 'Microsoft.Online.SharePoint.PowerShell.SPOService' -as [type]
    if (-not $type) { return }
    $flags = [System.Reflection.BindingFlags]'Instance, Static, Public, NonPublic'
    $current = $type.GetProperty('CurrentService', $flags)
    $service = if ($current) { $current.GetValue($null) } else { $null }
    if (-not $service) { return }

    $account = $tenant = $userId = $null
    try {
        $session = $service.Context.GetType().GetProperty('OAuthSession', $flags).GetValue($service.Context)
        $account = [string]$session.GetType().GetProperty('UserDisplayableId', $flags).GetValue($session)
        $tenant = [string]$session.GetType().GetProperty('TenantId', $flags).GetValue($session)
        $property = $session.GetType().GetProperty('UserId', $flags)
        $value = if ($property) { [string]$property.GetValue($session) } else { '' }
        if ($value -as [guid] -and [guid]$value -ne [guid]::Empty) { $userId = $value }
    } catch { Write-Verbose "The SharePoint Online session was not read: $($_.Exception.Message)" }
    [pscustomobject]@{ Url = ([string]$service.Url).TrimEnd('/').ToLowerInvariant(); Account = $account; UserId = $userId; TenantId = $tenant; Context = $service.Context }
}

function Clear-MtDexpoSharePointSession {
    <#
    .SYNOPSIS
    Ends the SharePoint Online session that the pack opened, and forgets the connection and its results.

    .DESCRIPTION
    A session that was there before the pack stays open: the pack closes only what it opened.
    #>
    [CmdletBinding()]
    param()

    $state = Get-MtConnectionState -Service 'DEXPO.SharePointAdmin'
    if (-not $state) { return }
    # Only the session that the pack opened, and still the same object: a session opened since then in this console
    # stays, even with the same account on the same address, because Connect-SPOService replaces the previous one.
    $session = if ($state.IsOwned) { Get-MtDexpoSharePointSession } else { $null }
    if ($session -and $state.Context -and [object]::ReferenceEquals($session.Context, $state.Context)) {
        try { Disconnect-SPOService -ErrorAction Stop } catch { Write-Verbose "The SharePoint Online session was not closed: $($_.Exception.Message)" }
    }
    $script:MtDexpoRun = $null
    Clear-MtConnectionState -Service 'DEXPO.SharePointAdmin'
}
