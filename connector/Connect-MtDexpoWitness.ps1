function Connect-MtDexpoWitness {
    <#
    .SYNOPSIS
    Signs the witness in to SharePoint search. Connect-Maester -Service DEXPO.Witness calls it.

    .DESCRIPTION
    The witness is a test account that looks like a new hire. Before anything is asked of it, the account that runs the
    audit reads the witness, the dedicated application and its consent through Microsoft Graph. Any check that fails,
    or that cannot be read, refuses the witness: no sign-in is started and no consent is requested. Two reads only add a
    note when they fail, shown here and in the result of MP.DEXPO.1001: the roles and the groups that the witness could
    activate.

    The sign-in is made by MSAL, the library that the Microsoft Graph module loads. It opens the default browser.
    The witness always has to sign in again: no open session is reused. The token stays in memory and is dropped by Disconnect-Maester.

    Its parameters come from -ServiceSetting, from Connections.DEXPO.Witness in maester-config.json, or from the
    MAESTER_DEXPO_WITNESS_<NAME> environment variables.
    #>
    [CmdletBinding()]
    param(
        # The user principal name of the witness.
        [string] $UserPrincipalName,

        # The application (client) ID of the dedicated application.
        [string] $ClientId,

        # The SharePoint address, such as https://contoso.sharepoint.com. Read from Microsoft Graph when it is not set.
        [string] $SharePointUrl
    )

    $null = Clear-MtDexpoWitnessSession
    if (-not $UserPrincipalName -or -not $ClientId) { throw (Get-MtDexpoRefusal -Reason 'MissingSetting') }

    $context = Get-MgContext
    if (-not $context) { throw (Get-MtDexpoRefusal -Reason 'GraphNotConnected') }
    # The sign-in address and *.sharepoint.com are those of the global cloud only.
    if ($context.Environment -ne 'Global') { throw (Get-MtDexpoRefusal -Reason 'CloudNotSupported') }

    $library = Get-MtDexpoSignInLibrary
    if (-not $library) { throw (Get-MtDexpoRefusal -Reason 'LibraryNotFound') }

    $witness = Get-MtDexpoWitness -UserPrincipalName $UserPrincipalName -ClientId $ClientId -Context $context
    $address = Resolve-MtDexpoSharePointUrl -SharePointUrl $SharePointUrl
    foreach ($note in $witness.Notes) { Write-Warning $note }

    Write-Host "A browser opens for the witness. Copy its address into a private window and sign in as $($witness.UserPrincipalName)."
    $session = Start-MtDexpoWitnessSignIn -Library $library -ClientId $ClientId -TenantId $context.TenantId -UserPrincipalName $witness.UserPrincipalName -SharePointUrl $address

    # From here on, any failure takes the witness out of the library's memory before it is reported.
    try {
        # The account that signed in must be the one that was checked, in the same tenant, with the one right the pack needs.
        $scope = Get-MtDexpoSearchScope -SharePointUrl $address
        if ($session.TenantId -ne $context.TenantId -or $session.UniqueId -ne $witness.Id) { throw (Get-MtDexpoRefusal -Reason 'WrongAccount') }
        if ($session.Scopes -notcontains $scope) { throw (Get-MtDexpoRefusal -Reason 'ScopeMissing') }

        $state = @{
            Application   = $session.Application
            Account       = $session.Account
            ExpiresOn     = $session.ExpiresOn
            SharePointUrl = $address
            TenantId      = $context.TenantId
            Witness       = $witness
        }
        Set-MtConnectionState -Service 'DEXPO.Witness' -Value $state -Account $witness.UserPrincipalName -Tenant $address
    } catch {
        Remove-MtDexpoSignIn -Application $session.Application -Account $session.Account
        throw
    }
}

function Test-MtDexpoWitness {
    <#
    .SYNOPSIS
    Returns $true while the witness is signed in, Microsoft Graph is still connected to the same tenant, and Graph is
    not connected with the witness itself.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $state = Get-MtConnectionState -Service 'DEXPO.Witness'
    if (-not $state) { return $false }
    (Test-MtDexpoWitnessContext -State $state) -and ([datetime]$state.ExpiresOn).ToUniversalTime() -gt [datetime]::UtcNow
}

function Test-MtDexpoWitnessContext {
    <#
    .SYNOPSIS
    Returns whether the connection of Microsoft Graph still fits the witness: the same tenant, and another account.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        # The state of the witness connection.
        [Parameter(Mandatory)]
        [object] $State
    )

    $context = Get-MgContext
    if (-not $context -or $context.TenantId -ne $State.TenantId) { return $false }
    # The audit now runs with the witness: its results would describe what the auditor sees.
    -not ($context.Account -and $State.Witness.UserPrincipalName -and [string]$context.Account -eq [string]$State.Witness.UserPrincipalName)
}

function Update-MtDexpoWitness {
    <#
    .SYNOPSIS
    Gets a new token for the witness without a new sign-in. Maester calls it shortly before the token expires.
    #>
    [CmdletBinding()]
    param()

    $state = Get-MtConnectionState -Service 'DEXPO.Witness'
    if (-not $state) { return }
    # Before any token: Microsoft Graph may now be in another tenant, or connected with the witness itself.
    if (-not (Test-MtDexpoWitnessContext -State $state)) {
        Clear-MtDexpoWitnessSession
        return
    }
    try { $token = Get-MtDexpoWitnessToken -State $state -ForceRefresh } catch {
        # A temporary outage does not shorten or extend the current session.
        $status = Get-MtDexpoHttpStatus -ErrorRecord $_
        $failure = $_.Exception.GetBaseException()
        Write-Verbose "The witness token could not be renewed: $($failure.Message)"
        $temporary = $status -in 408, 429, 500, 502, 503, 504 -or $failure -is [TimeoutException] -or $failure -is [OperationCanceledException] -or
            ($null -eq $status -and $failure -is [System.ComponentModel.Win32Exception] -and $failure.GetType().Name -eq 'SocketException')
        if ($temporary -and ([datetime]$state.ExpiresOn).ToUniversalTime() -gt [datetime]::UtcNow) { return }
        throw (Get-MtDexpoRefusal -Reason 'WitnessToken')
    }
    $state.ExpiresOn = $token.ExpiresOn
    Set-MtConnectionState -Service 'DEXPO.Witness' -Value $state -Account $state.Witness.UserPrincipalName -Tenant $state.SharePointUrl
}

function Disconnect-MtDexpoWitness {
    <#
    .SYNOPSIS
    Removes the witness from the library's memory and forgets the connection.
    #>
    [CmdletBinding()]
    param()

    Clear-MtDexpoWitnessSession
}
