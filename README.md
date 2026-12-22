# Copilot data exposure

A [Maester Pack](https://maester.dev/docs/packs) that reads what is already open inside a tenant before Microsoft 365
Copilot is deployed. Copilot uses content that the person asking the question can already access. Before deployment,
what can an ordinary employee find today? The main test signs in with a test account modeled on a new hire, called the
witness, and checks what Microsoft Search returns for that account, site by site, through the search REST API of
SharePoint. The other tests read the sites that are open to the whole company, large and public groups, sensitivity
labels, data loss prevention for Copilot, the audit log and the default sharing link.

The pack only reads data and makes no changes. Each result provides technical evidence of what the pack observed using
the connected accounts during the run. It is not an assessment, and it does not predict what Copilot answers. This pack is
not a Microsoft product.

**What it does not cover.** The sharing links themselves, the content of files, mail and conversations, agents and
connectors. For agents and connectors, see the [Copilot AI Governance pack](https://github.com/chadmcox/maester-ai-governance-pack) by Chad Cox, and for connectors, [Check Copilot connectors by hand](#check-copilot-connectors-by-hand).

**App registrations and service principals** are not covered either. Copilot [answers with the permissions of the person
using it](https://learn.microsoft.com/copilot/plan/microsoft-365-copilot-privacy), not with those of an application. The
checks that ship with Maester read the permissions of applications: [`MT.1050`](https://maester.dev/docs/tests/MT.1050)
and [`MT.1051`](https://maester.dev/docs/tests/MT.1051) for the paths to Global Administrator,
[`MT.1079`](https://maester.dev/docs/tests/MT.1079) for privileged permissions that nobody uses.

## Tests

| Test | What it reads | Connection |
| --- | --- | --- |
| `MP.DEXPO.1001` | What Microsoft Search returns to an ordinary employee, site by site, and why when SharePoint is connected | Microsoft Graph and `DEXPO.Witness`, with `DEXPO.SharePointAdmin` for the reasons |
| `MP.DEXPO.1002` | The sites that are open to the whole company, through a site group or directly, and those that a public Microsoft 365 group opens by default when their permissions were not read | Microsoft Graph and `DEXPO.SharePointAdmin` |
| `MP.DEXPO.1003` | Groups that include a large percentage of the tenant's active members and whether they allow guests | Microsoft Graph |
| `MP.DEXPO.1004` | Public Microsoft 365 groups, with the Maester check `CIS.M365.1.2.1` | Microsoft Graph |
| `MP.DEXPO.1005` | Sensitivity labels published for files, with `MT.1173`, and whether one label policy covers the whole company | Security & Compliance |
| `MP.DEXPO.1006` | Data loss prevention policy for Copilot, with `CIS.M365.3.2.3` | Security & Compliance |
| `MP.DEXPO.1007` | The unified audit log, with `CIS.M365.3.1.1` | Exchange Online |
| `MP.DEXPO.1008` | The link that is selected when somebody shares a file, with `CISA.MS.SHAREPOINT.2.1` | SharePoint Online through PnP.PowerShell and, when Graph is connected, either `DEXPO.SharePointAdmin` or `DEXPO.Witness` |

A full run requires Microsoft Graph. With -SkipGraphConnect, Maester skips the initial connection check. Tests that
require Graph are skipped if Graph is not connected. Each other connection is optional: a test whose connection is
missing is skipped, and the others run. Each of the last five runs a check that ships with Maester and reports its verdict: this pack does not
include a copy of that check. Three of them add a reading, so their verdict can differ from that of the check.
When `CIS.M365.1.2.1` passes, `MP.DEXPO.1004` counts the Microsoft 365 groups. It skips the test if there are none
and returns Investigate if the count fails or a group has no visibility.
`MP.DEXPO.1005` reads who gets the labels: when `MT.1173` passes but no policy is confirmed for the whole company, it ends
in Investigate. `MP.DEXPO.1008` reads the newer settings of the default link: when they point to another link than
`DefaultSharingLinkType`, or when that cannot be established, it ends in Investigate, without the conclusion of
`CISA.MS.SHAREPOINT.2.1`.

**The page "Exposed sites"**, in the pack menu, lists every site that the witness finds or that is open to the whole
company by its permissions or by default through a public group. It also lists sites with a share below site level,
an unresolved permission with View Items or a group whose visibility is unknown. `MP.DEXPO.1002` writes it, or `MP.DEXPO.1001` when SharePoint is not connected.
With SharePoint and without `MP.DEXPO.1002` in the run, the report has no such page. When available, it gives the reason,
Restricted Content Discovery, restricted access control, information barriers mode, signals, owner, label and last change.
Maester leaves it out of a report made with `-RedactUserIdentity`.

### Tests in progress

Three checks are missing here because they belong in Maester itself, so that every tenant can use them. They are
proposed to Maester one at a time. Once a check ships with Maester, this pack can run it and report its result, as it
does for the last five tests.

| Check | What it would read | Where it stands |
| --- | --- | --- |
| "Everyone" in the people picker | Whether SharePoint offers "Everyone", guests included, when somebody shares | [Issue #3005](https://github.com/maester365/maester/issues/3005) |
| Microsoft 365 groups without an active owner | The groups that nobody can look after: no owner, or only disabled accounts | Issue to come |
| Default or mandatory sensitivity label | Whether a label policy gives new documents and emails a label without relying on the user | Issue to come |

## Install

```powershell
Install-MtPack julien-ly/maester-pack-dexpo
```

Maester shows what the pack can reach, its Medium rating and the finding behind that rating, then asks for your
approval: see [why Maester rates this pack Medium](#why-maester-rates-this-pack-medium).

Maester holds a new release back for 72 hours by default. It counts them from the publish date when the release is
immutable on GitHub, and otherwise from the first time your computer sees the commit of the release, so a moved tag
starts the count again. Until then, `Install-MtPack` installs the newest release that is
at least 72 hours old and names the newer one: `-Version <tag> -IncludeRecent` installs that one, and in a console you
confirm it by typing the pack code, `DEXPO`. When no release is 72 hours old yet, it offers the newest and asks for the
code too.

The pack needs Maester 3.0 or later, on PowerShell 7.4 or later. Before your first run, follow the next three sections
to choose the witness and set up its application and the SharePoint account.

## Choose the witness

The witness is the account used to run the searches. Create a test account that looks like a new hire: the same license
and the same dynamic groups as everyone, no Entra role, and no team that it was added to manually.

- **Avoid a real employee.** The report names the account, and a person who has been there for years finds what was
  shared with them by name.
- **A witness only represents the groups it belongs to.** An employee of another department can find something else.
- **The pack refuses** a guest, the account that runs the audit, an account that holds an Entra role or is eligible for
  one, and an account without a SharePoint license. Two reads only add a note when they fail, and the witness is then
  not refused on them: the roles it is eligible for directly, which can take Microsoft Entra ID P2, and the groups whose
  membership or ownership it can activate, which take `PrivilegedEligibilitySchedule.Read.AzureADGroup`, a permission
  that Maester does not ask for by default. What could not be checked is said at the connection and in the result of
  `MP.DEXPO.1001`.
- **A careful rule on groups that can hold a role.** Eligibility for a group whose `isAssignableToRole` is true refuses
  the witness, whether or not the group holds a role today, because such a group can receive one at any time.

## Prepare the application

The witness signs in through an application created specifically for the audit, with one delegated permission:
`Sites.Search.All` of SharePoint Online. Microsoft describes it as running search queries and reading basic site
information on behalf of the signed-in user. It is consented for the witness alone, then the application is deleted.

Creating it takes at least the Cloud Application Administrator role. These commands use the Microsoft Graph module that
Maester already needs. Run these commands in a separate PowerShell session: `-ContextScope Process` keeps their sign-in
in this console only.

First note the delegated permission grant of Microsoft Graph Command Line Tools for your account, on Microsoft Graph:
its ID and its exact scope, to restore it after the audit. The creation below adds its permissions to this grant only. It
is read with the permissions that Maester already uses, `Directory.Read.All` among them: this sign-in asks for nothing
new when Maester already ran with your account.

```powershell
Connect-MgGraph -TenantId '<tenant ID>' -ContextScope Process
$tools = (Invoke-MgGraphRequest -Uri "v1.0/servicePrincipals?`$filter=appId eq '14d82eec-204b-4c2f-b7e8-296a70dab67e'").value[0]
$graph = (Invoke-MgGraphRequest -Uri "v1.0/servicePrincipals?`$filter=appId eq '00000003-0000-0000-c000-000000000000'").value[0]
$me = Invoke-MgGraphRequest -Uri 'v1.0/me?$select=id'
$before = @((Invoke-MgGraphRequest -Uri "v1.0/oauth2PermissionGrants?`$filter=clientId eq '$($tools.id)' and principalId eq '$($me.id)' and resourceId eq '$($graph.id)'").value | Where-Object { $_.consentType -eq 'Principal' })
if ($before.Count -gt 1) { throw 'More than one grant of your account was found: note nothing, and check them first.' }
"Grant: $(if ($before) { $before[0].id } else { 'none' })"
"Scope: $(if ($before) { $before[0].scope })"
Disconnect-MgGraph
```

Keep both lines. A consent given for everyone, with **Consent on behalf of your organization**, is another grant, for
all principals: it is not read here, and the audit does not change it.

Then create the application. Nothing is created when the witness, SharePoint Online or its permission is not found:

```powershell
Connect-MgGraph -TenantId '<tenant ID>' -ContextScope Process -Scopes 'Application.ReadWrite.All', 'DelegatedPermissionGrant.ReadWrite.All', 'User.ReadBasic.All'
$witness = Invoke-MgGraphRequest -Uri 'v1.0/users/new.hire@contoso.com?$select=id'
$sharePoint = @((Invoke-MgGraphRequest -Uri "v1.0/servicePrincipals?`$filter=appId eq '00000003-0000-0ff1-ce00-000000000000'").value)
$permission = @($sharePoint.oauth2PermissionScopes | Where-Object { $_.value -eq 'Sites.Search.All' -and $_.isEnabled })
if (-not $witness.id -or $sharePoint.Count -ne 1 -or $permission.Count -ne 1) { throw 'The witness, SharePoint Online or Sites.Search.All was not found: nothing was created.' }
$sharePoint = $sharePoint[0]; $permission = $permission[0]

# The application: this tenant only, no secret, no certificate.
$application = Invoke-MgGraphRequest -Method POST -Uri 'v1.0/applications' -Body (@{
        displayName            = 'Copilot data exposure witness'
        signInAudience         = 'AzureADMyOrg'
        publicClient           = @{ redirectUris = @('http://localhost') }
        requiredResourceAccess = @(@{ resourceAppId = $sharePoint.appId; resourceAccess = @(@{ id = $permission.id; type = 'Scope' }) })
    } | ConvertTo-Json -Depth 5)

# Its enterprise application. Microsoft Graph does not create it with the application.
$enterprise = Invoke-MgGraphRequest -Method POST -Uri 'v1.0/servicePrincipals' -Body (@{ appId = $application.appId } | ConvertTo-Json)

# The consent, for the witness alone.
Invoke-MgGraphRequest -Method POST -Uri 'v1.0/oauth2PermissionGrants' -Body (@{
        clientId = $enterprise.id; consentType = 'Principal'; principalId = $witness.id; resourceId = $sharePoint.id; scope = 'Sites.Search.All'
    } | ConvertTo-Json)
# Keep these values: the removal checks them before it deletes anything.
[pscustomobject]@{ TenantId = (Get-MgContext).TenantId; AppId = $application.appId; ApplicationObjectId = $application.id; EnterpriseObjectId = $enterprise.id } | Format-List
Disconnect-MgGraph
```

`AppId` is the client ID of the witness.

`Connect-MgGraph` asks for strong permissions here, and Microsoft Entra ID keeps them for the application it signs in
with, Microsoft Graph Command Line Tools. If the consent page shows **Consent on behalf of your organization**, leave it
unchecked: it would grant these permissions to that application for every user of the tenant, not for your account alone
([Microsoft describes this
choice](https://learn.microsoft.com/security/zero-trust/develop/permissions-require-admin-consent#improving-the-permissions-and-consent-experience)).
If your account did not have them before, remove them after the audit, as [Remove the
application](#remove-the-application) shows. See also [Grant consent on behalf of a single
user](https://learn.microsoft.com/entra/identity/enterprise-apps/grant-consent-single-user).

## Prepare the SharePoint account

`DEXPO.SharePointAdmin` uses Microsoft's SharePoint Online PowerShell module with an account that you choose in the
browser. It adds no application and no consent to the tenant.

- Install the module yourself: `Install-Module Microsoft.Online.SharePoint.PowerShell -Scope CurrentUser`. The pack
  loads the module only when you specify `DEXPO.SharePointAdmin`. Maester does not install, pin or check it. The pack
  reads its session in this console: do not load it with `-UseWindowsPowerShell`, which runs it in another process. It
  was tried with version 16.0.27424.12000.
- **Give the account the Global Reader role.** On one lab tenant, on December 17, 2026, it was enough to sign in, list
  the sites and read their details, not their permissions. That was observed on one tenant: the page of
  [`Get-SPOSite`](https://learn.microsoft.com/powershell/module/microsoft.online.sharepoint.powershell/get-sposite) asks for a SharePoint Online administrator who is also an administrator of
  the site collection. Microsoft says that this role [has read access to the SharePoint Online PowerShell
  commands](https://learn.microsoft.com/entra/identity/role-based-access-control/permissions-reference#global-reader),
  but the page of
  [`Connect-SPOService`](https://learn.microsoft.com/powershell/module/microsoft.online.sharepoint.powershell/connect-sposervice)
  asks for a **SharePoint Administrator**, and so do the [permissions of its own Zero Trust Assessment
  tool](https://learn.microsoft.com/security/zero-trust/assessment/permissions) for the SharePoint commands that this
  tool runs. Use that role if your tenant refuses Global Reader.
- **Neither role administers the sites.** SharePoint still refuses the permissions of every site that the account does not
  administer: Microsoft [asks for an administrator of the site
  too](https://learn.microsoft.com/powershell/module/microsoft.online.sharepoint.powershell/get-spositegroup).
  These sites are counted as not read: see [Why most sites stay unread](#why-most-sites-stay-unread).
- `PnP.PowerShell` can no longer load once this module is loaded in the session. Connect all the services in one
  `Connect-Maester` command: Maester loads its own modules first.

**`MP.DEXPO.1008` uses another connection**, the one that Maester has for SharePoint Online, through `PnP.PowerShell`.
It requires an application registered in the tenant, which [Maester's
guide](https://maester.dev/docs/connect-maester#connect-to-sharepoint-online-optional) gives a delegated permission of
full control. When Microsoft Graph is connected, also connect `DEXPO.SharePointAdmin` or `DEXPO.Witness` so the pack
can verify that the PnP connection is for the same tenant. Otherwise the test is skipped.

- **If your tenant already has this application**, use the second command of [Run](#run).
- **If not, do not register one for this test alone.** Read the setting manually: in the SharePoint admin center, open
  **Policies**, **Sharing**, then look for **File and folder links**. Microsoft [describes it
  here](https://learn.microsoft.com/sharepoint/turn-external-sharing-on-or-off#more-external-sharing-settings). With
  **Only people in your organization**, a new share becomes a link for the whole organization. The pack skips the test.

## Run

```powershell
Connect-Maester -Service Graph, ExchangeOnline, SecurityCompliance, DEXPO.SharePointAdmin, DEXPO.Witness -ServiceSetting @{
    'DEXPO.SharePointAdmin' = @{ AdminUrl = 'https://contoso-admin.sharepoint.com' }
    'DEXPO.Witness'         = @{ UserPrincipalName = 'new.hire@contoso.com'; ClientId = '<application ID>' }
}
Invoke-Maester -Pack DEXPO -SkipBuiltIn
Disconnect-Maester
```

To run `MP.DEXPO.1008` too, only the first line changes. `-SharePointClientId` is the application that Maester uses for
SharePoint Online, not the witness's application:

```powershell
Connect-Maester -Service Graph, ExchangeOnline, SecurityCompliance, SharePointOnline, DEXPO.SharePointAdmin, DEXPO.Witness -SharePointClientId '<client ID>' -SharePointAdminUrl 'https://contoso-admin.sharepoint.com' -ServiceSetting @{
```

Use a new console: `PnP.PowerShell` has to load before the SharePoint Online module of Microsoft.

1. Maester connects Exchange Online, Security & Compliance, then Microsoft Graph, with your account. Use the same tenant.
   SharePoint Online comes next when you add it, then the connectors of the pack.
2. Your default browser opens the SharePoint Online sign-in page. Choose the account that you prepared for it. The pack
   checks that it is in the same tenant as Microsoft Graph. If this PowerShell session is already connected to the same
   SharePoint Online address, the pack reuses that connection and leaves it open afterward.
3. With Microsoft Graph, the pack checks the witness, the application and its consent. Any check that fails, or that
   cannot be read, stops there: no sign-in starts. Two reads only add a note when they fail, shown at the connection and
   in the result of `MP.DEXPO.1001`: the roles and the groups that the witness could activate.
4. Your default browser opens the sign-in page for the witness. Copy the address into a private window so that your own
   session is not used, then sign in. The witness always has to sign in again: no open session is reused. The expected
   sign-in asks for no new consent; cancel any consent request you did not expect: the account is not the witness, or
   its consent is missing.
5. The pack checks that the account that signed in is the witness.

In the table that `Connect-Maester` shows, the two connections of the pack are named "SharePoint Online administration"
and "Copilot data exposure witness". The first is not the "SharePoint Online" of Maester.

- **Without `DEXPO.SharePointAdmin`**, add `SharePointUrl = 'https://contoso.sharepoint.com'` to the settings of the
  witness. The pack reads this address from Microsoft Graph when your session holds `Sites.Read.All`, which Maester does
  not ask for by default, and otherwise from `AdminUrl`, when `DEXPO.SharePointAdmin` comes first and its session is
  checked. It never guesses it.
- **The pack reads 200 sites at most by default**, about 2 minutes at the speed observed in a small lab, and asks
  SharePoint for 2000 at most, the refused ones included: see [The two limits on sites](#the-two-limits-on-sites). The
  order of the reads is not the order of the tables:
  - **Order of reading, `MP.DEXPO.1002`.** The sites that your account administers for sure come first: those whose
    Microsoft 365 group it owns, and those that it is the primary admin of. The site of a private or shared channel
    never counts among them. Then come the sites that the witness finds, then those that changed last.
  - **Order of reading, `MP.DEXPO.1001`.** When it runs first, it reads the sites that the witness finds, by number of
    documents, then by address, and keeps a place in both limits for each site that your account administers for sure.
  - **Order of the tables.** `MP.DEXPO.1001` shows the sites with the most signals first. `MP.DEXPO.1002` shows the
    sites that were read and are open, then those of public groups that the witness confirms, then those not
    confirmed, then sites with a share below site level or an unresolved permission, then sites with unknown group
    visibility. Within each set, the sites with the most signals come first.
  - **The details of a site** (its owner, label, Restricted Content Discovery, restricted access control and information
    barriers mode) take a read of their own. A site whose
    permissions were read always gets one, and so does a site that the witness finds. Of the other sites, at most
    `Dexpo.MaximumSites` get one in a run; the rest show only what the list of sites says.
- **The first attempt to connect to Security & Compliance may fail with "Operation did not start in the allotted
  time".** Maester then retries on its own, using the Exchange Online account. Let it run, and choose the same account
  if a window prompts you. On a lab tenant, the first attempt expired in both runs that signed in this way, and the
  second one worked. What counts is the table of connections that Maester shows at the end.
- **A refused witness does not stop anything else.** Maester shows the reason in its table of connections and skips the
  test. For a failed sign-in, `Connect-Maester -Verbose` shows more.
- **Conditional Access that requires a managed device** does not see the device in a private window. Use a browser
  profile kept for the witness, on a managed device.
- **Microsoft 365 for government and the cloud operated by 21Vianet** are not supported.

## Remove the application

Delete the application after the audit, then delete it permanently. Its consent is removed along with its enterprise
application, which Microsoft keeps for 30 days among the deleted items when only the application is deleted for good
([Permanently delete an
application](https://learn.microsoft.com/entra/identity-platform/howto-restore-app#permanently-delete-an-application)):
the last line deletes it for good too. A permanent deletion cannot be undone: the commands compare the application with
the four values kept at its creation, and stop at the first error.

```powershell
$ErrorActionPreference = 'Stop'
$kept = [pscustomobject]@{ TenantId = '<tenant ID>'; AppId = '<application ID>'; ApplicationObjectId = '<application object ID>'; EnterpriseObjectId = '<enterprise application object ID>' }
Connect-MgGraph -TenantId $kept.TenantId -ContextScope Process -Scopes 'Application.ReadWrite.All'
if ((Get-MgContext).TenantId -ne $kept.TenantId) { throw 'Microsoft Graph is connected to another tenant: nothing was deleted.' }
$application = @((Invoke-MgGraphRequest -Uri "v1.0/applications?`$filter=appId eq '$($kept.AppId)'").value)
$enterprise = @((Invoke-MgGraphRequest -Uri "v1.0/servicePrincipals?`$filter=appId eq '$($kept.AppId)'").value)
if ($application.Count -ne 1 -or $enterprise.Count -ne 1 -or $application[0].id -ne $kept.ApplicationObjectId -or $enterprise[0].id -ne $kept.EnterpriseObjectId -or $application[0].displayName -ne 'Copilot data exposure witness') { throw 'This is not the application created for the witness: nothing was deleted.' }
Invoke-MgGraphRequest -Method DELETE -Uri "v1.0/applications/$($kept.ApplicationObjectId)"
Invoke-MgGraphRequest -Method DELETE -Uri "v1.0/directory/deletedItems/$($kept.ApplicationObjectId)"
Invoke-MgGraphRequest -Method DELETE -Uri "v1.0/directory/deletedItems/$($kept.EnterpriseObjectId)"
Disconnect-MgGraph
```

**The permissions of your account.** Put the grant back exactly as you noted it before the audit, as [Microsoft
shows](https://learn.microsoft.com/graph/permissions-grant-via-msgraph?pivots=grant-delegated-permissions#step-3-revoke-delegated-permissions-granted-to-a-service-principal-on-behalf-of-a-user-optional).
Write the two lines that you noted in `$noted` and `$scope`. The commands stop, and change nothing, when the grant is not
the one you noted, or when it changed in another way than the permissions of the creation and those of the sign-in. A
`PATCH` replaces the whole scope ([Update
oAuth2PermissionGrant](https://learn.microsoft.com/graph/api/oauth2permissiongrant-update)): check the difference that
they show first. Without a grant before the audit, the grant was made by the creation, and it is deleted.

```powershell
$ErrorActionPreference = 'Stop'
$noted = '<grant ID noted before the audit, or none>'
$scope = '<scope noted before the audit>'
Connect-MgGraph -TenantId '<tenant ID>' -ContextScope Process -Scopes 'Application.ReadWrite.All', 'DelegatedPermissionGrant.ReadWrite.All', 'User.ReadBasic.All'
$tools = (Invoke-MgGraphRequest -Uri "v1.0/servicePrincipals?`$filter=appId eq '14d82eec-204b-4c2f-b7e8-296a70dab67e'").value[0]
$graph = (Invoke-MgGraphRequest -Uri "v1.0/servicePrincipals?`$filter=appId eq '00000003-0000-0000-c000-000000000000'").value[0]
$me = Invoke-MgGraphRequest -Uri 'v1.0/me?$select=id'
$grant = @((Invoke-MgGraphRequest -Uri "v1.0/oauth2PermissionGrants?`$filter=clientId eq '$($tools.id)' and principalId eq '$($me.id)' and resourceId eq '$($graph.id)'").value | Where-Object { $_.consentType -eq 'Principal' })
if ($grant.Count -ne 1) { throw 'No single grant of your account was found: nothing was changed.' }
$grant = $grant[0]
# What the creation and its sign-in add. Anything else is a change that the audit does not explain.
$explained = 'Application.ReadWrite.All', 'DelegatedPermissionGrant.ReadWrite.All', 'User.ReadBasic.All', 'openid', 'profile', 'offline_access', 'email'
$now = @(([string]$grant.scope).Split(' ', [System.StringSplitOptions]::RemoveEmptyEntries))
$was = @($scope.Split(' ', [System.StringSplitOptions]::RemoveEmptyEntries))
if ($noted -ne 'none' -and $grant.id -ne $noted) { throw 'The grant is not the one noted before the audit: nothing was changed.' }
$missing = @($was | Where-Object { $_ -notin $now }); $other = @($now | Where-Object { $_ -notin $was -and $_ -notin $explained })
if ($missing.Count -or $other.Count) { throw "The grant changed in another way than the audit ($(@($missing + $other) -join ' ')): nothing was changed." }
"Removed: $(@($now | Where-Object { $_ -notin $was }) -join ' ')"
if ($noted -eq 'none') { Invoke-MgGraphRequest -Method DELETE -Uri "v1.0/oauth2PermissionGrants/$($grant.id)" }
else { Invoke-MgGraphRequest -Method PATCH -Uri "v1.0/oauth2PermissionGrants/$($grant.id)" -Body (@{ scope = $scope } | ConvertTo-Json) }
Disconnect-MgGraph
```

Close the private window, and disable or delete the test account if nothing else uses it.

## Settings

| Setting | What it holds | Default | Range |
| --- | --- | --- | --- |
| `Dexpo.WholeCompanyPercent` | The share of the active members, in percent, from which a group is reported as large | 50 | 1 to 100 |
| `Dexpo.MaximumSites` | How many sites have their permissions read through SharePoint Online in one run. A refused site does not count | 200 | 1 to 10000 |
| `Dexpo.MaximumSiteAttempts` | How many sites SharePoint is asked for their permissions in one run, the refused ones included | 2000 | 1 to 100000 |
| `Dexpo.StaleDays` | The number of days without a change before a site is considered stale | 180 | 1 to 3650 |

A value outside its range is not brought back into it: Maester ends each test that reads the setting in Error, as an
invalid configuration.

The share compares the active members of the group with the active members of the tenant. Disabled accounts and guests
are not counted on either side.

The site of a private Microsoft 365 group with assigned membership that the witness was added to is left out of the
result, unless that group reaches `Dexpo.WholeCompanyPercent`. Declare your own values in the `GlobalSettings` of
`maester-config.json`.

### The two limits on sites

`MP.DEXPO.1002` says in its result which limit was reached, and how many sites it left out.

- **A refusal is fast, but this was measured on eight sites only**: 67 to 178 milliseconds each, on one small tenant, on
  December 17, 2026. At that speed, 2000 refusals would take between two and six minutes. Nothing shows that a
  large tenant answers as fast.
- **SharePoint limits the number of requests.** Microsoft
  [documents](https://learn.microsoft.com/sharepoint/dev/general-development/how-to-avoid-getting-throttled-or-blocked-in-sharepoint-online)
  3,000 requests in 5 minutes for one user, all applications together, and says that it can change this. For the
  permissions alone, and as an estimate, a refused site takes one request and a site that is read up to three. The
  default of 2000 attempts was chosen with that in mind. The two limits count the reads of permissions only: each site
  that a result lists takes one more read, for its owner, label and Restricted Content Discovery, and the list of sites
  and the tenant settings take a few more.
- **When SharePoint asks to slow down** (429 or 503), the pack waits for as long as SharePoint says, four tries for one
  read and ten minutes of waits in all for one run, the search of the witness included. A wait that would go beyond
  stops the asking, and the result says so. The run itself can last longer than ten minutes. This was tried with the
  SharePoint Online module and made-up answers, never on a live tenant.

**Groups that are public on purpose** go to the `ApprovedGroups` parameter of the Maester check `CIS.M365.1.2.1`, in
`TestSettings`: the page of `MP.DEXPO.1004` shows how. `ApprovedGroups` needs Maester 3.1.0 or later. On 3.0.0, do not
declare `ApprovedGroups`: Maester rejects a parameter that the check does not have, and the test ends in Error. Without
it, the test fails on every public group.

## Read the results

### In general

- **A site in the list is not a problem in itself.** Its owner decides who should see it. This is why the result is
  Investigate, not Failed.
- **"No active owner"** means that every owner of the Microsoft 365 group of the site is a disabled account. The admin
  centers still show an owner, but nobody can sign in to look after the site.
- **Tests in one run share their readings.** If the threshold changes, the pack uses the same group sizes and site
  permissions to decide which groups qualify. If the witness session expires, the pack tries to renew it. If that
  fails, the site permissions already read remain available and `MP.DEXPO.1003` cannot pass.
- **When run separately**, a test that starts a fresh set of reads clears the relevant Maester cache. A different test
  that reuses recent readings in the same session says so in the result.

### `MP.DEXPO.1001`

- **The counts are approximate.** They say what Microsoft Search returns to this account, not what Copilot
  answers.
- **The figures are those the search index returns at the time of the query.** A recent change may not be in them yet.
- **An empty search is not, in itself, a good result.** When nothing comes back, the result is Investigate.
  The test checks the current SharePoint plan again. Also check Restricted SharePoint Search and the index.
  A new hire may have no OneDrive. A missing count does not establish that the search found nothing.
- If the groups of the witness could not be read again and its sign-in list excluded a private group site, the test
  returns Investigate. If that list excluded no site, the result notes the fallback.
- **Missing search results do not prove that no content is exposed.** The page of the test lists what stays out of search.
- **"Not explained" is a lead, not a mistake.** The permissions of the site were read, and no wide group has a right. A
  smaller group that the witness is in often explains it.
- **When Restricted SharePoint Search is on, `MP.DEXPO.1001` says so and never passes.** It passes only when SharePoint
  says that this mode is off: without `DEXPO.SharePointAdmin`, or with another answer, an empty result asks for a review.
  Microsoft says that this mode limits organization-wide search and Copilot. Whether the search API that the pack calls
  applies it is not documented. It hides what is open underneath: `MP.DEXPO.1002` shows what the permissions open.
  Microsoft is retiring it, and it has not been possible to turn it on since July 31, 2026.

### `MP.DEXPO.1002`

- **"Shared below the site level" is not an open site.** The whole company has Limited Access on the site, which
  SharePoint gives by itself when a file, a folder or a list is shared. The site is listed, and not counted as open.
  On classic publishing sites, check the site group first. Keep Everyone in Style Resource Readers when SharePoint
  uses it to give readers access to the site's style resources.
  Another right that does not show the items of the site is not listed: `MP.DEXPO.1001` gives it as the reason, "A right
  that doesn't show the items of the site", and says nothing of what is shared.
- **`MP.DEXPO.1002` starts with the sites whose permissions were not read**, when there are any, and explains why.
  "No open site found" covers only sites that were read. "Open status unknown" means a permission includes View Items
  but the pack could not identify its holder or measure a group. An object missing from the directory is listed separately.
- **"Not confirmed" means deduced, not read.** The permissions of the site were not read, and its Microsoft 365 group is
  public. Microsoft
  [documents](https://learn.microsoft.com/sharepoint/default-sharepoint-groups#special-sharepoint-groups) that, on a
  team site connected to a public Microsoft 365 group, "Everyone except external users" has the Edit level by default.
  When it runs, `MP.DEXPO.1004` reports the same group. Check the site with its owner. A group returned without
  visibility is listed separately when site permissions are unavailable. It is not counted as public.
- **"SharePoint search returned content from it to the witness" is an observation, not a proof of access.** The witness
  is neither a member nor an owner of the group. The permissions of the site and the access to its files were not
  checked: with information barriers, Microsoft says that a result can show while the file stays refused ([Information
  barriers in SharePoint](https://learn.microsoft.com/purview/information-barriers-sharepoint#search)). The members and
  the owners of the group are read during the run: when they cannot be read, the site stays not confirmed.
- **`MP.DEXPO.1002` passes when no site is open by its permissions and every site was read**, provided that no
  unresolved entry includes View Items. A share below the site level or an unidentified entry without View Items
  does not prevent a pass. The result gives the site counts. The test does not read sharing links, subsites with
  their own permissions, or OneDrive.
- **The RCD column of `MP.DEXPO.1002`** says On when Restricted Content Discovery is on for the site. The site stays open:
  Microsoft says that organization-wide search and Copilot leave it out, but not a search started from the site, nor a
  document already open. This can explain an open site that a complete search did not return. An empty RCD cell means
  not turned on, or not returned by SharePoint.
- **Restricted access control (RAC) and information barriers** can still restrict access. The test reports both from the
  same site details as RCD. An unavailable setting reads "Not read". "Not set" means SharePoint returned an empty
  string for the information barriers mode. When details cannot be read, an empty list of signals is also marked
  "Not read". These settings do not change the verdict on permissions.
- **Names decide nothing.** A site is open when the right of the whole company includes View Items. The name of the
  right, in the language of the site, and its type are only shown.

### Other tests

- **`MP.DEXPO.1003`** measures active members and counts active guests separately. A rule can allow guests even when
  their current number is unknown. "Met in a site" covers only the permissions read during this run.
- **`MP.DEXPO.1005` passes only when one label policy covers the whole company.** Otherwise the result is Investigate,
  with the number of accounts and groups, exceptions, adaptive scopes and administrative units of each policy.
- **A pass of `MP.DEXPO.1006` does not show that files are protected.** It passes with any enforced rule that has a
  condition on sensitive information and an action that restricts Copilot.
  Only a rule on sensitivity labels excludes files from processing, for supported items, and a citation may still
  appear; a rule on sensitive information types checks the text of the prompt.
- **`MP.DEXPO.1008` reads a setting, not the links.** A site or a label can have a default link of its own, and people
  can pick another link among those that the sharing settings allow. The Maester check reads `DefaultSharingLinkType`.
  The test also shows `CoreDefaultShareLinkScope` and `OneDriveDefaultShareLinkScope`, which Microsoft says replace it,
  and ends in Investigate when they point to another link or the comparison is inconclusive. This includes
  `DefaultSharingLinkType` set to `None`. When a scope is `Uninitialized` and the link to existing access is off,
  the pack assumes the older setting applies to that service.

### Owners and affected objects

- **Owners are shown by their account**, such as `jane@contoso.com`, and never by their display name, so that Maester can
  replace them safely in a report made with `-RedactUserIdentity`.
- **The page "Affected objects" of Maester lists the owners of the sites, not the sites.** An owner is there so that
  Maester can replace the account in such a report, not because something is wrong with it. The sites are missing
  because Maester 3.0 has no type of object for a SharePoint site: look for them in the results of `MP.DEXPO.1001` and
  `MP.DEXPO.1002`.

## Limits

### Why most sites stay unread

SharePoint returns the permissions of a site only to an account that administers that site. SharePoint Administrators
and Global Administrators [do not administer every
site](https://learn.microsoft.com/sharepoint/sharepoint-admin-role#site-management). Neither does a Global Reader: on
the lab tenant, SharePoint refused all eight sites. In a company, expect most sites to stay unread: `MP.DEXPO.1002`
starts with how many, and why.

**What it would take to read them**: an account that already administers each of these sites, or an application with full
control of them all. The pack adds no account to a site. That would change the site, and open its content to the account.

**What covers a part of them, without changing a site:**

| Source | What it says about a site that you do not administer | What it takes |
| --- | --- | --- |
| `MP.DEXPO.1002`, through the group | Open by default, when its Microsoft 365 group is public. Deduced, as [Microsoft opens such a site](https://learn.microsoft.com/sharepoint/default-sharepoint-groups#special-sharepoint-groups) to everyone except external users. Not confirmed: its permissions were not read, and [restricted access control](https://learn.microsoft.com/sharepoint/restricted-access-control) can limit the site to its group | Nothing more |
| `MP.DEXPO.1001` | What the witness finds in it, whatever opened it | The witness |
| [Site permissions report](https://learn.microsoft.com/sharepoint/data-access-governance-site-permissions-report) of Microsoft | How many permissions "Everyone except external users" and "Everyone" have in it. It covers the whole tenant, except sites locked with no access and archived sites | [SharePoint Advanced Management](https://learn.microsoft.com/sharepoint/sharepoint-advanced-management-prerequisites). Microsoft says that the first report takes up to five days |
| SharePoint admin center, manually | Its admins, owners, members and visitors: select the site, then [**Membership**](https://learn.microsoft.com/sharepoint/manage-sites-in-new-admin-center#view-site-details) | One site at a time |
| An application with a certificate | Its permissions, for every site of the tenant. Not tried | **Full control of every site**: see [Reading every site with an application](#reading-every-site-with-an-application) |

**What remains invisible without Microsoft's report or such an application**: a site that you do not administer, that is
open in another way than through a public Microsoft 365 group, and that the witness does not find.

### Reading every site with an application

SharePoint administration can also be called without a user, by an application registered in Microsoft Entra ID that
signs in with a certificate. **The pack does not use such an application**: `DEXPO.SharePointAdmin` signs in with an
account. You would read the permissions with a script of your own. This option was not tried.

**The price is `Sites.FullControl.All`.** To call the SharePoint admin APIs without a user, Microsoft [requires this
application
permission](https://learn.microsoft.com/sharepoint/dev/sp-add-ins/sharepoint-admin-apis-authentication-and-authorization#application-access-without-a-user)
on SharePoint, with the consent of an administrator. Whether `Sites.Read.All` is enough to read the permissions of a
site is not documented, and it was not tried. `Sites.Selected` opens [no site until a permission was granted on
it](https://learn.microsoft.com/sharepoint/dev/sp-add-ins-modernize/understanding-rsc-for-msgraph-and-sharepoint-online#granting-permissions-to-a-specific-site-collection),
so each site would have to be changed first.

**What it means.** Whoever holds the private key of the certificate can read, change and delete everything in every
site, with no multifactor authentication and no user name behind the action. Microsoft [recommends access on behalf of a
user](https://learn.microsoft.com/sharepoint/dev/sp-add-ins/sharepoint-admin-apis-authentication-and-authorization#application-access-without-a-user)
instead.

Choose it only if your company accepts that price:

1. Register an application for the audit alone. Microsoft [shows
   how](https://learn.microsoft.com/sharepoint/dev/solution-guidance/security-apponly-azuread).
2. Keep the private key on the computer that runs the audit, marked as not exportable.
3. Delete the application right after, then delete it for good, and delete the certificate.

### A tenant with several geographies

Not tried. On a tenant with Microsoft 365 Multi-Geo, Microsoft documents that a search application gets results from the
other geographies only when it asks for them ([Configure Search for Microsoft 365
Multi-Geo](https://learn.microsoft.com/microsoft-365/data-residency/configure-search-for-multi-geo#get-custom-search-applications-to-show-results-from-all-or-some-geo-locations)),
and that the sites are listed geography by geography ([Work with sites in a Multi-Geo
environment](https://learn.microsoft.com/sharepoint/dev/solution-guidance/multigeo-sites)). The pack asks for neither:
`MP.DEXPO.1001` and `MP.DEXPO.1002` cover the geography of the SharePoint address that they use, and "every site" means
every site of that geography.

### Groups that the pack does not recognize

Not seen on a tenant. An item can be shared with an "All Users (x)" claim group, which Microsoft describes as open to
the organization members who signed in with that method ([Set-SPOTenant,
ShowAllUsersClaim](https://learn.microsoft.com/powershell/module/microsoft.online.sharepoint.powershell/set-spotenant)).
Microsoft does not give the form of its login, so the pack does not recognize it, and does not count such a site as
open. "Unresolved permission" is the reason that `MP.DEXPO.1001` writes for such a site when the witness finds it, and
`MP.DEXPO.1002` counts such sites even when the right lacks View Items. If the holder is a known group whose size
could not be read, the result says so. One of these claim groups is known: Microsoft describes "All Users (authenticated)" as the same as Everyone
([Set-SPOTenant](https://learn.microsoft.com/powershell/module/microsoft.online.sharepoint.powershell/set-spotenant)).

## Check Copilot connectors by hand

A Copilot connector brings content from outside Microsoft 365. Each connection says who can find that content, and
Microsoft Graph does not return this setting, so no test of the pack reads it.

1. In the Microsoft 365 admin center, open **Copilot**, **Connectors**, then **Your Connections**.
2. Select each connection and read **Permissions**. With **Visible to everyone**, the whole company can find everything
   that the connection brings. With **Only people with access to this data source**, the access rights of the source
   apply.
3. To change this setting, delete the connection and create it again with **Custom setup**. Microsoft [does not support
   changing it later](https://learn.microsoft.com/microsoft-365/copilot/connectors/manage-access-permissions).

**The network share trap.** The File Share connector can follow the access rights of the share (Share ACLs) or those of
the files (NTFS ACLs). On a share, Windows gives Read to **Everyone** by default, so with Share ACLs
[everyone can find every file](https://learn.microsoft.com/microsoft-365/copilot/connectors/fileshare-connector). Remove
that right from the share first, or choose the NTFS ACLs.

To list the connections of the tenant, run `MP.AIGOV.1033` of the
[Copilot AI Governance pack](https://github.com/chadmcox/maester-ai-governance-pack). It does not read this setting
either.

## Verification

### December 16 and 17, 2026

The pack was run on a small, live Microsoft 365 tenant used as a lab, with the lab administrator's account and a witness
account licensed for Microsoft 365 Business Premium. These runs used Windows, PowerShell 7.7.1, Maester 3.0.0,
Microsoft.Graph.Authentication 2.41.2, ExchangeOnlineManagement 3.11.1, Microsoft.Online.SharePoint.PowerShell
16.0.27424.12000 and, on December 17, PnP.PowerShell 3.4.1.

- **December 16, 2026**: `MP.DEXPO.1001` to `MP.DEXPO.1007`, with the first command of [Run](#run), on seven sites, in 32
  seconds.
- **December 17, 2026, with an account that has the Global Reader role, no other, and that administers no site**: the same
  tests, on eight sites. SharePoint Online accepted the sign-in, returned the list of sites and the details of each, and
  refused the permissions of the eight sites. `MP.DEXPO.1001` gave no result: the witness did not sign in.
- **December 17, 2026, with the second command of [Run](#run)**: the eight tests, on nine sites, in 38 seconds. Then a
  second run with `-RedactUserIdentity AllOutputs`, and an HTML report made again from the results of the first, masked.

The lab was set up with exposed sites, groups and files on purpose, so some cases in the table could not happen there.

| Test | Seen on the tenant | Not seen on a tenant |
| --- | --- | --- |
| `MP.DEXPO.1001` | With SharePoint Online and without it. The 1,200 test documents of one site, all counted. A site found through a right on the site, through a public group, and through a single file shared with everyone. The OneDrive of another account, found. An organization link that nobody had opened, not found | A witness that finds no site beyond its own, a search that returns nothing at all, Restricted SharePoint Search turned on |
| `MP.DEXPO.1002` | With the permissions of every site read, of none, and of all but one. Two sites listed through their public group, one with "no active owner". A right given through a site group, directly, and through a Microsoft Entra group. Limited Access kept apart. Restricted Content Discovery read on every site | No open site, a limit reached, "Everyone", a permission level made by a company, Restricted Content Discovery turned on, a witness in the group of a site whose permissions were not read |
| `MP.DEXPO.1003` | The rule of a dynamic group, and disabled accounts left out of the count | No large group, a guest in a group |
| `MP.DEXPO.1004` to `MP.DEXPO.1007` | The Maester check of each, run by the pack | The other results of each check |
| `MP.DEXPO.1008` | The default sharing link, the same as in the SharePoint admin center. `PnP.PowerShell` and the SharePoint Online module open together | The other values of the link, a refused `PnP.PowerShell` connection, and the newer settings of the link on a tenant: PnP.PowerShell 3.4.1 has them in its code, and they were not seen in an answer |

- **The witness**: the pack refused as a witness the audit account, a disabled account and an account that does not
  exist. The witness signed in at the first attempt, from a private window. The other refusals were not seen on a tenant.
- **The masked files**: in the files of the masked run and in the report made again, no account written by the first run
  could be read, nor the account in the address of the OneDrive.

### Offline checks as of December 18, 2026

On December 18, the following changes still awaited a live run. The next section describes the checks made on
December 19.

- **Changed after the run of December 17, and tried only without a connection**: the members of the group, read during the
  run; the wording of `MP.DEXPO.1002` for the sites whose permissions were not read; who gets the labels, in
  `MP.DEXPO.1005`, with the case of the whole company; Global Administrator recognized by its role template; and the
  fields that the commands under **Two reports from one run** empty.
- **Changed after the review of December 18, and tried only without a connection**: when `MP.DEXPO.1001` and
  `MP.DEXPO.1003` can pass; the tenant of each session, checked before its results are used; the rule of a group, shown
  without its values; the reading of Restricted SharePoint Search; the waits that SharePoint asks for; a right that does
  not show the items of a site; the guests of a dynamic rule; the policy for all users of `MP.DEXPO.1005`; the command
  that `MP.DEXPO.1007` checks first; the newer settings of the default link in `MP.DEXPO.1008`; the reads that the tests
  of one run share; and the commands under **Two reports from one run**.

### December 19, 2026

All eight tests ran once in a new PowerShell console on Windows with the second command under [Run](#run).
The run used PowerShell 7.7.0, Maester 3.0.0, Microsoft.Graph.Authentication 2.41.2, ExchangeOnlineManagement 3.11.1,
and PnP.PowerShell 3.4.1. PnP.PowerShell loaded before the Microsoft SharePoint Online module.

- **Groups and sites.** The pack read the witness's group memberships during the run and checked whether the witness
  owned the group associated with a site. The report flagged a site whose permissions SharePoint refused to return.
  It distinguished finding content in search from confirming access to the files.
- **Site owners.** The pack recognized the Global Administrator role by its `roleTemplateId` even when the display name
  differed from the English name.
- **Sensitivity labels.** The pack read the scope of a policy that published a label for files to selected accounts or
  groups. A policy that publishes to the whole company (`All`) was tested only with simulated data.
- **[Two reports from one run](#two-reports-from-one-run).** The commands produced `report-to-share.html` from the
  original JSON without another sign-in. The accounts checked appeared as pseudonyms. The "Exposed sites" page was
  absent. The fields for system information, the command, output files, settings and run metadata were empty. The
  report still contained tenant details and SharePoint addresses.

### December 22, 2026

All eight tests in 0.1.1 ran once on a live tenant with PowerShell 7.7.0, Maester 3.0.0,
Microsoft.Graph.Authentication 2.41.2, ExchangeOnlineManagement 3.11.1, and PnP.PowerShell 3.4.1.

The **RAC** and **Information barriers** columns appeared in the report for `MP.DEXPO.1002` and on the
"Exposed sites" page. A separate call to `Get-SPOSite` with Microsoft.Online.SharePoint.PowerShell 16.0.27424.12000
returned `False` for `RestrictedAccessControl` and an empty string for `InformationBarriersMode` on one ordinary site.

RAC set to **On**, a nonempty information barriers mode, and renewal of the witness session were tested only with
simulated services. The three changes made after this run were checked offline only. These include the "Not set"
display for an empty mode, the advice to retry before reconnecting the witness, and this verification note.

### Limits of the live runs

- **Not seen on a tenant** does not mean not tried. The cases of the tests were tried with made-up data, without any
  connection, and many of them from end to end in Maester. The two limits on sites and SharePoint asking to slow down were
  tried in this way, on a made-up tenant of up to 2,508 sites.
- **Not tried**: an account with the SharePoint Administrator role and no other, a system other than Windows, a large
  tenant, the commands that create and remove the application of the witness as they are written now, with their checks,
  and the commands that note, reduce or remove the permissions of Microsoft Graph Command Line Tools.

The verdicts of the lab are not listed here: they describe the lab, not the pack.

## What to keep from a run

For evidence, keep the outputs of each run together: the HTML report and the JSON results, which Maester writes to
`test-results` or to the folder that you name with `-OutputFolder`, and the `maester-packs.lock.json` of the install,
which records the commit and the digest of the pack. The JSON results record when the run took place, the Maester
version and the version of each pack that ran.

**The files whose name ends with `-affected-objects.json` or `-affected-objects.csv` identify people.** Maester writes
them next to the JSON results. Keep them as carefully as the report.

Add what the files do not say:

- **the witness**: its license and the groups it belonged to, because a result only represents those groups;
- **the settings**, if you changed them;
- **what you read manually**: the Copilot connectors and, without `PnP.PowerShell`, the default sharing link.

To compare two runs, keep the same witness, the same groups and the same settings, and give the search index time to catch
up with your changes.

### Before you pass a report on

Site owner details can identify individuals. Generate any report that you hand over with `-RedactUserIdentity`, in a run
that contains only this pack:

```powershell
Invoke-Maester -Pack DEXPO -SkipBuiltIn -RedactUserIdentity AllOutputs
```

- **Run the pack alone, with `-SkipBuiltIn`, for every report that leaves your company**, whichever way you mask it.
  Maester describes its masking as [best effort](https://maester.dev/docs/export-results). This pack was tried with it
  alone in the run, not with every check of Maester.
- **Run it from a folder of its own, without a `Custom` folder.** Without `-Path`, Maester also runs the custom tests of
  the folder where it starts, even with `-SkipBuiltIn`. Before you pass the report on, check that it lists only tests
  whose ID starts with `MP.DEXPO.`.
- **The accounts that the pack writes become pseudonyms**, such as `object-2c9da4fdb5a9dfdf` for `jane@contoso.com` when
  Maester has no object ID for it, in every file: the owners, the witness, your account, the account in the address of a
  OneDrive, and an account in the name of a group. The pack writes
  people by their account, never by their display name. The membership rule of a group is shown without its values, in
  every report: `user.displayName -ne "…"`.
- **Use `AllOutputs`, not `HtmlOnly`, as soon as a file other than the HTML report leaves your company.** `HtmlOnly`
  changes the HTML report only. HtmlOnly leaves non-HTML exports unredacted. The detailed Markdown report, JSON results
  and optional CSV exports may contain account names.
- **The page "Exposed sites" is left out**, as Maester cannot replace names in it. When the run has SharePoint and no
  `MP.DEXPO.1002`, there is no such page in any report. The tables of `MP.DEXPO.1001` and
  `MP.DEXPO.1002` show the first 25 sites and say how many are not shown. The report made without the parameter has them
  all: see [Two reports from one run](#two-reports-from-one-run).
- **The addresses of the sites, the names of the groups and the names of the policies stay**: the label policies of
  `MP.DEXPO.1005` and the data loss prevention policies of `MP.DEXPO.1006`. One of them can hold the name of a person, so
  read the report before you pass it on.
- **Your computer name, your Windows account and the run's folder paths remain in the files that Maester writes**, and
  so do the name, the ID and the domain of the tenant and the address of its SharePoint. The commands under **Two
  reports from one run** make an HTML report without the first three.
- **The same identifier gives the same pseudonym in every report**, from one run to the next and in the reports of every
  tenant. One person can appear under several identifiers, such as an object ID and an account, and then under several
  pseudonyms. A pseudonym is not anonymous: Maester derives it from the identity of the object with an unsalted hash.
  Its documentation says that anyone holding a list of candidate object IDs or user principal names can reverse it, and
  to review a report before sharing it if the tenant has strict privacy requirements ([Hiding user identities from
  reports](https://maester.dev/docs/export-results#hiding-user-identities-from-reports)). Two reports passed on together
  also show which sites have the same owner.

### Two reports from one run

When only the HTML report leaves your company, one run is enough. Run the pack without `-RedactUserIdentity`: this
report contains every account and the "Exposed sites" page, and you keep it. Then make the one to share from the JSON
results of the same run. It takes no connection, and the witness does not sign in again. Make it with the same Windows
account, on the same computer as the run: the second line replaces your profile folder wherever the text of the results
holds it, such as in the error of a test that ended in Error, in its plain form and in the form that JSON writes, and it
finds only the profile of the account that runs it. The fourth line stops when the results hold no user with an ID or
an account among their affected objects: the accounts that the pack wrote would then stay, while Maester still replaces
the connected accounts. This is a minimal guard, not a check of the content. The two lines after it empty the fields
that hold your computer name, your Windows account, the run's folder paths, its settings and its metadata. A path
outside your profile may remain in the text of a result: read the report before you pass it on.

```powershell
$raw = Get-Content '.\test-results\TestResults-<date>.json' -Raw
foreach ($form in (ConvertTo-Json $env:USERPROFILE).Trim('"'), $env:USERPROFILE) { $raw = [regex]::Replace($raw, [regex]::Escape($form), '%USERPROFILE%', 'IgnoreCase') }
$results = $raw | ConvertFrom-Json
if (-not @(@($results.AffectedObjects) + @($results.Tenants.AffectedObjects) | Where-Object { $_ -and $_.Type -eq 'User' -and ($_.Id -or $_.UserPrincipalName) }).Count) { throw 'These results hold no user among their affected objects. Nothing was written.' }
foreach ($name in 'SystemInfo', 'InvokeCommand', 'OutputFiles', 'MaesterConfig', 'RunMetadata') { if ($results.$name) { $results.$name = $null } }
foreach ($test in $results.Tests) { $test.ScriptBlockFile = Split-Path $test.ScriptBlockFile -Leaf }
Get-MtHtmlReport -MaesterResults $results -RedactUserIdentity HtmlOnly | Out-File '.\report-to-share.html' -Encoding utf8
```

The second report has the pseudonyms, and not the page "Exposed sites". It does not show the settings of the run either,
nor the command that started it. It has limits:

- **The parameters of each test stay.** The values that a test was run with, such as the settings of this pack, are part
  of its result, and the report shows them.
- **Nothing but this HTML file is changed.** When the JSON results, the Markdown reports, the CSV files or the
  `-affected-objects` files leave your company too, run the pack with `-RedactUserIdentity AllOutputs` instead.
- **The run must not use `-ExcludeAffectedObjects`.** The accounts to replace are read from the affected objects in the
  JSON results. Without them, the fourth line stops. Maester itself would only show a warning, replace the accounts that
  were connected, and still write the report, with the accounts of the owners in it.
- **The run must contain only this pack**, with `-SkipBuiltIn`, as for
  [every report that leaves your company](#before-you-pass-a-report-on).

## After this pack

This pack says what is open before Copilot is deployed. It closes nothing. What comes next:

1. **Correct the access**, site by site, with each owner. The page of each test says how.
2. **Protect what cannot wait**: Restricted Content Discovery keeps a site out of organization-wide search and of Copilot
   while its permissions are reviewed, though not out of a search started from the site itself. It comes with SharePoint
   Advanced Management.
3. **Use Microsoft's own report** once you have [SharePoint Advanced
   Management](https://learn.microsoft.com/sharepoint/sharepoint-advanced-management-prerequisites), which one assigned
   Copilot license gives to the SharePoint administrators, on top of one of the subscriptions that the page lists. Its
   [site permissions report](https://learn.microsoft.com/sharepoint/data-access-governance-site-permissions-report) then
   says more than `MP.DEXPO.1002`. It also counts what this pack does not read: the "People in your organization" links
   of each site, and the permissions given to "Everyone except external users" at every level.
4. **Find what is sensitive** in the sites that are open. This pack reads no content. The
   [data risk assessments](https://learn.microsoft.com/purview/data-security-posture-management-oversharing) of Microsoft
   Purview do, for the 100 most used sites by default.
5. **Run the pack again** with the same witness, then delete its application.

Once Copilot is deployed, the [Copilot AI Governance pack](https://github.com/chadmcox/maester-ai-governance-pack) reads
how it is governed: agents, connectors, policies and costs.

## Where it fits in Microsoft's plan

Microsoft publishes a [plan to secure and govern
Copilot](https://learn.microsoft.com/copilot/plan/secure-govern-copilot-foundational-deployment-guidance), in three
pillars. This pack reads a part of it.

| Pillar | Activity | This pack |
| --- | --- | --- |
| Remediate oversharing | Find the sites and the content at risk | `1001` to `1004` |
| Remediate oversharing | Protect them in the meantime, then correct the access | Reads whether the protection is on: Restricted Content Discovery on each site of `1002`, Restricted SharePoint Search in `1001`. It does not turn it on, and corrects nothing |
| Set up guardrails | Safe default values | `1005` and `1008` |
| Set up guardrails | Rules that apply | `1006`, with its limit |
| Set up guardrails | Continuous improvement | Nothing |
| Meet regulations | Gaps, requirements, data hygiene | `1007`, for the audit log only |

## Permissions

| Session | Permission | Used for | Left after the audit |
| --- | --- | --- | --- |
| Your account, Microsoft Graph | `Directory.Read.All`, `RoleManagement.Read.Directory`, `RoleEligibilitySchedule.Read.Directory`. The default permissions of Maester cover the three: for roles, they hold the wider `RoleManagement.Read.All` | Checking the witness, reading the size, the rule and the owners of groups, reading the groups that the witness is in, and finding the groups that the SharePoint account owns | Nothing new |
| SharePoint account, SharePoint Online | Global Reader role, or SharePoint Administrator if the tenant refuses it. To read the permissions of a site, administrator of that site too | The list of sites, their permissions, owner, label, last change and Restricted Content Discovery, and whether Restricted SharePoint Search is on | Nothing: no application, no consent |
| Your account, Security & Compliance and Exchange Online | Labels and policies: Global Reader. Its [role group in Microsoft Purview](https://learn.microsoft.com/defender-office-365/scc-permissions#role-groups-in-microsoft-defender-for-office-365-and-microsoft-purview) has the view-only roles for both, and Microsoft asks for it in the [permissions of its own Zero Trust Assessment tool](https://learn.microsoft.com/security/zero-trust/assessment/permissions). Audit setting: the View-Only Configuration role of Exchange Online | The tests `1005` to `1007` | Nothing new |
| Your account, SharePoint Online through `PnP.PowerShell`, only for `1008` | The application that Maester uses for SharePoint Online, with full control, delegated | The default sharing link | That application, if you registered it for the audit |
| Witness, SharePoint Online | `Sites.Search.All`, delegated | The search | The application, until you remove it |

**A group with hidden membership needs `Member.Read.Hidden`.** Microsoft Graph lists its members only with that permission
([List group transitive members](https://learn.microsoft.com/graph/api/group-list-transitivemembers#permissions)), and
Maester does not ask for it by default. Without it, `MP.DEXPO.1003` counts the group as not read. The pack does not ask
for it either.

**When the role does not give access to a command, `MP.DEXPO.1005` and `MP.DEXPO.1006` end in Error, not in "access
denied".** Security & Compliance and Exchange Online do not load the commands that a role does not grant. The Maester
check then does not find the one it needs. The error names the check. The command name, such as `Get-Label`, may
appear in verbose output. Run the test again with a role that grants the command. `MP.DEXPO.1007` checks first that Exchange Online gives
`Get-AdminAuditLogConfig`, and is skipped when it does not. With the Global Reader role, the three commands were there
on a lab tenant, and none of these tests ended in Error.

### Why Maester rates this pack Medium

Maester reports one finding, `DynamicUrl`, of Medium severity: "Sends a web request to an address built at run time." It
is the call to `Invoke-RestMethod` in `helpers/Invoke-MtDexpoSearch.ps1`. In Maester 3.0.0, a pack is rated Medium as
soon as it has one finding and none of High severity.

The pack searches your own SharePoint, so the address contains the name of your tenant and can't be written in the code.
The request is a GET to `https://<your tenant>.sharepoint.com/_api/search/query`. It changes nothing in the tenant. It
runs with the witness's token, which stays in memory and is dropped at `Disconnect-Maester`.

Microsoft Graph offers the same search, but only as a POST, which Maester counts as a change to the tenant. It would
also take other delegated permissions. Searching drive items requires Files.Read.All or Sites.Read.All. Searching sites
or list items requires Sites.Read.All. These permissions would allow the application to do more on behalf of the witness
([Use the Microsoft Search
API](https://learn.microsoft.com/graph/api/resources/search-api-overview#scope-search-based-on-entity-types)). If Maester adds that search to its read-only operations one day, the
pack can move to it only with these permissions.

**What the rating does not show.** The witness signs in with MSAL, Microsoft's sign-in library, in the copy that the
Microsoft Graph module loads. Maester does not see the calls that this library makes. The pack declares them itself:
`login.microsoftonline.com` and `*.sharepoint.com`. The same goes for the SharePoint Online module: Maester lets a pack
import this module of Microsoft without declaring it, so the rating does not mention it. The pack also uses the connection
of this module to read the permissions of a site, because its commands do not return what a right allows. It only reads.

## Where the data goes

- The pack reads the permissions and the details of sites, never the content of a file. It asks SharePoint search for
  counts. If the witness belongs to a private Microsoft 365 group with assigned membership, the pack also requests site
  rows containing site URLs and group IDs. It matches those rows against the search results locally. Never a row for a
  file, so no file name reaches your computer.
- The report holds the addresses of sites, their counts, the accounts of owners and the names of groups. Treat it as
  internal, and see [Before you pass a report on](#before-you-pass-a-report-on). Maester also lists the owners in its
  page "Affected objects" and in the files whose name ends with `-affected-objects.json` or `-affected-objects.csv`:
  [Read the results](#read-the-results) says why.
- The token of the witness stays in memory. Nothing is written to disk by the pack.
- Maester sends usage events, as [its FAQ](https://maester.dev/docs/faq#what-telemetry-does-maester-send) says: two at
  each run to `api.maester.dev`, with a hash of the tenant ID, and for now one more to PostHog when a run starts, which
  holds the tenant ID itself and is to be removed. `Install-MtPack` sends one when it installs a pack from a public
  repository. `Invoke-Maester -DisableTelemetry` turns off those of a run. The environment variable
  `MAESTER_DISABLE_TELEMETRY` set to `1` turns off all of them, `Install-MtPack` included. `PnP.PowerShell` sends its
  own when it connects, for `MP.DEXPO.1008`: set the environment variable `PNPPOWERSHELL_DISABLETELEMETRY` to `true`.
- The sign-ins of your accounts and of the witness are in the sign-in logs of Microsoft Entra ID.

## Support

Open an [issue](https://github.com/julien-ly/maester-pack-dexpo/issues) for this pack, and one in
[maester365/maester](https://github.com/maester365/maester/issues) for the logic of a check that ships with Maester. Mask
tenant names, IDs, accounts and site addresses in what you share. To report a security issue in the pack, see
[SECURITY.md](SECURITY.md).

## License

[MIT](LICENSE).
