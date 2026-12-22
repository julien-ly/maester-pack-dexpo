Microsoft 365 Copilot honors the sensitivity label of a file, and shows it. New content that Copilot writes from a
labeled file can inherit the label, where supported. None of this happens as long as people have no label to apply to
files.

This test runs the Maester check `MT.1173`, which says whether a label policy publishes a label for files. That check does
not read who the policy is for: one published for a single account passes. So when it passes, this test reads who gets the
label. It changes nothing.

#### How to read the result

- **Passed**: a label policy publishes at least one label for files to the whole company, with no exception, no adaptive
  scope and no administrative unit.
- **Investigate**: a label for files is published, but no policy gives it to the whole company by itself, or no single
  policy was confirmed to cover all users because one was not read in full. The table gives the numbers of each policy,
  never the names of the accounts and groups. Decide whether the people who will use Copilot
  are covered. Several policies can cover everyone together: the test does not add them up.
- **Failed**: no published label is for files.
- **Skipped**: Security & Compliance PowerShell is not connected, or it refused the read.
- **Error**: the account's role does not give access to the command that the check runs. The Global Reader role does.

#### What it does not show

**Not read in full**: Security & Compliance did not return a required property, a policy entry matches no label or more
than one, or `ModernGroupLocationException` contains values. This also applies when `ExchangeLocation` contains All
alongside other values or a value the pack cannot read as All or an account. Such a policy never passes.

**How many people a group holds.** In the table, a group counts as one, and it can be in the same column as the accounts.

**Whether files carry a label.** `MP.DEXPO.1001` and `MP.DEXPO.1002` show the label of the sites that they list, which is
another label: it does not label the files in the site.

#### Remediation action

1. In the [Microsoft Purview portal](https://purview.microsoft.com), create the labels that your organization needs, with
   files in their scope.
2. Publish them with a label policy. By default, a policy is for
   [all the users of the organization](https://learn.microsoft.com/purview/sensitivity-labels#what-label-policies-can-do).

#### Related links

- [Learn about sensitivity labels](https://learn.microsoft.com/purview/sensitivity-labels)
- [New-LabelPolicy, and who a policy is
  for](https://learn.microsoft.com/powershell/module/exchangepowershell/new-labelpolicy)
- [How Microsoft Copilot works with sensitivity labels and
  encryption](https://learn.microsoft.com/copilot/plan/architecture-data-protection-auditing#how-microsoft-copilot-works-with-sensitivity-labels-and-encryption)
- [The Maester check MT.1173](https://maester.dev/docs/tests/MT.1173)

<!--- Results --->
%TestResult%
