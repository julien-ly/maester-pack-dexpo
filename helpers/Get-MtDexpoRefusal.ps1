function Get-MtDexpoRefusal {
    <#
    .SYNOPSIS
    Returns the sentence that says why the pack refused the witness or the SharePoint session.

    .DESCRIPTION
    Connect-Maester shows the sentence in its table of connections and cuts it at 110 characters, so each one is
    shorter. They are kept together here so that their length and wording can be checked in one place.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        # Which refusal to return.
        [Parameter(Mandatory)]
        [ValidateSet('MissingSetting', 'GraphNotConnected', 'CloudNotSupported', 'LibraryNotFound', 'WitnessNotFound', 'WitnessIsGuest',
            'WitnessIsAuditor', 'WitnessHasRole', 'WitnessCanJoinRoleGroup', 'WitnessCanOwnRoleGroup', 'WitnessHasNoLicense', 'ApplicationNotReady', 'ConsentMissing', 'ConsentForEveryone', 'ConsentForAnotherAccount', 'AddressNotRead',
            'AddressNotValid', 'CheckNotRead', 'WitnessToken', 'SignInFailed', 'WrongAccount', 'ScopeMissing', 'AdminUrlMissing', 'AdminUrlNotValid',
            'SharePointNeedsGraph', 'SharePointCloudNotSupported', 'SharePointModuleMissing', 'SharePointModuleOld', 'SharePointModuleProxy', 'OtherSharePointSession',
            'SharePointSignInFailed', 'SharePointSessionNotRead', 'WrongSharePointTenant')]
        [string] $Reason,

        # Only the category of a failed Graph read can appear in the refusal.
        [Parameter()]
        [object] $ErrorRecord
    )

    switch ($Reason) {
        'MissingSetting' { 'Set UserPrincipalName and ClientId for DEXPO.Witness. Nothing was requested. See the README.' }
        'GraphNotConnected' { 'Connect Microsoft Graph in this console first: the witness signs in with its library.' }
        'CloudNotSupported' { 'The witness can only sign in to the global Microsoft cloud. Nothing was requested.' }
        'LibraryNotFound' { 'The sign-in library of the Microsoft Graph module was not found. Nothing was requested.' }
        'WitnessNotFound' { 'The witness account does not exist in this tenant, or it is disabled.' }
        'WitnessIsGuest' { 'The witness is a guest or an external account. Use a member account that looks like a new hire.' }
        'WitnessIsAuditor' { 'The witness is the account that runs the audit. Use another account.' }
        'WitnessHasRole' { 'The witness holds or can activate an Entra role. Use an account without any role.' }
        'WitnessCanJoinRoleGroup' { 'The witness can activate membership of a group that can hold an Entra role. Use another account.' }
        'WitnessCanOwnRoleGroup' { 'The witness can activate ownership of a group that can hold an Entra role. Use another account.' }
        'WitnessHasNoLicense' { 'The witness has no active SharePoint license.' }
        'ApplicationNotReady' { 'The application is missing, disabled or not assigned to the witness. See the README.' }
        'ConsentMissing' { 'Sites.Search.All is not consented for the witness. Nothing was requested. See the README.' }
        'ConsentForEveryone' { 'The application is consented for everyone. Consent it for the witness alone: see the README.' }
        'ConsentForAnotherAccount' { 'The application is consented for an account other than the witness. Consent it for the witness alone.' }
        'AddressNotRead' { 'The SharePoint address could not be read. Add SharePointUrl to the DEXPO.Witness settings.' }
        'AddressNotValid' { 'SharePointUrl must look like https://contoso.sharepoint.com. Nothing was requested.' }
        'CheckNotRead' { "A Graph read failed ($(Get-MtDexpoErrorCategory -ErrorRecord $ErrorRecord)). The witness could not be checked." }
        'WitnessToken' { 'The pack could not get a token for the witness. Try again. If the problem persists, reconnect DEXPO.Witness.' }
        'SignInFailed' { 'The witness did not sign in, or the sign-in was refused. Run Connect-Maester -Verbose for the reason.' }
        'WrongAccount' { 'The account that signed in is not the witness. Open the address in a private window.' }
        'ScopeMissing' { 'The witness signed in without Sites.Search.All. Check the consent of the application.' }
        'AdminUrlMissing' { 'Set AdminUrl for DEXPO.SharePointAdmin, such as https://contoso-admin.sharepoint.com. See the README.' }
        'AdminUrlNotValid' { 'AdminUrl must look like https://contoso-admin.sharepoint.com. Nothing was requested.' }
        'SharePointNeedsGraph' { 'Connect Microsoft Graph in this console first: both sessions must be in the same tenant.' }
        'SharePointCloudNotSupported' { 'SharePoint is only read in the global Microsoft cloud. Nothing was requested.' }
        'SharePointModuleMissing' { 'Install the module Microsoft.Online.SharePoint.PowerShell first. Nothing was requested.' }
        'SharePointModuleOld' { 'Update the module Microsoft.Online.SharePoint.PowerShell: it has no -UseSystemBrowser.' }
        'SharePointModuleProxy' { 'Import the SharePoint Online module without -UseWindowsPowerShell. Tried with 16.0.27424.12000.' }
        'OtherSharePointSession' { 'This console has a SharePoint Online session on another address. Run Disconnect-SPOService first.' }
        'SharePointSignInFailed' { 'SharePoint Online refused the sign-in. Try the SharePoint Administrator role, and see -Verbose.' }
        'SharePointSessionNotRead' { 'The SharePoint session was not read. Tried with Microsoft.Online.SharePoint.PowerShell 16.0.27424.12000.' }
        'WrongSharePointTenant' { 'SharePoint Online and Microsoft Graph are in different tenants. The session was not kept.' }
    }
}

