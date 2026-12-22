Some groups contain the whole company without it being obvious. A site, a team or a file shared with one of them is open
to everyone. This test finds these groups before Microsoft 365 Copilot is deployed.

It considers all dynamic user groups, the groups of the witness when it is connected, read during the run, and the
groups found in site permissions during the same run. The result says how many of them were measured.

#### How to read the result

- **Investigate**: a group holds at least `Dexpo.WholeCompanyPercent` percent of the active members of the tenant
  (default 50), or the size of a group could not be read, or the groups of the witness could not be read during the run.
  A witness session that cannot be renewed or a directory object that is no longer in the directory also needs review.
  The group is not a fault by itself. Look at what is shared with it.
- **Passed**: no group that was measured reaches the threshold, the size of every group was read, and so were the
  groups of the witness if one was connected.
- **Skipped**: Microsoft Graph is not connected, or there is no group to measure: no dynamic group of users, no group of
  the witness, and no group in the sites that were read.

**The share compares like with like**: the active members of the group with the active members of the tenant. Disabled
accounts and guests are not counted on either side. A group can show fewer members here than in the admin center.

**Met in a site** means that the group appeared in the permissions read during this run. Without a site read, the
answer is "Not known". A group can still be present on a site that the pack could not read.

**Guests** says whether a guest gets in. It comes from the rule of the group and from the active guests it holds today, never
from its name:

| Text | Meaning |
| --- | --- |
| Yes, 12 today | The group holds 12 active guests |
| Yes, by its rule | No active guest today, but the rule takes the next one in, such as `user.objectId -ne null`, and Microsoft Entra ID processes it |
| Yes, by its rule, but its guests were not counted | The rule lets guests in. The number of active guests today is unknown |
| No, by its rule | The rule keeps guests out, such as `user.userType -eq "Member"`, and no guest was counted today |
| Not confirmed: its rule keeps guests out, but… | The guests were not counted, or the processing of the rule is paused |
| Not confirmed: its rule lets guests in, but its processing is paused… | Microsoft Entra ID does not process the rule now. The result says when active guests could not be counted |
| None today, its rule does not say | The rule evaluates another attribute, such as a department, that guests can also have. A rule about `#EXT#` in the account name does not say either, written with `-notContains` or with `-not`: a guest can have an account name without it |
| None today | A group filled by hand, without an active guest |
| Not read | Microsoft Graph did not count the guests, and the rule of the group does not say: how many guests it holds is not known |

A group that lets guests in opens wider than "Everyone except external users".

#### What it does not show

A group filled by hand is measured only when the witness is in it, or when a site that was read holds it. A group with
hidden membership is measured only when the session has Member.Read.Hidden, which Microsoft Graph requires to list its
members ([List group transitive members](https://learn.microsoft.com/graph/api/group-list-transitivemembers#permissions)).
Without it, the group counts as not read, and the result names the permission. A size that could not be read for
another reason counts as not read too, without naming a permission.

A membership rule is shown with its properties and operators only: every value is replaced by "…". A rule that the pack
cannot read in full is not shown.

#### Remediation action

1. Check what the group is for, and who decides on its rule.
2. For rules that support combined expressions, when guests should stay out, wrap the whole rule:
   `(<existing rule>) -and (user.userType -eq "Member")`. A rule such as `Direct Reports for` cannot be combined. Without the
   parentheses, a rule with `-or` lets guests in through its other branches, since `-and` comes before `-or` ([Operator
   precedence](https://learn.microsoft.com/entra/identity/users/groups-dynamic-membership#operator-precedence)).
   Validate the new rule in Microsoft Entra ID before you save it.
3. Look for the sites and the teams that use it: `MP.DEXPO.1002` names those it could read.

#### Related links

- [Manage rules for dynamic membership groups](https://learn.microsoft.com/entra/identity/users/groups-dynamic-membership)
- [Dynamic membership groups and guests](https://learn.microsoft.com/entra/external-id/use-dynamic-groups)

<!--- Results --->
%TestResult%
