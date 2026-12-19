function Test-MtDexpoCopilotPolicy {
    <#
    .SYNOPSIS
    Reports CIS.M365.3.2.3: a data loss prevention policy covers Microsoft 365 Copilot.

    .DESCRIPTION
    A data loss prevention policy can keep Copilot away from labeled files, or from prompts with sensitive data. This
    test runs the Maester check CIS.M365.3.2.3 and gives its verdict.

    A pass does not show that files are protected: the check accepts any enforced rule with a condition on sensitive
    information and an action that restricts Copilot, even one that only stops web search (RestrictWebGrounding).
    #>
    [MaesterTest(
        Id             = 'MP.DEXPO.1006',
        Title          = 'Data loss prevention policy for Microsoft 365 Copilot',
        Product        = 'purview',
        RelatedProduct = 'microsoft-365',
        Feature        = 'data-loss-prevention',
        Area           = 'data-protection',
        ResourceType   = 'Tenant',
        Severity       = 'Medium',
        Mitre          = ('T1213.002', 'T1530'),
        Service        = 'SecurityCompliance',
        License        = 'EXCHANGE_DLP',
        Author         = 'julien-ly'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $check = @{
        Id     = 'CIS.M365.3.2.3'
        Passed = 'The Maester check reads a policy for Copilot as covering all users. This does not show that files are protected: see the README.'
    }
    Invoke-MtDexpoBuiltInCheck @check
}
