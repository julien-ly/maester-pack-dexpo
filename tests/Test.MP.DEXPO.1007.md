The unified audit log records who opened, changed or shared a file. Without it, the audit log cannot show afterwards what
happened to the content of an open site, with or without Copilot.

This test runs the Maester check `CIS.M365.3.1.1` and gives its verdict. It changes nothing.

#### How to read the result

- **Passed**: the unified audit log is turned on.
- **Failed**: it is turned off.
- **Skipped**: Exchange Online is not connected, it returned no configuration, or no Exchange Online session gives
  `Get-AdminAuditLogConfig`, which the role of the account opens or not. The Global Reader role opens it. The test checks
  this before it runs the Maester check.

#### What it does not show

The log itself, how long it is kept, and whether somebody reads it.

#### Remediation action

Turn the log on, in the [Microsoft Purview portal](https://purview.microsoft.com) or with Exchange Online PowerShell. Only
what happens afterwards is recorded.

#### Related links

- [Turn auditing on or off](https://learn.microsoft.com/purview/audit-log-enable-disable)
- [The Maester check CIS.M365.3.1.1](https://maester.dev/docs/tests/CIS.M365.3.1.1)

<!--- Results --->
%TestResult%
