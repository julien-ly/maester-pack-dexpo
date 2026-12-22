function Invoke-MtDexpoSearch {
    <#
    .SYNOPSIS
    Runs one SharePoint search as the witness and returns its counts, without any file name.

    .DESCRIPTION
    Sends a GET to /_api/search/query. It opens no site, no library and no file, and changes nothing. By default it asks
    for no row: the number of items of each site comes back on its own, through the SPSiteURL refiner.

    Every query carries a random word as an exclusion (NOT). SharePoint can answer a query it has already seen with an
    older answer; a query it has never seen gets a fresh one. No content holds that word, so nothing is removed.

    Returns Total, Sites (Url, Count), Rows and IsPartial.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        # The connection that Connect-MtDexpoWitness kept.
        [Parameter(Mandatory)]
        [object] $State,

        # The query, in the Keyword Query Language.
        [Parameter(Mandatory)]
        [string] $Query,

        # The largest number of sites to count.
        [Parameter()]
        [ValidateRange(1, 500)]
        [int] $MaximumSites = 500,

        # The properties to return for each row. Without any, no row is asked for.
        [Parameter()]
        [string[]] $Property = @(),

        # The first row to return.
        [Parameter()]
        [ValidateRange(0, 50000)]
        [int] $StartRow = 0,

        # The results kept for this run, which hold the waiting budget.
        [Parameter()]
        [object] $Run
    )

    $unique = 'expo' + [guid]::NewGuid().ToString('N').Substring(0, 16)
    $parts = [System.Collections.Generic.List[string]]::new()
    $parts.Add("querytext='$([uri]::EscapeDataString("$Query NOT $unique".Replace("'", "''")))'")
    $parts.Add('trimduplicates=false')
    $parts.Add("clienttype='ContentSearchRegular'")
    $parts.Add("properties='$([uri]::EscapeDataString('EnableDynamicGroups:true'))'")
    if ($Property.Count -gt 0) {
        $parts.Add('rowlimit=500')
        $parts.Add("startrow=$StartRow")
        $parts.Add("selectproperties='$([uri]::EscapeDataString($Property -join ','))'")
        # The order Microsoft gives for reading page after page: the default one repeats some rows and misses others.
        $parts.Add("sortlist='$([uri]::EscapeDataString('[DocId]:ascending'))'")
    } else {
        $parts.Add('rowlimit=0')
        $parts.Add("refiners='$([uri]::EscapeDataString("SPSiteURL(filter=$MaximumSites/0/*)"))'")
    }
    $address = "$($State.SharePointUrl)/_api/search/query?$($parts -join '&')"

    $answer = Invoke-MtDexpoRequest -State $State -Address $address -Run $Run
    $result = $answer.PrimaryQueryResult
    if (-not $result -or -not $result.RelevantResults) { throw 'Microsoft Search returned an answer without results.' }
    if ($null -eq $result.RelevantResults.TotalRows) { throw 'Microsoft Search did not return a count (TotalRows).' }

    $rows = foreach ($row in @($result.RelevantResults.Table.Rows | Where-Object { $_ })) {
        $cells = @{}
        foreach ($cell in $row.Cells) { $cells[[string]$cell.Key] = $cell.Value }
        $cells
    }
    $sites = foreach ($refiner in @($result.RefinementResults.Refiners | Where-Object { $_ -and $_.Name -eq 'SPSiteURL' })) {
        foreach ($entry in @($refiner.Entries | Where-Object { $_ })) {
            [pscustomobject]@{ Url = ([string]$entry.RefinementValue).TrimEnd('/'); Count = [long]$entry.RefinementCount }
        }
    }
    $partial = @(@($answer.Properties) + @($result.RelevantResults.Properties) | Where-Object { $_ -and $_.Key -eq 'IsPartial' -and [string]$_.Value -eq 'true' })

    [pscustomobject]@{
        Total     = [long]$result.RelevantResults.TotalRows
        Sites     = @($sites)
        Rows      = @($rows)
        IsPartial = $partial.Count -gt 0
    }
}

function Invoke-MtDexpoRequest {
    <#
    .SYNOPSIS
    Sends one GET to the tenant's SharePoint with the witness's token, and waits when SharePoint asks for it.
    #>
    [CmdletBinding()]
    param(
        # The connection that Connect-MtDexpoWitness kept.
        [Parameter(Mandatory)]
        [object] $State,

        # The full address, which starts with the tenant's SharePoint address.
        [Parameter(Mandatory)]
        [string] $Address,

        # The results kept for this run, which hold the waiting budget.
        [Parameter()]
        [object] $Run
    )

    if (-not $Address.StartsWith("$($State.SharePointUrl)/", [System.StringComparison]::OrdinalIgnoreCase)) { throw 'The witness only sends requests to the SharePoint of its own tenant.' }

    # The waits share the budget of the run with the reads of sites: as long as SharePoint asks, within that budget.
    if (-not $Run) { $Run = @{ IsThrottled = $false; WaitedSeconds = 0 } }
    for ($attempt = 1; ; $attempt++) {
        Assert-MtDexpoSharePointGo -Run $Run
        try { $token = Get-MtDexpoWitnessToken -State $State } catch {
            Write-Verbose "The witness token could not be obtained for the search: $($_.Exception.GetBaseException().Message)"
            $failure = [InvalidOperationException]::new((Get-MtDexpoRefusal -Reason 'WitnessToken'))
            $failure.Data['DexpoWitnessToken'] = $true
            throw $failure
        }
        $headers = @{ Authorization = "Bearer $($token.AccessToken)"; Accept = 'application/json;odata=nometadata' }
        try {
            # No redirection: the token goes to this address and to no other.
            return Invoke-RestMethod -Uri $Address -Method Get -Headers $headers -MaximumRedirection 0 -TimeoutSec 100 -ErrorAction Stop
        } catch {
            $status = [int](Get-MtDexpoHttpStatus -ErrorRecord $_)
            if ($status -in 429, 503 -and (Wait-MtDexpoThrottle -ErrorRecord $_ -Run $Run -Attempt $attempt)) { continue }
            if ($status -in 429, 503) { throw "Microsoft Search did not answer the witness (HTTP $status). $(Get-MtDexpoThrottleNote -Run $Run)" }
            # The message of the error stays out of the result: it can hold an address or an account.
            throw "Microsoft Search did not answer the witness ($(Get-MtDexpoErrorCategory -ErrorRecord $_))."
        }
    }
}
