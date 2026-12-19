function Format-MtDexpoSitePath {
    <#
    .SYNOPSIS
    Writes the address of a site without the name of the tenant, safe for a table of the report.

    .DESCRIPTION
    OneDrive has its own host, so its sites are marked: without the mark, its root would look like the root site. The
    address of a OneDrive names its owner, and is written as it is. When the part that names the owner has another form
    than the one Microsoft documents, the address is not written.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        # The address of the site.
        [Parameter(Mandatory)]
        [string] $Url
    )

    $path = Get-MtDexpoSitePath -Url $Url
    if (Get-MtDexpoOneDriveName -Url $Url) { return $path }
    if ($path -like 'OneDrive ?*' -and $path -ne 'OneDrive /') { return 'OneDrive, address not shown' }
    Format-MtDexpoTenantText -Text $path
}

function Get-MtDexpoSitePath {
    <#
    .SYNOPSIS
    Returns the address of a site without the name of the tenant, as plain text.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        # The address of the site.
        [Parameter(Mandatory)]
        [string] $Url
    )

    $address = [uri]$Url
    "$(if ($address.Host -like '*-my.sharepoint.com') { 'OneDrive ' })$([uri]::UnescapeDataString($address.AbsolutePath))"
}

function Get-MtDexpoOneDriveName {
    <#
    .SYNOPSIS
    Returns the part of the address of a OneDrive that names its owner, such as jane_contoso_com. Empty for another site.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        # The address of the site.
        [Parameter(Mandatory)]
        [string] $Url
    )

    $address = [uri]$Url
    # Letters, digits, underscores and hyphens only: markdown reads nothing in it.
    if ($address.Host -like '*-my.sharepoint.com' -and $address.AbsolutePath -match '^/personal/([a-z0-9_-]*[a-z0-9])/?\z') { $Matches[1] } else { '' }
}
