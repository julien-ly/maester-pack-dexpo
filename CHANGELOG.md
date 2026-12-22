# Changelog

## 0.1.1

- Refresh cached readings when a test runs on its own. Keep site permissions and group sizes when the witness
  session changes or a test uses a different threshold. Try to renew an expired witness session.
- Prevent a pass based on missing witness memberships or on a private site excluded using stale memberships.
  Skip the site test when its SharePoint connection cannot be verified.
- Distinguish unread permissions, unknown group sizes and missing directory objects. Report unidentified entries
  without View Items separately. Distinguish direct shares below the site level from shares through each site group.
- Show restricted access control and information barriers alongside Restricted Content Discovery. Distinguish
  search results from permission grants and unknown counts from zero in test results and on the Exposed sites page.
- Clarify incomplete searches, unavailable licenses, service errors and retry limits. Keep sign-in error details
  out of results. Explain when the default link check needs another connection.
- Correct the guidance for public groups, sensitivity labels, DLP, the default link and the order of site reads.

## 0.1.0

First release: eight tests that give technical evidence of what is already open inside a tenant, before Microsoft 365
Copilot is deployed. Three read the tenant themselves. Five run a check that ships with Maester and give its verdict.

- `MP.DEXPO.1001`: what Microsoft Search returns to an ordinary employee, site by site, with the account of a witness,
  and why when SharePoint Online is connected. It shows counts only, never the name of a file.
- `MP.DEXPO.1002`: the sites that are open to the whole company, through a site group or directly. A site is open when
  the right includes View Items. It also says whether Restricted Content Discovery is on. A result starts with how many
  sites were not read, and why. The sites that the account administers for sure are read first. A site whose permissions
  were not read is listed as not confirmed when its Microsoft 365 group is public, unless the witness finds content in
  it without being a member or an owner of this group.
- Both results show signals for each site: guests, no owner, no active owner, no label, no recent change.
- `MP.DEXPO.1003`: the groups that hold at least `Dexpo.WholeCompanyPercent` percent of the active members of the
  tenant (default 50), and whether their rule lets guests in.
- `MP.DEXPO.1004`: public Microsoft 365 groups, through `CIS.M365.1.2.1`. Its `ApprovedGroups` parameter needs Maester
  3.1.0 or later.
- `MP.DEXPO.1005`: sensitivity labels published for files, through `MT.1173`, and who gets them. It passes only when one
  label policy covers the whole company, so its verdict can differ from that of `MT.1173`.
- `MP.DEXPO.1006`: a data loss prevention policy for Copilot, through `CIS.M365.3.2.3`. A pass does not show that files
  are protected.
- `MP.DEXPO.1007`: the unified audit log, through `CIS.M365.3.1.1`.
- `MP.DEXPO.1008`: the link that is selected when somebody shares a file, through `CISA.MS.SHAREPOINT.2.1`, with the
  newer settings of the default link. Its verdict can differ from that of the check: Investigate when they point to
  another link, or when that cannot be established. Skipped without PnP.PowerShell.
- The page "Exposed sites" of the report lists every site that the tests found, once each.
- Owners are shown by their account, never by their display name. With `-RedactUserIdentity`, the accounts that the pack
  writes become pseudonyms, and this page is left out.
- The connector `DEXPO.Witness` signs the witness in through an application made for the audit, with
  `Sites.Search.All` of SharePoint Online. It checks the account first, and refuses one that holds an Entra role or is
  eligible for one, with two exceptions when a read fails: the roles it is eligible for directly, and the groups whose
  membership or ownership it can activate. It also refuses an application consented for everyone, or for another
  account, for any API.
- The connector `DEXPO.SharePointAdmin` uses Microsoft's SharePoint Online PowerShell module. It adds no application and
  no consent to the tenant. On one lab tenant, the Global Reader role was enough to sign in, list the sites and read
  their details, not their permissions; Microsoft documents SharePoint Administrator and site collection administrator
  for `Get-SPOSite`.
- Settings `Dexpo.WholeCompanyPercent` (50), `Dexpo.MaximumSites` (200), `Dexpo.MaximumSiteAttempts` (2000) and
  `Dexpo.StaleDays` (180). When SharePoint asks to slow down, the pack waits, then stops, and the result says so.
- The pack only reads. Maester rates it Medium, for one finding that the README explains: the address of the search
  contains the name of the tenant.
- Requires Maester 3.0 or later.
