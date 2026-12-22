function Add-MtDexpoExposedSitePage {
    <#
    .SYNOPSIS
    Adds the page "Exposed sites" to the Maester report: every site that the witness finds, that is open
    to the whole company, read or deduced from its public group, or that has something shared with it below the site level.

    .DESCRIPTION
    The results of MP.DEXPO.1001 and 1002 show the first 25 sites. This page lists them all, once each, with what both
    tests know: how many documents the witness finds, what permissions and access restrictions the site has, its
    signals, owner, label and last change.

    MP.DEXPO.1002 adds it. When SharePoint is not connected, MP.DEXPO.1001 does, with the documents only. The page holds
    no script and no link, and no file name. Maester leaves it out of a report made with -RedactUserIdentity.
    #>
    [CmdletBinding()]
    param(
        # The results kept for this run.
        [Parameter(Mandatory)]
        [object] $Run,

        # The number of days without a change before a site is considered stale.
        [Parameter(Mandatory)]
        [int] $StaleDays,

        # The sentence that says how many sites were not read, and why.
        [Parameter()]
        [AllowEmptyString()]
        [string] $NotReadText = ''
    )

    $rows = @(Get-MtDexpoExposedSite -Run $Run -StaleDays $StaleDays)
    if ($rows.Count -eq 0) { return }
    Add-MtReportAttachment -Name 'Exposed sites' -Content (ConvertTo-MtDexpoExposedSiteHtml -Row $rows -Run $Run -NotReadText $NotReadText)
}

function Get-MtDexpoExposedSite {
    <#
    .SYNOPSIS
    Returns the sites of both tests, once each, with the most signals first.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        # The results kept for this run.
        [Parameter(Mandatory)]
        [object] $Run,

        # The number of days without a change before a site is considered stale.
        [Parameter(Mandatory)]
        [int] $StaleDays
    )

    $sites = @{}
    if ($Run.Found) { foreach ($site in $Run.Found.Sites) { $sites[(Get-MtDexpoSiteKey -Url $site.Url)] = [pscustomobject]@{ Url = $site.Url; Documents = [long]$site.Documents; DocumentsKnown = -not ($site.PSObject.Properties['DocumentsKnown'] -and $site.DocumentsKnown -eq $false); IsFound = $true } } }
    foreach ($key in @($Run.Openings.Keys)) {
        if (($Run.Openings[$key].Openings.Count -eq 0 -and $Run.Openings[$key].Below.Count -eq 0 -and $Run.Openings[$key].Unknown.Count -eq 0) -or $sites.ContainsKey($key)) { continue }
        $sites[$key] = [pscustomobject]@{ Url = $Run.Catalog[$key].Url; Documents = [long]0; IsFound = $false }
    }
    $public = @{}
    $unknown = @{}
    if ($Run.Catalog) {
        foreach ($key in $Run.Catalog.Keys) {
            if (Test-MtDexpoPublicSite -Entry $Run.Catalog[$key] -Run $Run) { $public[$key] = $true }
            elseif (Test-MtDexpoPublicSite -Entry $Run.Catalog[$key] -Run $Run -UnknownVisibility) { $unknown[$key] = $true }
        }
    }
    foreach ($key in @($public.Keys) + @($unknown.Keys)) { if (-not $sites.ContainsKey($key)) { $sites[$key] = [pscustomobject]@{ Url = $Run.Catalog[$key].Url; Documents = [long]0; IsFound = $false } } }
    $searchComplete = $Run.Found -and -not $Run.Found.IsPartial -and -not $Run.Found.LimitReached

    $leftOut = @(if ($Run.Found) { $Run.Found.LeftOut | Where-Object { $_.Url } | ForEach-Object { Get-MtDexpoSiteKey -Url $_.Url } })
    $rows = foreach ($site in $sites.Values) {
        $reason = $null
        $fact = $null
        $key = Get-MtDexpoSiteKey -Url $site.Url
        $isLeftOut = $key -in $leftOut
        if ($Run.Catalog) {
            # The reason is read first: it decides whether guests count as a signal.
            $reason = Get-MtDexpoSiteReason -Url $site.Url -Run $Run
            $opening = $Run.Openings[$key]
            # A site over the limit has no result of its own, and is not read one by one.
            $fact = Get-MtDexpoSiteFact -Url $site.Url -Run $Run -StaleDays $StaleDays -FromList:(-not $site.IsFound -and -not $isLeftOut -and (Test-MtDexpoFromList -Url $site.Url -Run $Run))
            $reason += Format-MtDexpoNotFound -IsOpen ($public.ContainsKey($key) -or ($opening -and $opening.Openings.Count -gt 0)) -IsSearched $searchComplete -IsFound ($site.IsFound -or $isLeftOut) -Fact $fact
        }
        [pscustomobject]@{ Url = $site.Url; Documents = $site.Documents; DocumentsKnown = $site.DocumentsKnown -ne $false; IsFound = $site.IsFound; IsLeftOut = $isLeftOut; IsPublic = $public.ContainsKey($key); IsFoundOpen = $public.ContainsKey($key) -and (Get-MtDexpoWitnessAccess -Entry $Run.Catalog[$key] -Run $Run) -eq 'Found'; Reason = $reason; Fact = $fact; Order = if ($fact) { (-@($fact.Signals).Count) } else { 0 } }
    }
    $rows | Sort-Object Order, @{ Expression = 'Documents'; Descending = $true }, Url
}

