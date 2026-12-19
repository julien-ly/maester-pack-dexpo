function Format-MtDexpoCount {
    <#
    .SYNOPSIS
    Writes a number of documents as an order of magnitude.

    .DESCRIPTION
    The search index is never exact, so the pack never shows an exact number: 0 is 'none', less than 10 is 'fewer than
    10', up to 99 is rounded to the ten, and from 100 on two digits are kept.

    .EXAMPLE
    Format-MtDexpoCount -Count 1234

    Returns '1,200'.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        # The number of documents.
        [Parameter(Mandatory)]
        [ValidateRange(0, [long]::MaxValue)]
        [long] $Count
    )

    if ($Count -eq 0) { return 'none' }
    if ($Count -lt 10) { return 'fewer than 10' }
    $step = if ($Count -lt 100) { 10 } else { [math]::Pow(10, [math]::Floor([math]::Log10($Count)) - 1) }
    $rounded = [math]::Round($Count / $step, [System.MidpointRounding]::AwayFromZero) * $step
    $rounded.ToString('N0', [System.Globalization.CultureInfo]::InvariantCulture)
}

function Format-MtDexpoDocuments {
    <#
    .SYNOPSIS
    Writes the number of documents of a site as an order of magnitude, or Unknown when the search did not count it.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        # A site with Documents, and DocumentsKnown when the count is not known.
        [Parameter(Mandatory)]
        [object] $Site
    )

    if ($Site.PSObject.Properties['DocumentsKnown'] -and $Site.DocumentsKnown -eq $false) { return 'Unknown' }
    Format-MtDexpoCount -Count ([long]$Site.Documents)
}
