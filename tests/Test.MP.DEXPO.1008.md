When someone shares a file in SharePoint or OneDrive, one link type is preselected. This setting decides whether
a new share becomes a link for the whole organization, unless the person picks another one.

This test runs the Maester check `CISA.MS.SHAREPOINT.2.1` and gives its verdict. It changes nothing. The check reads
`DefaultSharingLinkType`. Microsoft says that `CoreDefaultShareLinkScope`, for SharePoint sites, and
`OneDriveDefaultShareLinkScope`, for OneDrive, replace it
([Set-SPOTenant](https://learn.microsoft.com/powershell/module/microsoft.online.sharepoint.powershell/set-spotenant)).
The test reads them from the same settings, with `CoreDefaultLinkToExistingAccess` and
`OneDriveDefaultLinkToExistingAccess`, and shows them.

#### How to read the result

- **Passed**: `DefaultSharingLinkType` is `Direct` and the comparison confirms the same link for both services.
- **Failed**: `DefaultSharingLinkType` is `Internal` or `AnonymousAccess` and both comparisons agree with it.
- **Investigate**, two cases, each per service, SharePoint sites and OneDrive:
  - **a difference**: a newer setting is set and points to another link than `DefaultSharingLinkType`, or makes the
    default a link for the people who already have access. The conclusion of the Maester check is then not shown: it
    reads only `DefaultSharingLinkType`;
  - **not established**: a newer setting was not returned, the settings did not come back, or `DefaultSharingLinkType`
    is `None`, which selects no fixed link. This is not a difference.

  Check in the SharePoint admin center which link people get.
- **Skipped**: Maester has no SharePoint Online connection through PnP.PowerShell, the read was refused or the
  connection could not be verified against Microsoft Graph. When Graph is connected, also connect
  `DEXPO.SharePointAdmin` or `DEXPO.Witness` so the pack can verify that the tenant is the same. See below.

| Value of `DefaultSharingLinkType` | In the SharePoint admin center | Who can open the link |
| --- | --- | --- |
| `Direct` | Specific people | The people that the user names |
| `Internal` | Only people in your organization | Anyone in the organization who has the link |
| `AnonymousAccess` | Anyone with the link | Anyone who has the link |
| `None` | The widest link that the other sharing settings allow | Depends on those settings |

When a service's scope is `Uninitialized` and its link to existing access is off, the pack assumes
`DefaultSharingLinkType` applies to that service. Check the default in the SharePoint admin center. When PnP.PowerShell
does not return the newer settings, the result says so.

The Maester check `CIS.M365.7.2.7` reads the same setting and accepts `Internal` too. It can pass while this test fails.

#### What it does not show

- **The links themselves.** The pack does not read them, and another default does not change those that exist.
- **The setting of a site or of a label.** A site, or a sensitivity label, can have a default link of its own.
- **What people choose.** When they share, people can pick another link among those that the sharing settings allow.

An organization link does not put a file in everybody's search. Once a person has used the link, the file can come up in
that person's search, which does not mean that Copilot will use it. Microsoft says that apps such as Outlook or Teams can
use the link for a person by themselves.

#### Without PnP.PowerShell

The check of Maester reads SharePoint Online through PnP.PowerShell, with an application registered in the tenant.
`DEXPO.SharePointAdmin` does not replace that connection.

Do not register an application for this test alone: read the setting manually. In the SharePoint admin center, open
**Policies**, **Sharing**, then look for **File and folder links**. Microsoft [describes it
here](https://learn.microsoft.com/sharepoint/turn-external-sharing-on-or-off#more-external-sharing-settings).

#### Remediation action

1. In the SharePoint admin center, open **Policies**, then **Sharing**.
2. Under **File and folder links**, select **Specific people (only the people the user specifies)**, and save.
3. Look at the sites and the labels that have a default link of their own.

#### Related links

- [Manage sharing settings for SharePoint and OneDrive in Microsoft
  365](https://learn.microsoft.com/sharepoint/turn-external-sharing-on-or-off)
- [Change the default sharing link for a site](https://learn.microsoft.com/sharepoint/change-default-sharing-link)
- [How shareable links work in OneDrive and SharePoint in Microsoft
  365](https://learn.microsoft.com/sharepoint/shareable-links-anyone-specific-people-organization)
- [Set-SPOTenant,
  DefaultSharingLinkType](https://learn.microsoft.com/powershell/module/microsoft.online.sharepoint.powershell/set-spotenant)
- [The Maester check CISA.MS.SHAREPOINT.2.1](https://maester.dev/docs/tests/CISA.MS.SHAREPOINT.2.1)

<!--- Results --->
%TestResult%
