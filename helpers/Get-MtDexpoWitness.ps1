function Get-MtDexpoWitness {
    <#
    .SYNOPSIS
    Checks the witness and the dedicated application with the account that runs the audit, before any sign-in.

    .DESCRIPTION
    Reads Microsoft Graph only. Returns the witness (Id, UserPrincipalName, Groups, Notes) or throws the sentence that
    says why it is refused. A check that cannot be read refuses the witness too, with two exceptions that only add a
    note, shown at the connection and in the result of MP.DEXPO.1001: the roles and the role-assignable groups that the
    witness could activate. Reading them can take Microsoft Entra ID P2, and for the groups a permission that Maester does
    not ask for by default.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        # The user principal name of the witness.
        [Parameter(Mandatory)]
        [string] $UserPrincipalName,

        # The application (client) ID of the dedicated application.
        [Parameter(Mandatory)]
        [string] $ClientId,

        # The Microsoft Graph context of the account that runs the audit.
        [Parameter(Mandatory)]
        [object] $Context
    )

    $name = $UserPrincipalName.Trim()
    if ($name -match '#EXT#') { throw (Get-MtDexpoRefusal -Reason 'WitnessIsGuest') }
    if ($name -notmatch '^[^@\s]+@[^@\s]+$') { throw (Get-MtDexpoRefusal -Reason 'WitnessNotFound') }
    $applicationId = [guid]::Empty
    if (-not [guid]::TryParse($ClientId, [ref] $applicationId)) { throw (Get-MtDexpoRefusal -Reason 'ApplicationNotReady') }

    $notes = [System.Collections.Generic.List[string]]::new()

    # The account: it exists, it is active, it belongs to this tenant.
    $user = @(Read-MtDexpoGraph -RelativeUri 'users' -Filter "userPrincipalName eq '$($name.Replace("'", "''"))'" -Select 'id', 'userPrincipalName', 'accountEnabled', 'userType', 'assignedPlans') | Select-Object -First 1
    if (-not $user -or -not $user.id) { throw (Get-MtDexpoRefusal -Reason 'WitnessNotFound') }
    if ($user.userType -ne 'Member' -or $user.userPrincipalName -match '#EXT#') { throw (Get-MtDexpoRefusal -Reason 'WitnessIsGuest') }
    if ($user.accountEnabled -ne $true) { throw (Get-MtDexpoRefusal -Reason 'WitnessNotFound') }

    # Not the account that runs the audit. It is compared by ID, because a user can sign in with another name.
    if ($Context.Account -and $Context.Account -eq $user.userPrincipalName) { throw (Get-MtDexpoRefusal -Reason 'WitnessIsAuditor') }
    # A session opened with an access token names its account, but not as delegated.
    if ($Context.AuthType -eq 'Delegated' -or $Context.Account) {
        $auditor = Read-MtDexpoGraph -RelativeUri 'me' -Select 'id'
        if ($auditor.id -eq $user.id) { throw (Get-MtDexpoRefusal -Reason 'WitnessIsAuditor') }
    }

    # The groups: they carry roles and application assignments, and they decide later which sites are left out.
    $groupFields = 'id', 'displayName', 'groupTypes', 'visibility', 'isAssignableToRole'
    $groups = @(Read-MtDexpoGraph -RelativeUri "users/$($user.id)/transitiveMemberOf/microsoft.graph.group" -Select $groupFields | Where-Object { $_.id })
    if ($groups.Count -eq 0) { $notes.Add('The witness is in no group: it does not look like a new hire, so the search may find less than an employee does.') }

    # No Entra role, active or eligible, held by the account or by a role-assignable group it is in.
    $roleHolders = @($user.id) + @($groups | Where-Object { $_.isAssignableToRole -eq $true } | ForEach-Object { $_.id })
    foreach ($holder in $roleHolders) {
        $active = @(Read-MtDexpoGraph -RelativeUri 'roleManagement/directory/roleAssignments' -Filter "principalId eq '$holder'" | Where-Object { $_.id })
        if ($active.Count -gt 0) { throw (Get-MtDexpoRefusal -Reason 'WitnessHasRole') }
    }
    $eligible = @()
    try {
        foreach ($holder in $roleHolders) {
            $eligible += @(Invoke-MtGraphRequest -RelativeUri 'roleManagement/directory/roleEligibilitySchedules' -Filter "principalId eq '$holder'" -DisableCache -ErrorAction Stop | Where-Object { $_.id })
        }
    } catch {
        Write-Verbose "The eligible roles of the witness were not read: $($_.Exception.Message)"
        $notes.Add("The Entra roles that the witness could activate were not read ($(Get-MtDexpoErrorCategory -ErrorRecord $_)). Possible causes: the tenant has no Microsoft Entra ID P2, or your account cannot read them.")
    }
    if ($eligible.Count -gt 0) { throw (Get-MtDexpoRefusal -Reason 'WitnessHasRole') }
    $groupEligibility = @()
    try {
        $groupEligibility = @(Invoke-MtGraphRequest -RelativeUri 'identityGovernance/privilegedAccess/group/eligibilitySchedules' -Filter "principalId eq '$($user.id)'" -DisableCache -ErrorAction Stop | Where-Object { $_.groupId })
    } catch {
        Write-Verbose "The groups the witness could activate were not read: $($_.Exception.Message)"
        $notes.Add("The groups whose membership or ownership the witness could activate were not read ($(Get-MtDexpoErrorCategory -ErrorRecord $_)). Possible causes: your session does not hold PrivilegedEligibilitySchedule.Read.AzureADGroup, which Maester does not ask for by default, or the tenant has no Microsoft Entra ID P2.")
    }
    foreach ($schedule in $groupEligibility) {
        $group = Read-MtDexpoGraph -RelativeUri "groups/$($schedule.groupId)" -Select 'id', 'isAssignableToRole'
        # An owner of such a group can add itself as a member: both count.
        if ($group.isAssignableToRole -eq $true) { throw (Get-MtDexpoRefusal -Reason $(if ([string]$schedule.accessId -eq 'owner') { 'WitnessCanOwnRoleGroup' } else { 'WitnessCanJoinRoleGroup' })) }
    }

    # A SharePoint plan that is in use.
    # Microsoft documents Warning as a grace period, still available for normal use.
    $plans = @($user.assignedPlans | Where-Object { $_.service -eq 'SharePoint' -and $_.capabilityStatus -in 'Enabled', 'Warning' })
    if ($plans.Count -eq 0) { throw (Get-MtDexpoRefusal -Reason 'WitnessHasNoLicense') }
    if (@($plans | Where-Object { $_.capabilityStatus -eq 'Enabled' }).Count -eq 0) { $notes.Add('The SharePoint license of the witness is in a grace period (Warning): Microsoft says that it works as usual until the subscription is suspended.') }

    # The dedicated application: present, active, and assigned when it asks for an assignment.
    $application = @(Read-MtDexpoGraph -RelativeUri 'servicePrincipals' -Filter "appId eq '$applicationId'" -Select 'id', 'accountEnabled', 'appRoleAssignmentRequired') | Select-Object -First 1
    if (-not $application -or -not $application.id -or $application.accountEnabled -ne $true) { throw (Get-MtDexpoRefusal -Reason 'ApplicationNotReady') }
    if ($application.appRoleAssignmentRequired -eq $true) {
        # An assignment to a group counts for its direct members only.
        $directGroups = @(Read-MtDexpoGraph -RelativeUri "users/$($user.id)/memberOf/microsoft.graph.group" -Select 'id' | ForEach-Object { $_.id })
        $assigned = @(Read-MtDexpoGraph -RelativeUri "servicePrincipals/$($application.id)/appRoleAssignedTo" | ForEach-Object { $_.principalId })
        if (-not ($assigned | Where-Object { $_ -eq $user.id -or $_ -in $directGroups })) { throw (Get-MtDexpoRefusal -Reason 'ApplicationNotReady') }
    }

    # The consent is already there, for this account alone: the sign-in must not have to ask for it. Every grant of the
    # application counts, for every API, before SharePoint is picked out: a consent for everyone lets any account of the
    # tenant use this application, and a consent for another account lets that account use it. The README sets up
    # neither.
    $sharePoint = @(Read-MtDexpoGraph -RelativeUri 'servicePrincipals' -Filter "appId eq '00000003-0000-0ff1-ce00-000000000000'" -Select 'id') | Select-Object -First 1
    if (-not $sharePoint -or -not $sharePoint.id) { throw (Get-MtDexpoRefusal -Reason 'ConsentMissing') }
    $everyGrant = @(Read-MtDexpoGraph -RelativeUri 'oauth2PermissionGrants' -Filter "clientId eq '$($application.id)'" | Where-Object { $_ })
    if (@($everyGrant | Where-Object { $_.consentType -eq 'AllPrincipals' }).Count -gt 0) { throw (Get-MtDexpoRefusal -Reason 'ConsentForEveryone') }
    if (@($everyGrant | Where-Object { [string]$_.principalId -ne [string]$user.id }).Count -gt 0) { throw (Get-MtDexpoRefusal -Reason 'ConsentForAnotherAccount') }
    $allGrants = @($everyGrant | Where-Object { $_.resourceId -eq $sharePoint.id })
    $grants = @($allGrants | Where-Object { $_.principalId -eq $user.id })
    $scopes = @($grants | ForEach-Object { ([string]$_.scope).Split(' ', [System.StringSplitOptions]::RemoveEmptyEntries) } | Select-Object -Unique)
    if ($scopes -notcontains 'Sites.Search.All') { throw (Get-MtDexpoRefusal -Reason 'ConsentMissing') }
    $extra = @($scopes | Where-Object { $_ -ne 'Sites.Search.All' })
    if ($extra.Count -gt 0) { $notes.Add("The application has more SharePoint rights than this pack needs: $($extra -join ', ').") }

    [pscustomobject]@{
        Id                = [string]$user.id
        UserPrincipalName = [string]$user.userPrincipalName
        Groups            = $groups
        License           = if (@($plans | Where-Object { $_.capabilityStatus -eq 'Enabled' }).Count -gt 0) { 'Enabled' } else { 'Warning' }
        Notes             = $notes.ToArray()
    }
}

function Read-MtDexpoGraph {
    <#
    .SYNOPSIS
    Reads Microsoft Graph past Maester's cache, and turns a read that fails into the refusal of the witness.
    #>
    [CmdletBinding()]
    param(
        # The Graph address, without its version.
        [Parameter(Mandatory)]
        [string] $RelativeUri,

        # The rows to read.
        [Parameter()]
        [string] $Filter,

        # The properties to read.
        [Parameter()]
        [string[]] $Select
    )

    # Microsoft Graph asks for $count, with ConsistencyLevel that Maester sends, when the address casts to a type.
    $query = if ($RelativeUri -match '/microsoft\.graph\.\w+$') { @{ '$count' = 'true' } } else { @{} }
    try {
        Invoke-MtGraphRequest -RelativeUri $RelativeUri -Filter $Filter -Select $Select -QueryParameters $query -DisableCache -ErrorAction Stop
    } catch {
        Write-Verbose "Reading $RelativeUri failed: $($_.Exception.Message)"
        throw (Get-MtDexpoRefusal -Reason 'CheckNotRead' -ErrorRecord $_)
    }
}