function ConvertTo-MtDexpoExposedSiteHtml {
    <#
    .SYNOPSIS
    Writes the page "Exposed sites" as one HTML file, without script and without link.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        # The sites, from Get-MtDexpoExposedSite.
        [Parameter(Mandatory)]
        [object[]] $Row,

        # The results kept for this run.
        [Parameter(Mandatory)]
        [object] $Run,

        # The sentence that says how many sites were not read, and why.
        [Parameter()]
        [AllowEmptyString()]
        [string] $NotReadText = ''
    )

    $hasReason = [bool]$Run.Catalog
    $hasSearch = [bool]$Run.Found
    $found = @($Row | Where-Object IsFound).Count
    $read = @($Run.Openings.Values | Where-Object Status -EQ 'Read')
    $unresolved = @($read | Where-Object { $_.Unknown.Count -and -not $_.Openings.Count }).Count
    $openRows = if ($hasReason) { @($Row | Where-Object { $Run.Openings[(Get-MtDexpoSiteKey -Url $_.Url)].Openings.Count -gt 0 }) } else { @() }
    $open = $openRows.Count
    $byGroup = @($openRows | Where-Object { @($Run.Openings[(Get-MtDexpoSiteKey -Url $_.Url)].Openings | Where-Object { $_.Kind -in 'Everyone', 'EveryoneExceptExternal' }).Count -eq 0 }).Count
    $openText = if ($byGroup -eq 0) { 'open to the whole company' } elseif ($byGroup -eq $open) { "open to a group that holds $($Run.WholeCompanyPercent)% or more of the active members" } else { "open, $byGroup of them to a group that holds $($Run.WholeCompanyPercent)% or more of the active members and the others to the whole company" }
    $below = if ($hasReason) { @($Row | Where-Object { $Run.Openings[(Get-MtDexpoSiteKey -Url $_.Url)].Openings.Count -eq 0 -and $Run.Openings[(Get-MtDexpoSiteKey -Url $_.Url)].Below.Count -gt 0 }).Count } else { 0 }

    $public = @($Row | Where-Object IsPublic)
    $witnessFound = @($public | Where-Object IsFoundOpen).Count

    $facts = @(
        if ($NotReadText) { "<li><b>$(ConvertTo-MtDexpoHtmlText -Text $NotReadText)</b></li>" }
        if ($hasSearch) { "<li><b>$found</b> found by the witness with Microsoft Search. The number of documents is an order of magnitude.</li>" }
        if ($hasReason -and $read.Count -eq 0) { '<li>No site permissions were read.</li>' }
        elseif ($hasReason) {
            "<li>Sites with permissions read: <b>$($read.Count)</b>. Of these, <b>$open</b> $openText by their permissions.</li>"
            if ($unresolved) { "<li>Sites where an unresolved permission could still grant access: <b>$unresolved</b>.</li>" }
        }
        if ($public.Count -gt 0) { "<li>$((Format-MtDexpoPublicCount -Found $witnessFound -Unconfirmed ($public.Count - $witnessFound) -IsMore:($open -gt 0)) -replace '^\d+', '<b>$0</b>')</li>" }
        if ($below) { "<li><b>$below</b> with something shared with $(Format-MtDexpoWideHolder -Entry @($Row | ForEach-Object { $Run.Openings[(Get-MtDexpoSiteKey -Url $_.Url)] } | Where-Object { $_ -and $_.Openings.Count -eq 0 } | ForEach-Object { $_.Below }) -WholeCompanyPercent $Run.WholeCompanyPercent) below the site level.</li>" }
        if ($hasSearch -and $Run.Found.LeftOut.Count -gt 0) { "<li>Sites of the witness that are left out: $($Run.Found.LeftOut.Count).</li>" }
        if ($hasReason) { '<li>RCD is Restricted Content Discovery. On a site that has it, Microsoft leaves the content out of organization-wide search and of Copilot, but not out of a search started from the site, nor out of a document already open. Permissions stay the same. An empty RCD cell means not turned on, or not returned by SharePoint. Not read means that a limit was reached first, or that SharePoint asked to slow down, or that the details of the site were unavailable.</li>'
            '<li>RAC is restricted access control. It and information barriers can restrict access even when a permission grants it. Not read means the setting was unavailable. Not set means SharePoint returned an empty string for the information barriers mode.</li>' }
    )
    $limit = if ($hasReason) { 'Not read: sharing links, subsites that have permissions of their own, and OneDrive. A site that is not listed can still be open in one of these ways.' }
    elseif ($Run.SharePoint) { 'The list of sites was unavailable, so the page shows only search results.' }
    else { 'SharePoint Online was not connected, so the page does not say why a site is open.' }

    $head = @('Site') + @(if ($hasSearch) { 'Documents found by the witness' }) + @(if ($hasReason) { 'What the permissions show', 'RCD', 'RAC', 'Information barriers mode', 'Signals', 'Owner', 'Label', 'Last change' })
    $lines = foreach ($item in $Row) {
        $cells = @("<th scope=`"row`">$(ConvertTo-MtDexpoHtmlText -Text (Get-MtDexpoSitePath -Url $item.Url))</th>")
        if ($hasSearch) {
            # Not found is an answer only when the search was complete: otherwise the site may be past its limit.
            $amount = if ($item.IsLeftOut) { '<span class="quiet">Left out</span>' } elseif (-not $item.IsFound -and ($Run.Found.IsPartial -or $Run.Found.LimitReached)) { '<span class="quiet">Unknown</span>' } elseif (-not $item.IsFound) { '<span class="quiet">Not found</span>' } else { ConvertTo-MtDexpoHtmlText -Text (Format-MtDexpoDocuments -Site $item) }
            $cells += "<td class=`"number`">$amount</td>"
        }
        if ($hasReason) {
            $signals = if ($item.Fact.Signals.Count -gt 0) { @($item.Fact.Signals | ForEach-Object { "<span class=`"signal`">$(ConvertTo-MtDexpoHtmlText -Text $_)</span>" }) -join ' ' } elseif (-not $item.Fact.DetailsRead) { '<span class="quiet">Not read</span>' } else { '<span class="quiet">None</span>' }
            $cells += "<td class=`"reason`">$(ConvertTo-MtDexpoHtmlText -Text $item.Reason)</td><td>$(ConvertTo-MtDexpoHtmlText -Text $item.Fact.Rcd)</td><td>$(ConvertTo-MtDexpoHtmlText -Text $item.Fact.Rac)</td><td>$(ConvertTo-MtDexpoHtmlText -Text $item.Fact.InformationBarriersMode)</td><td>$signals</td>"
            $cells += "<td class=`"owner`">$(ConvertTo-MtDexpoHtmlText -Text $item.Fact.Owner)</td><td>$(ConvertTo-MtDexpoHtmlText -Text $item.Fact.Label)</td><td class=`"date`">$($item.Fact.LastChange)</td>"
        }
        "<tr>$($cells -join '')</tr>"
    }

    @"
<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Exposed sites</title>
<style>
:root { color-scheme: light; }
body { margin: 0; padding: 24px; font: 14px/1.5 "Segoe UI", system-ui, sans-serif; color: #1f2430; background: #fff; }
h1 { margin: 0 0 4px; font-size: 22px; line-height: 1.3; }
p, ul { max-width: 78ch; margin: 0 0 12px; }
ul { padding-left: 20px; }
.quiet { color: #5c6475; }
.table { overflow-x: auto; border: 1px solid #dde1ea; border-radius: 6px; }
table { width: 100%; border-collapse: collapse; }
th, td { padding: 8px 12px; text-align: left; vertical-align: top; border-top: 1px solid #e8ebf1; overflow-wrap: anywhere; }
thead th { border-top: 0; background: #f4f6fa; font-weight: 600; overflow-wrap: normal; }
tbody th { min-width: 150px; font-weight: 600; }
.reason { min-width: 220px; }
.owner { min-width: 130px; }
.number, .date { white-space: nowrap; }
.signal { display: inline-block; margin: 0 4px 4px 0; padding: 0 8px; border-radius: 10px; background: #fdf0d5; color: #6b4300; font-size: 13px; white-space: nowrap; }
@media print { body { padding: 0; } .table { border: 0; } thead { display: table-header-group; } tr { break-inside: avoid; } }
</style>
</head>
<body>
<h1>Exposed sites</h1>
<p>$($Row.Count) site$(if ($Row.Count -gt 1) { 's' }), $(if ($hasReason) { 'with the most signals first' } else { 'with the most documents first' }). A site in this list is not a fault by itself: its owner decides who should see it.</p>
<ul>
$($facts -join "`n")
</ul>
<p class="quiet">$limit</p>
<div class="table">
<table>
<thead><tr>$(($head | ForEach-Object { "<th scope=`"col`">$_</th>" }) -join '')</tr></thead>
<tbody>
$($lines -join "`n")
</tbody>
</table>
</div>
</body>
</html>
"@
}

function ConvertTo-MtDexpoHtmlText {
    <#
    .SYNOPSIS
    Writes a text of the tenant so that a page shows it as text, never as HTML.

    .DESCRIPTION
    An account inside the text is set apart from the characters next to it first, as in the results
    (Format-MtDexpoTenantText).
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        # The text.
        [Parameter(Mandatory)]
        [AllowNull()]
        [AllowEmptyString()]
        [string] $Text
    )

    $Text = Add-MtDexpoAccountSpace -Text $Text -Strict
    $Text -replace '&', '&amp;' -replace '<', '&lt;' -replace '>', '&gt;' -replace '"', '&quot;' -replace "'", '&#39;'
}

function Format-MtDexpoHiddenSite {
    <#
    .SYNOPSIS
    Writes how many sites a table does not show, where the whole list is, and why a report made with -RedactUserIdentity
    does not have it. Empty when the table shows every site.

    .DESCRIPTION
    A test cannot tell how the report of its run will be made, so the sentence is true in both reports.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        # How many sites the result holds.
        [Parameter(Mandatory)]
        [int] $Count,

        # How many of them the table shows.
        [Parameter(Mandatory)]
        [int] $Shown,

        # Whether MP.DEXPO.1002 adds the page, and not the test that asks.
        [Parameter()]
        [switch] $FromOpenSite
    )

    $hidden = $Count - $Shown
    if ($hidden -le 0) { return '' }
    $where = if ($FromOpenSite) { "If the run includes MP.DEXPO.1002 and produces a report, the page ""Exposed sites"" lists them all. Without MP.DEXPO.1002 in the run, the report shows only these $Shown." } else { 'If the run produces a report, the page "Exposed sites" lists them all.' }
    "`n`n**$hidden site$(if ($hidden -gt 1) { 's are' } else { ' is' }) not shown**: the table stops at $Shown. $where A report made with ``-RedactUserIdentity`` does not have this page, because Maester cannot replace the names in it: the whole list is in the report made without it.`n"
}