function Get-MtDexpoHttpStatus {
    <#
    .SYNOPSIS
    Returns the HTTP status that an error carries in its structure, or nothing.

    .DESCRIPTION
    Reads the status of the response, never the text of the message, along the chain of inner exceptions.
    #>
    [CmdletBinding()]
    [OutputType([int])]
    param(
        # The error.
        [Parameter(Mandatory)]
        [AllowNull()]
        [object] $ErrorRecord
    )

    $exception = if ($ErrorRecord -is [System.Management.Automation.ErrorRecord]) { $ErrorRecord.Exception } else { $ErrorRecord }
    for (; $exception; $exception = $exception.InnerException) {
        foreach ($holder in @($exception.PSObject.Properties['Response'], $exception.PSObject.Properties['StatusCode'], $exception.PSObject.Properties['HttpStatusCode'])) {
            if (-not $holder -or $null -eq $holder.Value) { continue }
            $value = if ($holder.Name -eq 'Response') { $holder.Value.StatusCode } else { $holder.Value }
            $number = 0
            try { $number = [int]$value } catch { continue }
            if ($number -ge 100 -and $number -le 599) { return $number }
        }
    }
}

function Get-MtDexpoErrorCategory {
    <#
    .SYNOPSIS
    Returns what a result may say of an error: its HTTP status and a code that the pack knows, never its message.

    .DESCRIPTION
    The message of an error can hold an address, an ID, an account or a name. It goes to the verbose stream only.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        # The error.
        [Parameter(Mandatory)]
        [AllowNull()]
        [object] $ErrorRecord
    )

    $exception = if ($ErrorRecord -is [System.Management.Automation.ErrorRecord]) { $ErrorRecord.Exception } else { $ErrorRecord }
    Write-Verbose "Error kept out of the result: $(if ($exception) { $exception.Message })"
    $status = Get-MtDexpoHttpStatus -ErrorRecord $ErrorRecord
    $known = 'Authorization_RequestDenied', 'Authorization_IdentityNotFound', 'Request_ResourceNotFound', 'Request_BadRequest', 'Request_UnsupportedQuery', 'InvalidAuthenticationToken', 'AccessDenied', 'accessDenied', 'Forbidden', 'itemNotFound', 'TooManyRequests', 'activityLimitReached', 'serviceNotAvailable', 'UnknownError', 'generalException'
    $text = "$(if ($exception) { $exception.Message }) $(if ($ErrorRecord -is [System.Management.Automation.ErrorRecord] -and $ErrorRecord.ErrorDetails) { $ErrorRecord.ErrorDetails.Message })"
    $code = [regex]::Match($text, '"code"\s*:\s*"([A-Za-z_]+)"').Groups[1].Value
    $parts = @(if ($status) { "HTTP $status" }) + @(if ($code -cin $known) { $code })
    if ($parts) { $parts -join ', ' } else { 'no HTTP status' }
}
