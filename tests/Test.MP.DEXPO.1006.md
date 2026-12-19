A data loss prevention policy can keep Microsoft 365 Copilot from using some files, or from answering some prompts. This
test runs the Maester check `CIS.M365.3.2.3` and gives its verdict. It changes nothing.

#### How to read the result

- **Passed**: the check finds a policy that is on, not in simulation and not limited to an administrative unit, for the
  **Microsoft Copilot, Copilot Chat, and Copilot Cowork** location, with All among its users and no exclusion. One of
  its rules is on and enforced, has a condition on sensitive information, and an action that restricts Copilot:
  `BlockAccess`, `RestrictAccess` or `RestrictWebGrounding`.
- **Investigate**: no policy passes, and a policy that meets the other criteria includes All with exclusions, or has an
  inclusion scope that the check cannot read. A policy for named users or groups is not Investigate, with or without
  exclusions: it does not count.
- **Failed**: no policy meets these criteria.

The check reads each value of the scope in the first of `ImmutableIdentity`, `Identity`, `Name` and `DisplayName` that
holds something, and counts the policy for all users when that first value is All. A group whose `ImmutableIdentity`
holds its ID is read by that ID, whatever its name. A value without `ImmutableIdentity` or `Identity`, whose name is All,
reads as all users: open the policy to confirm who it covers.
- **Skipped**: Security & Compliance PowerShell is not connected, the license is missing, or the read was refused.
- **Error**: the account's role does not give access to the command that the check runs. The Global Reader role does.

#### A pass does not show that files are protected

The check passes with any rule that is on and enforced, has a condition on sensitive information
(`ContentContainsSensitiveInformation`, or the same condition in `AdvancedRule`), and has one of these actions:
`BlockAccess`, `RestrictAccess` other than `None`, or `RestrictWebGrounding`. What each rule protects is different:

| Condition of the rule | What Copilot does | Files |
| --- | --- | --- |
| Sensitivity labels | Does not process the files and emails with these labels | Excluded from processing for supported items, when they carry the label. A citation may still appear |
| Sensitive information types, processing prompts | Does not answer the prompt | Not protected |
| Sensitive information types, web searches | Answers from the files of the organization, without the web | Not protected |

Only the text typed in the prompt is checked for sensitive information types, never a file. Open the policy to see which
rule it has.

#### Remediation action

1. Publish labels for files first: see `MP.DEXPO.1005`.
2. In the [Microsoft Purview portal](https://purview.microsoft.com), create a custom policy for the Microsoft Copilot,
   Copilot Chat, and Copilot Cowork location, with a rule on the labels that Copilot must leave out. This condition
   needs an E5 license.

#### Related links

- [Microsoft Purview DLP for Microsoft 365 Copilot and
  Cowork](https://learn.microsoft.com/purview/dlp-microsoft365-copilot-location-learn-about)
- [The Maester check CIS.M365.3.2.3](https://maester.dev/docs/tests/CIS.M365.3.2.3)

<!--- Results --->
%TestResult%
