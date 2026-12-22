Microsoft 365 Copilot answers with what the person using it can already open. This test reads what Microsoft Search
returns to an ordinary employee, before Copilot is deployed.

It searches as the witness, a test account that looks like a new hire, and counts the documents of each site that comes
back. It reads no file, and the result shows no file name.

#### How to read the result

- **Investigate**: the witness finds sites. A site in the list is not a problem in itself. Decide, with its owner, whether
  the whole company should see it.
- **Investigate, with nothing found**: the search returned nothing, not even a page. See below.
- **Investigate, with Restricted SharePoint Search on**: the search covers a part of the sites only. See below.
- **Investigate, with no site found**: the answer was partial, it counted items without a site, or SharePoint did not say
  that Restricted SharePoint Search is off. Without `DEXPO.SharePointAdmin`, this mode is not read.
  The test also returns **Investigate** if it left out a private group site using membership read only at sign-in.
  If that list did not exclude any sites, the result only adds a note.
- **Passed**: the witness finds no site beyond its own OneDrive, the private Microsoft 365 groups with assigned
  membership that it was added to and, when SharePoint Online is connected, the sites whose owner in the list of sites
  is the witness, the answer was complete, and SharePoint said that Restricted SharePoint Search is off. This does not
  prove that nothing is open.
- **Error**: a missing search count (`TotalRows`) leaves the number of items unknown. If the pack cannot get a token
  for the witness, run the test again. If the problem persists, reconnect `DEXPO.Witness`.
- **Skipped**: the witness is not connected.

The counts are approximate. They say what Microsoft Search returns to this account, not what Copilot answers.
One witness only represents the groups it belongs to: an employee of another department can find something else.

**Unknown** means the document count reached its limit before this site, the answer was partial, or the search
returned documents without a site address. A blank site address cannot identify a site. If SharePoint does not
confirm the OneDrive owner, the site stays in the result. The pack retries a throttled owner read within the same
waiting budget as the other SharePoint reads.

#### What the permissions show

When SharePoint Online is connected too (`DEXPO.SharePointAdmin`), the result adds the account of the owner, the label
and the last change of each site. Restricted access control and information barriers can limit access even when
site permissions allow it. If the pack cannot read Microsoft 365 groups, it says so and cannot identify sites
that belong to public groups from that list. Here is how to read the reasons in the table.

| Reason | Where it comes from |
| --- | --- |
| Everyone, Everyone except external users, or a group that holds the share set by `Dexpo.WholeCompanyPercent`, has permission to view items, through a site group or directly | Read on the site |
| Shared below the site level | That group has Limited Access on the site, which SharePoint gives when a file, a folder or a list in it is shared |
| A right that doesn't show the items of the site | That group has another right that does not show the items of the site. Nothing says that something is shared |
| Its Microsoft 365 group is public, which opens the site by default | Deduced from the group, when the permissions of the site were not read. The text says whether the witness confirms it: see below |
| Not explained | The permissions of the site were read, and no such group has a right |
| Unresolved permission | An entry could not be identified, a group size was unavailable, or an object is no longer in the directory. The reason says which. |
| Unresolved permission without View Items | This entry does not grant the right to view items |
| Not read | SharePoint refused the read, the pack reserved the remaining places for sites you administer, a limit was reached, or SharePoint asked to slow down |
| Microsoft 365 group visibility unknown | The group was listed without its visibility. The pack cannot tell whether it is public. |

**"Not confirmed"** stands before the reason "Its Microsoft 365 group is public" when the witness is a member or an
owner of the group: it then finds the content of the site because of the group, and this says nothing about the other
employees: membership of the group is then a possible explanation. The same goes when its members or its owners could
not be read. When it is neither, the result says only that SharePoint search returned content from the site to the
witness. The permissions of the site and the access to its files are not checked: a result can still be refused when
opened ([Information barriers in SharePoint](https://learn.microsoft.com/purview/information-barriers-sharepoint#search)).

**Not explained** often means that a smaller group that the witness is in has a right. An organization link that the
witness has already opened, or a subsite that has permissions of its own, gives the same result.

The table shows the first 25 sites, and the result says how many are not shown. The page **Exposed sites**, in the pack
menu, lists them all. `MP.DEXPO.1002` writes it, or this test when SharePoint is not connected: with SharePoint and
without `MP.DEXPO.1002` in the run, the report shows only the first 25 sites. A report made with `-RedactUserIdentity`
does not have this page, and shows a pseudonym in place of each person.

#### When Restricted SharePoint Search is on

Restricted SharePoint Search limits organization-wide search, and Copilot, to the sites on a list of 100 at most, the
sites associated with a hub site on that list, which do not count in the 100, and what each person already uses
([Restricted SharePoint Search](https://learn.microsoft.com/sharepoint/restricted-sharepoint-search#how-does-restricted-sharepoint-search-work)). Whether the search API that this test calls applies this mode is not documented. It hides
what is open underneath. When SharePoint Online is connected (`DEXPO.SharePointAdmin`), the test reads this setting once
and says when it is on. It never passes then. When it runs, `MP.DEXPO.1002` shows what the permissions open, whatever this mode does.

Microsoft is retiring it: it can no longer be turned on since July 31, 2026. The day it is turned off, people find more
through search, and through Copilot. Run the test again then.

#### When the search returns nothing

An employee usually finds at least a page. When the witness finds nothing, check that search works for this account
before you read it as a good result:

- **License**: the test reads the SharePoint plan again because it can change after sign-in. If the read fails,
  check the plan in Microsoft 365.
- **Restricted SharePoint Search**: when it is on in the tenant, it keeps most sites out of search. The result says
  whether it is, when SharePoint Online is connected.
- **Index**: content that the account can open has been indexed. A recent site or a recent right may not be in it yet.

A witness without a OneDrive, or with an empty one, is normal for a new hire. It is not a sign of a problem.

#### What it does not show

A site can be open and stay out of the result:

- an organization link that the witness has not opened yet;
- a site or a library that was taken out of search;
- a site under Restricted Content Discovery, or a tenant under Restricted SharePoint Search;
- content that is too recent to be in the index.

#### Remediation action

1. For each site, ask its owner who should see it.
2. In the SharePoint admin center, open the site and read who is in its Owners, Members and Visitors groups. Look for
   **Everyone except external users** and for groups that hold at least `Dexpo.WholeCompanyPercent` percent of the
   active members of the tenant (default 50).
3. If the result says "Shared below the site level", look for the file, the folder or the list that is shared.
4. Remove the access that is not needed, then run the test again once the index has caught up.

#### Related links

- [Data, Privacy, and Security for Microsoft
  Copilot](https://learn.microsoft.com/copilot/plan/microsoft-365-copilot-privacy)
- [How shareable links work in OneDrive and
  SharePoint](https://learn.microsoft.com/sharepoint/shareable-links-anyone-specific-people-organization)
- [Restricted SharePoint Search](https://learn.microsoft.com/sharepoint/restricted-sharepoint-search)
- [Restricted Content Discovery](https://learn.microsoft.com/sharepoint/restricted-content-discovery)
- [Why items can be missing from SharePoint
  search](https://learn.microsoft.com/troubleshoot/sharepoint/search/search-results-missing)

<!--- Results --->
%TestResult%
