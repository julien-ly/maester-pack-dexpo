function Test-MtDexpoFileLabel {
    <#
    .SYNOPSIS
    Reports MT.1173, sensitivity labels are published for files, and reads who gets them.

    .DESCRIPTION
    Copilot honors the sensitivity label of a file, and what it writes from the file can inherit it, where supported.
    That takes labels that people can put on files. This test runs the Maester check MT.1173, which says whether such a label is published.

    MT.1173 does not read who the label policy is for: one published for a single account passes. So when it passes, this
    test reads it. It passes only when one policy publishes a label for files to the whole company: ExchangeLocation is All,
    with no exception, no adaptive scope and no administrative unit. Otherwise the result is Investigate, with the numbers
    of each policy: the accounts and groups are not named.
    #>
    [MaesterTest(
        Id             = 'MP.DEXPO.1005',
        Title          = 'Sensitivity labels published for files',
        Product        = 'purview',
        RelatedProduct = 'microsoft-365',
        Feature        = 'information-protection',
        Area           = 'data-protection',
        ResourceType   = 'Tenant',
        Severity       = 'Low',
        Service        = 'SecurityCompliance',
        Author         = 'julien-ly'
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $check = Get-MtDexpoBuiltInResult -Id 'MT.1173'
    if (-not $check) { return $null }
    $verdict = "Result of the Maester check **MT.1173**: $($check.Result.ToLowerInvariant())."
    if ($check.Result -ne 'Passed') {
        $detail = Get-MtDexpoResultDetail -Text ("$verdict`n`n$($check.Body)".Trim())
        if ($check.Result -eq 'Investigate') { Add-MtTestResultDetail -Investigate @detail } else { Add-MtTestResultDetail @detail }
        return $false
    }

    $scope = @()
    try { $scope = @(Get-MtDexpoLabelScope) } catch { Write-Verbose "Who gets the labels was not read: $($_.Exception.Message)" }
    if ($scope.Count -eq 0) {
        Add-MtTestResultDetail -Investigate -Result "A sensitivity label for files is published, but who gets it was not read. So this is not a pass.`n`n$verdict This check does not read who gets the labels."
        return $false
    }

    $table = "$(Format-MtDexpoLabelScope -Scope $scope)`n`nThe table holds numbers, not the names of the accounts and groups. A group counts as one, whatever its size. Not read: Security & Compliance did not return the property. ModernGroupLocationException, which Microsoft reserves for internal use, is not counted: a policy where it holds values is not read in full."
    if (@($scope | Where-Object IsEveryone).Count -gt 0) {
        $detail = Get-MtDexpoResultDetail -Text "A sensitivity label for files is published to the whole company. This does not show that files carry one.`n`n$table`n`n$verdict`n`n$($check.Body)".Trim()
        Add-MtTestResultDetail @detail
        return $true
    }
    $unread = @($scope | Where-Object { -not $_.IsRead }).Count
    if ($unread -gt 0) {
        $detail = Get-MtDexpoResultDetail -Text "A sensitivity label for files is published, but **no single policy was confirmed to cover all users**: $(if ($scope.Count -eq 1) { 'the policy was' } else { "$unread of the $($scope.Count) policies $(if ($unread -gt 1) { 'were' } else { 'was' })" }) not read in full.`n`n$table`n`n$verdict This check does not read who gets the labels."
        Add-MtTestResultDetail -Investigate @detail
        return $false
    }
    $detail = Get-MtDexpoResultDetail -Text "A sensitivity label for files is published, but **no label policy gives it to the whole company by itself**. Several policies can cover everyone together: the test does not add them up.`n`n$table`n`n$verdict This check does not read who gets the labels."
    Add-MtTestResultDetail -Investigate @detail
    $false
}
