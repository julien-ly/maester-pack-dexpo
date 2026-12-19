A right given to the whole company opens a site, and often nobody remembers why. This test reads the rights given on the
sites you administer, before Microsoft 365 Copilot is deployed, and lists the sites that are open to everyone.

It looks for these groups, in every site group and among the rights given directly on the site:

- **Everyone except external users**;
- **Everyone**;
- a group that holds at least `Dexpo.WholeCompanyPercent` percent of the active members of the tenant (default 50).

It changes nothing and opens no file.

#### How to read the result

When the permissions of some sites were not read, the result starts with how many, and why. In most companies this is most
of them: see "Sites that were not read" below. The next sentence says which case applies.

- **Investigate, "Open sites found"**: the permissions of at least one site open it to the whole company. An open site is
  not a fault by itself. Decide, with its owner, whether the whole company should see it.
- **Investigate, "Sites open by default, permissions not read"**: no site that was read is open, or none was read, but
  sites have a public Microsoft 365 group. The result says how many the witness confirms, and how many are not
  confirmed.
- **Investigate, "No open site found"**: no site that was read is open to the whole company, but some sites were not
  read, or an entry of the permissions was not identified. This is the usual result when nothing is wrong: an account
  rarely administers every site.
- **Passed**: the permissions of every site were read, and no site is open to the whole company. Something below the site
  level can still be shared with it: the first sentence says in how many sites, and the list names them. See below what a
  pass does not show.
- **Skipped**: SharePoint Online is not connected, or not one site could be read and none belongs to a public group.

#### Sites that were not read

