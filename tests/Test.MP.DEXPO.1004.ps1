function Test-MtDexpoPublicGroup {
    <#
    .SYNOPSIS
    Reports CIS.M365.1.2.1: the public Microsoft 365 groups of the tenant.

    .DESCRIPTION
    Any employee can join a public Microsoft 365 group without asking its owner, and open what it shares. This test runs
    the Maester check CIS.M365.1.2.1. A pass requires at least one group and a known visibility for each group.

    ApprovedGroups, the parameter of that check for the groups that are public on purpose, needs Maester 3.1.0 or later.
    #>
    [MaesterTest(
        Id             = 'MP.DEXPO.1004',
        Title          = 'Public Microsoft 365 groups',
        Product        = 'microsoft-365',
        RelatedProduct = 'entra',
        Feature        = 'teams-and-groups',
        Area           = 'data-protection',
        ResourceType   = 'Group',
        Severity       = 'Medium',
        Mitre          = 'T1213.002',
        Service        = 'Graph',
        Permission     = 'Graph:Scope:Directory.Read.All',
        Author         = 'julien-ly'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $check = @{
        Id             = 'CIS.M365.1.2.1'
        Passed         = 'No Microsoft 365 group is public, except those the organization has approved. This says nothing about the sites that were opened in another way.'
        LaterParameter = 'ApprovedGroups'
        LaterText      = '`ApprovedGroups` needs Maester 3.1.0 or later: with this version, the test fails on every public group, and declaring it ends the test in Error.'
        GroupNote      = $true
    }
    Invoke-MtDexpoBuiltInCheck @check
}
