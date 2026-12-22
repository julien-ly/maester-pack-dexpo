Any employee can join a public Microsoft 365 group without asking its owner. Its site is usually open to the whole
company before anybody joins. This test lists the public groups before Microsoft 365 Copilot is deployed.

It runs the Maester check `CIS.M365.1.2.1` and counts the groups the check read. It changes nothing.

#### How to read the result

- **Failed**: at least one Microsoft 365 group is public, and the configuration does not approve it.
- **Passed**: the check read at least one group, every group has a known visibility, and any public groups are approved.
- **Investigate**: the check passed, but the pack could not count the groups or a group had no reported visibility.
- **Skipped**: Microsoft Graph is not connected, it refused the read, or the check passed without reading any groups.

The result says how many Microsoft 365 groups the check read. Its table shows the first 50 public groups. A group with
hidden membership (`HiddenMembership`) is not public, so the check does not list it: the result gives their number.

#### Groups that are public on purpose

`ApprovedGroups` needs Maester 3.1.0 or later. On 3.0.0, do not declare `ApprovedGroups`: Maester rejects a parameter
that the check does not have, and the test ends in Error. Without it, the test fails on every public group.

From Maester 3.1.0, list their object IDs in the `ApprovedGroups` parameter of the Maester check, in
`maester-config.json`:

```json
{
  "TestSettings": [
    { "Id": "CIS.M365.1.2.1", "Parameters": { "ApprovedGroups": ["<object ID of the group>"] } }
  ]
}
```

#### What it does not show

A site that was opened in another way. `MP.DEXPO.1002` reads the permissions of the sites.

#### Remediation action

1. Ask the owner of each group whether the whole company should see its files.
2. When it should not, make the group private, in the Microsoft 365 admin center or in Teams.
3. When it should, approve the group in the configuration, as above.

#### Related links

- [Group visibility options](https://learn.microsoft.com/graph/api/resources/group#group-visibility-options)
- [The Maester check CIS.M365.1.2.1](https://maester.dev/docs/tests/CIS.M365.1.2.1)

<!--- Results --->
%TestResult%