SharePoint returns the permissions of a site only to an account that administers that site. A SharePoint Administrator
[does not administer every site](https://learn.microsoft.com/sharepoint/sharepoint-admin-role#site-management), and
neither does a Global Administrator or a Global Reader. Reading them all would take an account that already administers
each of them. The pack adds no account to a site: that would change the site, and open its content to the account.

The test stops when it has read 200 sites, or when it has asked SharePoint for 2000, the refused ones included. Both
limits are settings: `Dexpo.MaximumSites` and `Dexpo.MaximumSiteAttempts`. It also stops when SharePoint keeps asking to
slow down. The result says which one stopped it, and how many sites it left out.

So the test reads first the sites that the account administers for sure: those whose Microsoft 365 group it owns, and
those that it is the primary admin of. The site of a private or shared channel never counts among them, because [only
the members of the channel get
in](https://learn.microsoft.com/microsoftteams/private-channels#private-channel-sharepoint-sites), not the owners of its
team. Then come the sites that the witness finds, then those that changed last. When `MP.DEXPO.1001` runs first, it
reads the sites that the witness finds, in the order of its own result, and keeps a place in both limits for each site
that the account administers for sure, until this test reads it. When a limit leaves out a site that you administer, the
result says which setting to raise. When Microsoft Graph does not return the groups that the account owns, only the
sites that it is the primary admin of come first, and the result says it too.

Without changing a site, this covers a part of them:

- **Their Microsoft 365 group.** When it is public, Microsoft gives **Everyone except external users** the Edit level on
  the site [by default](https://learn.microsoft.com/sharepoint/default-sharepoint-groups#special-sharepoint-groups). The
  test lists the site, and says that this is not confirmed, because its permissions were not read. [Restricted access
  control](https://learn.microsoft.com/sharepoint/restricted-access-control), for one, can limit the site to the members
  of its group. Check the site with its owner. `MP.DEXPO.1004` reports the same groups as public. The site of a private
  or shared channel has its own members, and a site locked with no access, or archived, opens to nobody: neither is
  listed this way.
- **`MP.DEXPO.1001`.** The witness finds what is open to it, whoever administers the site. When it finds content in a
  site and is neither a member nor an owner of its group, the result says "SharePoint search returned content from it to
  the witness", and not "not confirmed". This is an observation, not a proof of access: the permissions of the site and
  the access to its files were not checked ([Information barriers in
  SharePoint](https://learn.microsoft.com/purview/information-barriers-sharepoint#search)). It can be a single shared
  file. When the witness is a member or an owner of the group, the group is a possible explanation, and the site stays
  not confirmed. The same goes when the witness is the primary admin of the site, the owner in the list of sites, and
  when the members or the owners of the group cannot be read. Members and owners are read during the run, with your
  account.
- **The site permissions report of SharePoint Advanced Management.** It counts, for each site, the permissions given to
  "Everyone except external users". It covers the whole tenant, except sites locked with no access and archived sites.
- **The SharePoint admin center, manually, for a few sites.** Select the site, then **Membership**: it
  [shows](https://learn.microsoft.com/sharepoint/manage-sites-in-new-admin-center#view-site-details) its admins, owners,
  members and visitors.
- **An application with full control of every site.** The README of the pack gives its price. The pack does not use any,
  and this option was not tried.

**What remains invisible**: a site that you do not administer, that is open in another way than through a public
Microsoft 365 group, and that the witness does not find.

#### Open, or shared below the site level

| In the result | What was read on the site | Counted as open |
| --- | --- | --- |
| Everyone except external users, in Contoso Marketing Members (Edit, type 6) | The right shows the items of the site, through a site group | Yes |
| Everyone except external users, directly on the site (Read, type 2) | The right shows the items of the site, without a site group | Yes |
| Its Microsoft 365 group is public, which opens the site by default. SharePoint search returned content from it to the witness, which is neither a member nor an owner of its group. Its permissions and the access to its files were not checked | Its permissions were not read. The group is public, and the witness finds content without being a member or an owner of it | Yes, counted apart |
| Not confirmed: its permissions were not read. Its Microsoft 365 group is public, which opens the site by default | Its permissions were not read. The group is public | Not confirmed, counted apart |
| Shared below the site level: Everyone except external users (Limited Access, type 1) | The group has Limited Access on the site | **No** |
| A right that doesn't show the items of the site: Everyone except external users (Navigation, type 0) | The group has another right that does not show the items of the site | **No**, and not listed |

A site is open when the right of the group includes **View Items** (`ViewListItems`): view items in lists and documents
in libraries. Read, Edit and the other usual levels include it. With a right that does not, the site is not open.

Of these rights, only **Limited Access** (type 1) is listed, apart. SharePoint gives it by itself when one item of a site
is shared, such as a file, a folder or a list. Open the site and look for what is shared. `MP.DEXPO.1001` counts the
documents that the witness finds there. Any other right without View Items is not listed in this table, because nothing
says that something is shared below it: a permission level that your company made, or type 9. Microsoft does not
document type 9 ([RoleType](https://learn.microsoft.com/dotnet/api/microsoft.sharepoint.client.roletype)); in a lab,
SharePoint returned it for Web-Only Limited Access, which gives access to the site object only. `MP.DEXPO.1001` gives
such a right as the reason when the witness finds the site.

**On the root site**, this can be the list of links of the SharePoint start page, which SharePoint shares
with everyone.

No name decides: not the name of the right, which SharePoint writes in the language of the site, and not the name of the
site group. The type of the right is a number, shown for information. A permission level that your company made has the
type 0.

**Signals** are reasons to look at a site sooner. The sites that were read come first, then those that the witness
confirms, then those that are not confirmed, then those with only something shared below the site level, each with the
most signals first. On one lab tenant, the owner, the label, the last change and Restricted Content Discovery came back
for an account that did not administer the site, while its permissions did not. That was observed, not documented:
Microsoft says that [`Get-SPOSite`](https://learn.microsoft.com/powershell/module/microsoft.online.sharepoint.powershell/get-sposite)
takes a SharePoint Online administrator who is also an administrator of the site collection.

| Signal | What was read |
| --- | --- |
| guests | The group lets guests in, by its rule or because it holds some today. Any right given to "Everyone" sets it, even one that does not show the items of the site: the pages of Microsoft differ on whether it includes guests |
| no owner | SharePoint returns no owner for a site without a Microsoft 365 group. When Microsoft Graph returns no user owner for the group of a site, the cell says "No user owner returned", without the signal: Graph can leave owners out ([List group owners](https://learn.microsoft.com/graph/api/group-list-owners)). A value that was not read is never a signal |
| no active owner | Every owner of its Microsoft 365 group is a disabled account: nobody can sign in to look after the site |
| no label | The site has no sensitivity label |
| no change | Nothing changed in the site for 180 days, by default |

What could not be read is never a signal. For a site without a Microsoft 365 group, the test does not check whether the
owner is a disabled account. For a site that was left out by a limit, it only has the last change.

#### Restricted Content Discovery

The **RCD** column says **On** when Restricted Content Discovery is on for the site. Microsoft then leaves the content
of the site out of organization-wide search and of Copilot, but not out of a search started from the site itself, nor
out of a document already open ([Restricted Content
Discovery](https://learn.microsoft.com/sharepoint/restricted-content-discovery)). It is a way to protect a site while
its permissions are reviewed.

- **Permissions stay the same.** The site counts as open all the same: whoever the permissions let in can still open it
  with its address.
- **It explains an open site that the witness does not find.** The result says so next to the reason. This is not a proof:
  the site can also be too recent for the index, or taken out of search in its own settings.
- **It takes time.** A site that has it can still be found for a while, more than a week for a very large one.
- **An empty cell means not turned on, or not returned by SharePoint**: its PowerShell module gives the same answer in
  both cases. **Not read** means that a limit was reached first, that SharePoint asked to slow down, or
  that the details of the site were unavailable, such as a refused read.

The test reads this setting. It never turns it on or off.

The table shows the first 25 sites, and the result says how many are not shown. The page **Exposed sites**, in the pack
menu, lists them all, with those that the witness finds. A report made with `-RedactUserIdentity` does not have
this page, and shows a pseudonym in place of each person.

#### What it does not show

A site that is not in the result can still be open in one of these ways:

- **Sharing links**, such as "People in your organization". The site permissions report of SharePoint Advanced Management
  counts these links.
- **A subsite that has permissions of its own.** Only the top of each site is read.
- **OneDrive.**

A wide group among the administrators of a site is not looked for either. The result does not say which file or folder is
shared below the site level. The list of users of a site is not read: a new site already holds "Everyone" there while
nothing is open.

An owner is shown by the account, never by the display name. The owner can be a directory role, as on the root site, which
belongs to the Global Administrator role: no person is named then. Microsoft Graph can give this role its old name, so the
result can say "Global Administrator (Company Administrator)".

#### Remediation action

1. For each site, ask its owner who should see it.
2. In the SharePoint admin center, open the site, then **Membership**, and find the site group that the result names. When
   the right was given directly, open **Site permissions**, then **Advanced permissions settings**, on the site itself.
3. Replace the wide group with the people or the group that need the site.
4. For the site of a public Microsoft 365 group, ask whether the group should be private.

#### Related links

- [Default SharePoint groups](https://learn.microsoft.com/sharepoint/default-sharepoint-groups)
- [Restricted Content Discovery](https://learn.microsoft.com/sharepoint/restricted-content-discovery)
- [Permission levels in SharePoint](https://learn.microsoft.com/sharepoint/understanding-permission-levels)
- [PermissionKind, what a right can
  include](https://learn.microsoft.com/dotnet/api/microsoft.sharepoint.client.permissionkind?view=sharepoint-csom)
- [RoleType, the types of a
  right](https://learn.microsoft.com/dotnet/api/microsoft.sharepoint.client.roletype?view=sharepoint-csom)
- [Grant the Everyone claim to external
  users](https://learn.microsoft.com/troubleshoot/microsoft-365/admin/access-management/grant-everyone-claim-to-external-users)
- [Site permissions report of SharePoint Advanced
  Management](https://learn.microsoft.com/sharepoint/data-access-governance-site-permissions-report)

<!--- Results --->
%TestResult%
