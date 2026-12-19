function Test-MtDexpoAuditLog {
    <#
    .SYNOPSIS
    Reports CIS.M365.3.1.1: the unified audit log is turned on.

    .DESCRIPTION
    Without unified auditing, the Microsoft 365 audit log cannot show who opened or shared a file, with or without
    Copilot.
    This test runs the Maester check CIS.M365.3.1.1 and gives its verdict.

    The setting is read with Get-AdminAuditLogConfig from an Exchange Online session. When no Exchange Online session
    gives that command, the check is not run and the test is skipped: its answer would not be the setting.
    #>
    [MaesterTest(
        Id             = 'MP.DEXPO.1007',
        Title          = 'Unified audit log',
        Product        = 'purview',
        RelatedProduct = 'microsoft-365',
        Feature        = 'audit',
        Area           = 'logging-and-detection',
        ResourceType   = 'Tenant',
        Severity       = 'High',
        Mitre          = 'T1685.002',
        Service        = 'ExchangeOnline',
        Author         = 'julien-ly'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    if ((Test-MtConnection -Service ExchangeOnline) -and -not (Test-MtDexpoAuditCommand)) {
        Add-MtTestResultDetail -SkippedBecause Custom -SkippedCustomReason 'The audit setting was not read: no Exchange Online session gives Get-AdminAuditLogConfig. The Global Reader role opens it.'
        return $null
    }

    $check = @{
        Id     = 'CIS.M365.3.1.1'
        Passed = 'The unified audit log is turned on. The test does not read the log, or how long it is kept.'
    }
    Invoke-MtDexpoBuiltInCheck @check
}
