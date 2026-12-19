function Get-MtDexpoSignInLibrary {
    <#
    .SYNOPSIS
    Finds MSAL, the sign-in library that the Microsoft Graph module loaded at Connect-MgGraph, or returns nothing.

    .DESCRIPTION
    The Microsoft Graph module loads its copy apart from the session, so its types cannot be named in code. They are
    reached through the library that is already in memory. The pack loads and compiles nothing.
    #>
    [CmdletBinding()]
    [OutputType([System.Reflection.Assembly])]
    param()

    [AppDomain]::CurrentDomain.GetAssemblies() |
        Where-Object { $_.GetName().Name -eq 'Microsoft.Identity.Client' -and $_.Location -like '*Microsoft.Graph.Authentication*' } |
        Select-Object -First 1
}

function Start-MtDexpoWitnessSignIn {
    <#
    .SYNOPSIS
    Signs the witness in with MSAL in the default browser and returns what MSAL says about the sign-in.

    .DESCRIPTION
    The witness always has to sign in again: no open session is reused. MSAL asks for a new sign-in (Prompt.ForceLogin), so an open session of the administrator is never taken over. Only the rights that
    are already consented are asked for (.default). The expected sign-in asks for no new consent; cancel any consent
    request you did not expect. Nothing is written to disk.
    Returns Application, Account, UniqueId, TenantId, Scopes and ExpiresOn. The token itself is not returned.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        # The library that Get-MtDexpoSignInLibrary found.
        [Parameter(Mandatory)]
        [object] $Library,

        # The application (client) ID of the dedicated application.
        [Parameter(Mandatory)]
        [string] $ClientId,

        # The tenant to sign in to.
        [Parameter(Mandatory)]
        [string] $TenantId,

        # The witness, shown on the sign-in page.
        [Parameter(Mandatory)]
        [string] $UserPrincipalName,

        # The SharePoint address the token is for.
        [Parameter(Mandatory)]
        [string] $SharePointUrl,

        # How long to wait for the sign-in, in seconds.
        [Parameter()]
        [ValidateRange(1, 3600)]
        [int] $TimeoutSeconds = 600
    )

    $cancel = [System.Threading.CancellationTokenSource]::new([timespan]::FromSeconds($TimeoutSeconds))
    $task = $null
    try {
        $builderType = $Library.GetType('Microsoft.Identity.Client.PublicClientApplicationBuilder', $true)
        $promptType = $Library.GetType('Microsoft.Identity.Client.Prompt', $true)
        $application = $builderType::Create($ClientId).WithAuthority("https://login.microsoftonline.com/$TenantId").WithRedirectUri('http://localhost').Build()
        $request = $application.AcquireTokenInteractive([string[]]@("$SharePointUrl/.default")).WithPrompt($promptType::ForceLogin).WithLoginHint($UserPrincipalName).WithUseEmbeddedWebView($false)
        $task = $request.ExecuteAsync($cancel.Token)
        # Short waits, so that Ctrl+C still stops the command.
        while (-not $task.IsCompleted) { Start-Sleep -Milliseconds 250 }
        $result = $task.GetAwaiter().GetResult()
    } catch {
        Write-Verbose "The sign-in of the witness failed: $($_.Exception.GetBaseException().Message)"
        throw (Get-MtDexpoRefusal -Reason 'SignInFailed')
    } finally {
        if ($task -and -not $task.IsCompleted) { $cancel.Cancel() }
    }

    [pscustomobject]@{
        Application = $application
        Account     = $result.Account
        UniqueId    = [string]$result.UniqueId
        TenantId    = [string]$result.TenantId
        Scopes      = [string[]]@($result.Scopes)
        ExpiresOn   = $result.ExpiresOn.UtcDateTime
    }
}

function Get-MtDexpoWitnessToken {
    <#
    .SYNOPSIS
    Returns the witness's current token from the library's memory, renewed when it has to be, with its expiry.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        # The connection that Connect-MtDexpoWitness kept.
        [Parameter(Mandatory)]
        [object] $State,

        # Ask for a new token even when the current one is still valid.
        [Parameter()]
        [switch] $ForceRefresh
    )

    $request = $State.Application.AcquireTokenSilent([string[]]@("$($State.SharePointUrl)/.default"), $State.Account).WithForceRefresh([bool]$ForceRefresh)
    $result = $request.ExecuteAsync().GetAwaiter().GetResult()
    if ([string]$result.UniqueId -ne $State.Witness.Id -or [string]$result.TenantId -ne $State.TenantId) { throw (Get-MtDexpoRefusal -Reason 'WrongAccount') }
    [pscustomobject]@{ AccessToken = [string]$result.AccessToken; ExpiresOn = $result.ExpiresOn.UtcDateTime }
}

function Remove-MtDexpoSignIn {
    <#
    .SYNOPSIS
    Removes an account, with its tokens, from the memory of the sign-in library.
    #>
    [CmdletBinding()]
    param(
        # The library's application object.
        [Parameter()]
        [AllowNull()]
        [object] $Application,

        # The library's account object.
        [Parameter()]
        [AllowNull()]
        [object] $Account
    )

    if (-not $Application -or -not $Account) { return }
    try { $null = $Application.RemoveAsync($Account).GetAwaiter().GetResult() } catch {
        # The tokens stay in memory until the console closes: say so.
        Write-Warning "The witness was not removed from the memory of the sign-in library ($($_.Exception.GetBaseException().Message)). Close this PowerShell window to drop its tokens."
    }
}

function Clear-MtDexpoWitnessSession {
    <#
    .SYNOPSIS
    Ends the witness's session: its account leaves the library's memory, and the connection and the results are forgotten.
    #>
    [CmdletBinding()]
    param()

    $state = Get-MtConnectionState -Service 'DEXPO.Witness'
    # The results of the run hold what the witness found: they go with it.
    $script:MtDexpoRun = $null
    if (-not $state) { return }
    try { Remove-MtDexpoSignIn -Application $state.Application -Account $state.Account }
    finally { Clear-MtConnectionState -Service 'DEXPO.Witness' }
}
