function New-MtDexpoPerson {
    <#
    .SYNOPSIS
    Returns a person that a result names: the text to write for this person, and what to record with the result.

    .DESCRIPTION
    A person is always shown by the account, such as jane@contoso.com, and recorded with the account as the display name
    too. In a report made with -RedactUserIdentity, Maester replaces a recorded display name wherever it stands. A name
    such as "Finance" or "Service Desk" is also part of an address or of the name of a group, which would be replaced
    with it. An account is like no other text.

    Text is the account when it can be written as it is, and otherwise the ID.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        # The ID of the person in Microsoft Entra ID, when it is known.
        [Parameter()]
        [AllowEmptyString()]
        [string] $Id,

        # The account: jane@contoso.com, or CONTOSO\jane for an old one.
        [Parameter()]
        [AllowEmptyString()]
        [string] $Account
    )

    $isPrincipalName = $Account -match "^$(Get-MtDexpoAccountPattern)\z"
    $isShown = $isPrincipalName -or $Account -match '^[\p{L}\p{Nd}][\w.-]*\\[\p{L}\p{Nd}][\w.-]*\z'
    # Without an ID, Maester knows a person by the account.
    if (-not $Id -and $isPrincipalName) { $Id = $Account }
    [pscustomobject]@{
        id                = $Id
        displayName       = if ($isShown) { $Account } else { '' }
        userPrincipalName = if ($Account.Contains('@')) { $Account } else { '' }
        Text              = if ($isShown) { $Account } elseif ($Id -as [guid]) { $Id } else { 'Not shown' }
    }
}

function Get-MtDexpoResultDetail {
    <#
    .SYNOPSIS
    Returns the parameters of Add-MtTestResultDetail for a result that holds text of the tenant: the text, and the people
    in it.

    .DESCRIPTION
    Every account in the text is written as it is in the tenant, whether it belongs to the owner of a site or is part of
    the name of a group. Each account is also recorded with the result: Maester replaces the recorded accounts in a
    report made with -RedactUserIdentity.

    The address of a OneDrive holds the account of its owner, with other separators: /personal/jane_contoso_com. This
    form is recorded too.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        # The text of the result, with the values of the tenant already safe for markdown.
        [Parameter(Mandatory)]
        [string] $Text,

        # The sites of the result, with their Url and, when it was read, their Fact.
        [Parameter()]
        [AllowEmptyCollection()]
        [object[]] $Site = @()
    )

    # Accounts are shown as they are in the tenant.
    $written = "(?:\\_|\w)(?:\\[_~!.]|[\w.'+#~!^-])*\\@(?:\\_|[\w-])+(?:\\?\.(?:\\_|[\w-])+)*"
    $plain = [regex]::Replace($Text, $written, [System.Text.RegularExpressions.MatchEvaluator] { param($match) $match.Value.Replace('\', '') }).Replace('\@', '@')
    # Each account stands apart from the text around it.
    $plain = Add-MtDexpoAccountSpace -Text $plain

    $people = @{}
    foreach ($person in @($Site | ForEach-Object { $_.Fact.People })) { if ($person.id -or $person.displayName) { $people["$($person.id)|$($person.displayName)"] = $person } }
    $known = @($people.Values | ForEach-Object { $_.userPrincipalName })
    foreach ($account in @([regex]::Matches($plain, "(?<![\w-])$(Get-MtDexpoAccountPattern)(?![\w-])") | ForEach-Object { $_.Value })) { if ($account -notin $known) { $people["$account|$account"] = New-MtDexpoPerson -Account $account } }
    foreach ($name in @($Site | ForEach-Object { Get-MtDexpoOneDriveName -Url $_.Url })) { if ($name) { $people["|$name"] = [pscustomobject]@{ id = ''; displayName = $name; userPrincipalName = '' } } }

    $detail = @{ Result = $plain }
    if ($people.Count -gt 0) {
        $detail.GraphObjects = @($people.Keys | Sort-Object | ForEach-Object { $people[$_] })
        $detail.GraphObjectType = 'Users'
    }
    $detail
}

function Format-MtDexpoTenantText {
    <#
    .SYNOPSIS
    Writes a text that comes from the tenant, such as the name of a group, a site or a policy, or a membership rule, for
    a result of the report.

    .DESCRIPTION
    Every text of the tenant goes through this function before it enters a result. A rule loses its values
    (Format-MtDexpoRule). An account inside the text is set apart from the characters next to it by a space, so that
    the account stands alone (Add-MtDexpoAccountSpace). The text is then made safe for markdown. Get-MtDexpoResultDetail
    records every account of the result with it.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        # The text, as the tenant returns it.
        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [AllowNull()]
        [string] $Text,

        # The text is a membership rule.
        [Parameter()]
        [switch] $Rule
    )

    if ($Rule) { $Text = Format-MtDexpoRule -Rule $Text }
    Get-MtSafeMarkdown -Text (Add-MtDexpoAccountSpace -Text $Text -Strict)
}

function Add-MtDexpoAccountSpace {
    <#
    .SYNOPSIS
    Puts a space between an account and a character next to it.

    .DESCRIPTION
    Accounts are found anywhere in the text, whatever comes before or after them. With -Strict, any character next to
    an account other than a space gets a space between them, as for a text of the tenant. Without it, only a letter, a
    digit, an underscore or a dash does, so that a sentence keeps its punctuation.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        # The text.
        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [AllowNull()]
        [string] $Text,

        # Any character other than a space, not only a letter, a digit, an underscore or a dash.
        [Parameter()]
        [switch] $Strict
    )

    if (-not $Text) { return [string]$Text }
    # The form of an account. The last part of its domain is made of letters, as every top-level domain is: a dash
    # after it is not part of the account.
    $pattern = "\w[\w.'+#~!^-]*@\w(?:[\w-]*\w)?(?:\.\w(?:[\w-]*\w)?)*\.(?:[A-Za-z]{2,63}|xn--[A-Za-z0-9-]*[A-Za-z0-9])(?![\w-]*\.\w)"
    $out = [System.Text.StringBuilder]::new()
    $last = 0
    foreach ($match in [regex]::Matches($Text, $pattern)) {
        $end = $match.Index + $match.Length
        $null = $out.Append($Text, $last, $match.Index - $last)
        $before = if ($match.Index -gt 0) { $Text[$match.Index - 1] } else { ' ' }
        $after = if ($end -lt $Text.Length) { $Text[$end] } else { ' ' }
        if (Test-MtDexpoAccountNeighbor -Character $before -Strict:$Strict) { $null = $out.Append(' ') }
        $null = $out.Append($match.Value)
        if (Test-MtDexpoAccountNeighbor -Character $after -Strict:$Strict) { $null = $out.Append(' ') }
        $last = $end
    }
    $null = $out.Append($Text, $last, $Text.Length - $last)
    $out.ToString()
}

function Test-MtDexpoAccountNeighbor {
    <#
    .SYNOPSIS
    Returns whether a character next to an account needs a space between them.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        # The character before or after the account.
        [Parameter(Mandatory)]
        [char] $Character,

        # Any character other than a space, not only a letter, a digit, an underscore or a dash.
        [Parameter()]
        [switch] $Strict
    )

    if ($Strict) { return -not [char]::IsWhiteSpace($Character) }
    $Character -eq '-' -or $Character -eq '_' -or [char]::IsLetterOrDigit($Character)
}

function Get-MtDexpoAccountPattern {
    <#
    .SYNOPSIS
    Returns the form of an account, such as jane@contoso.com.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param()

    "\w[\w.'+#~!^-]*@[\w-]+(?:\.[\w-]+)*"
}
