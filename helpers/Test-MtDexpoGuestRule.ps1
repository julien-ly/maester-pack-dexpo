function Test-MtDexpoGuestRule {
    <#
    .SYNOPSIS
    Reads the rule of a dynamic group and returns whether it takes in a guest: $true, $false, or $null when the rule does not say.

    .DESCRIPTION
    The rule is read, never the name of the group. It is evaluated for two guests: an enabled account whose userType is
    Guest and whose user principal name holds #EXT#, and the same account without #EXT#, which a guest can have. A
    condition on anything else, such as a department, can be true or false for a guest, so it gives no answer by itself:

    - 'All Users' and user.objectId -ne null take guests in;
    - user.userType -eq "Member" keeps them out, as long as the rest of the rule does not let them in another way;
    - user.department -eq "Sales" does not say.

    The rule takes guests in when it takes in the guest with #EXT#. It keeps them out only when it keeps out both guests.
    -contains and -notContains compare text, -match and -notMatch read a regular expression: a value finds #EXT# only
    under the rules of its operator.

    .LINK
    https://learn.microsoft.com/entra/identity/users/groups-dynamic-membership
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        # The membershipRule of the group, as Microsoft Graph returns it.
        [Parameter()]
        [AllowNull()]
        [AllowEmptyString()]
        [string] $Rule
    )

    if ([string]::IsNullOrWhiteSpace($Rule)) { return $null }
    # The rule that Microsoft Entra ID writes for its own group of all users.
    if ($Rule.Trim() -match '^All Users$') { return $true }

    try { $tree = Get-MtDexpoRuleTree -Rule $Rule } catch {
        Write-Verbose "The membership rule was not understood: $($_.Exception.Message)"
        return $null
    }
    $marked = Test-MtDexpoRuleNode -Node $tree -Guest 'Marked'
    $unmarked = Test-MtDexpoRuleNode -Node $tree -Guest 'Unmarked'
    if ($marked -eq $true) { return $true }
    if ($marked -eq $false -and $unmarked -eq $false) { return $false }
    $null
}

function Get-MtDexpoRuleTree {
    <#
    .SYNOPSIS
    Reads a membership rule into its parts, and throws when the rule cannot be read in full.

    .DESCRIPTION
    One reader for every use of a rule: Test-MtDexpoGuestRule evaluates the parts, and Format-MtDexpoRule writes them
    without their values. A quote inside a quoted value is escaped with a backtick, as Microsoft documents it. A part
    of the text that is not a word, a quoted value or a sign, such as a quote that is not closed, stops the reading.

    Each part has a Kind: Or and And (Parts, Words), Not (Word, Inner), Group (Inner) and Condition (Property,
    Operator, OperatorText, Shape, Values, Inner, Offset). Shape is Single, List or Inner, for the condition of -any and
    -all. Offset is the -plus or -minus that can follow system.now.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        # The rule, as Microsoft Entra ID returns it.
        [Parameter(Mandatory)]
        [string] $Rule
    )

    $pattern = '"(?:[^"`]|`.)*"|''(?:[^''`]|`.)*''|[()\[\],]|[^\s()\[\],"'']+'
    $tokens = [string[]]@([regex]::Matches($Rule, $pattern) | ForEach-Object { $_.Value })
    if (([regex]::Replace($Rule, $pattern, '')).Trim()) { throw 'A part of the rule is neither a word, a value nor a sign.' }
    $reader = @{ Tokens = $tokens; Index = 0 }
    $tree = Read-MtDexpoRuleAlternative -Reader $reader
    if ($reader.Index -ne $reader.Tokens.Count) { throw 'The rule goes on after its end.' }
    $tree
}

function Read-MtDexpoRuleToken {
    <#
    .SYNOPSIS
    Returns the next word of a membership rule, and moves past it unless -Peek is set.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        # The rule being read.
        [Parameter(Mandatory)]
        [hashtable] $Reader,

        # Look at the word without moving past it.
        [Parameter()]
        [switch] $Peek,

        # Return the word as it is written, with its dash.
        [Parameter()]
        [switch] $Raw
    )

    if ($Reader.Index -ge $Reader.Tokens.Count) {
        if ($Peek) { return '' }
        throw 'The rule ends too early.'
    }
    $token = $Reader.Tokens[$Reader.Index]
    if (-not $Peek) { $Reader.Index++ }
    if ($Raw) { return $token }
    # Operators can be written with a hyphen, a dash, or neither.
    $token -replace '^[‒-―−]', '-'
}

function Read-MtDexpoRuleAlternative {
    <#
    .SYNOPSIS
    Reads the parts of a membership rule joined by -or.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        # The rule being read.
        [Parameter(Mandatory)]
        [hashtable] $Reader
    )

    $parts = [System.Collections.Generic.List[object]]::new()
    $words = [System.Collections.Generic.List[string]]::new()
    $parts.Add((Read-MtDexpoRuleConjunction -Reader $Reader))
    while ((Read-MtDexpoRuleToken -Reader $Reader -Peek -Raw) -match '^[-‒-―−]?or$') {
        $words.Add((Read-MtDexpoRuleToken -Reader $Reader -Raw))
        $parts.Add((Read-MtDexpoRuleConjunction -Reader $Reader))
    }
    if ($parts.Count -eq 1) { return $parts[0] }
    [pscustomobject]@{ Kind = 'Or'; Parts = $parts.ToArray(); Words = $words.ToArray() }
}

function Read-MtDexpoRuleConjunction {
    <#
    .SYNOPSIS
    Reads the parts of a membership rule joined by -and.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        # The rule being read.
        [Parameter(Mandatory)]
        [hashtable] $Reader
    )

    $parts = [System.Collections.Generic.List[object]]::new()
    $words = [System.Collections.Generic.List[string]]::new()
    $parts.Add((Read-MtDexpoRuleTerm -Reader $Reader))
    while ((Read-MtDexpoRuleToken -Reader $Reader -Peek -Raw) -match '^[-‒-―−]?and$') {
        $words.Add((Read-MtDexpoRuleToken -Reader $Reader -Raw))
        $parts.Add((Read-MtDexpoRuleTerm -Reader $Reader))
    }
    if ($parts.Count -eq 1) { return $parts[0] }
    [pscustomobject]@{ Kind = 'And'; Parts = $parts.ToArray(); Words = $words.ToArray() }
}

function Read-MtDexpoRuleTerm {
    <#
    .SYNOPSIS
    Reads one term of a membership rule: a negation, a part between parentheses, or a condition.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        # The rule being read.
        [Parameter(Mandatory)]
        [hashtable] $Reader
    )

    $first = Read-MtDexpoRuleToken -Reader $Reader -Raw
    if ($first -match '^[-‒-―−]?not$') {
        return [pscustomobject]@{ Kind = 'Not'; Word = $first; Inner = (Read-MtDexpoRuleTerm -Reader $Reader) }
    }
    if ($first -eq '(') {
        $inner = Read-MtDexpoRuleAlternative -Reader $Reader
        if ((Read-MtDexpoRuleToken -Reader $Reader) -ne ')') { throw 'A parenthesis is not closed.' }
        return [pscustomobject]@{ Kind = 'Group'; Inner = $inner }
    }
    # A property such as user.department, assignedPlan.capabilityStatus, or _ inside -any and -all.
    if ($first -notmatch '^(?:_|[A-Za-z]\w*(?:\.\w+)+)$') { throw 'A condition does not start with a property.' }

    $operatorText = Read-MtDexpoRuleToken -Reader $Reader -Raw
    $operator = $operatorText -replace '^[-‒-―−]', ''
    if ($operator -notmatch '^(eq|ne|startsWith|notStartsWith|endsWith|notEndsWith|contains|notContains|match|notMatch|in|notIn|le|ge|any|all)$') { throw "The operator $operator is not known." }

    $condition = [pscustomobject]@{ Kind = 'Condition'; Property = $first; Operator = $operator; OperatorText = $operatorText; Shape = 'Single'; Values = @(); Inner = $null; Offset = $null }
    $value = Read-MtDexpoRuleToken -Reader $Reader -Raw
    if ($operator -in 'any', 'all') {
        # The condition of -any and -all is a rule of its own, between parentheses.
        if ($value -ne '(') { throw "-$operator is not followed by a parenthesis." }
        $condition.Shape = 'Inner'
        $condition.Inner = Read-MtDexpoRuleAlternative -Reader $Reader
        if ((Read-MtDexpoRuleToken -Reader $Reader) -ne ')') { throw 'A parenthesis is not closed.' }
        return $condition
    }
    if ($value -in '(', '[') {
        $close = if ($value -eq '(') { ')' } else { ']' }
        $values = [System.Collections.Generic.List[string]]::new()
        $value = Read-MtDexpoRuleToken -Reader $Reader -Raw
        while ($value -ne $close) {
            if ($value -in '(', ')', '[', ']', ',') { throw 'A list holds a sign where a value is expected.' }
            $values.Add($value)
            $value = Read-MtDexpoRuleToken -Reader $Reader -Raw
            if ($value -eq ',') { $value = Read-MtDexpoRuleToken -Reader $Reader -Raw }
            elseif ($value -ne $close) { throw 'A list is not closed.' }
        }
        $condition.Shape = 'List'
        $condition.Values = $values.ToArray()
        return $condition
    }
    if ($value -in ')', ']', ',') { throw 'A condition has no value.' }
    $condition.Values = @($value)
    # A date can be counted from now: system.now -plus p1d.
    if ($value -eq 'system.now' -and (Read-MtDexpoRuleToken -Reader $Reader -Peek -Raw) -match '^[-‒-―−]?(?:plus|minus)$') {
        $word = Read-MtDexpoRuleToken -Reader $Reader -Raw
        $condition.Offset = [pscustomobject]@{ Word = $word; Value = (Read-MtDexpoRuleToken -Reader $Reader -Raw) }
    }
    $condition
}

function Test-MtDexpoRuleNode {
    <#
    .SYNOPSIS
    Returns whether a part of a membership rule is true for a guest, or $null when it does not say.

    .DESCRIPTION
    Parts joined by -or: one that is true is enough, and one that does not say leaves doubt. Parts joined by -and: one
    that is false is enough, and one that does not say leaves doubt.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        # A part that Get-MtDexpoRuleTree returned.
        [Parameter(Mandatory)]
        [object] $Node,

        # The guest: Marked, whose user principal name holds #EXT#, or Unmarked.
        [Parameter(Mandatory)]
        [ValidateSet('Marked', 'Unmarked')]
        [string] $Guest
    )

    switch ($Node.Kind) {
        'Or' {
            $parts = @($Node.Parts | ForEach-Object { , (Test-MtDexpoRuleNode -Node $_ -Guest $Guest) })
            if ($parts -contains $true) { return $true }
            if (@($parts | Where-Object { $null -eq $_ }).Count -gt 0) { return $null }
            return $false
        }
        'And' {
            $parts = @($Node.Parts | ForEach-Object { , (Test-MtDexpoRuleNode -Node $_ -Guest $Guest) })
            if ($parts -contains $false) { return $false }
            if (@($parts | Where-Object { $null -eq $_ }).Count -gt 0) { return $null }
            return $true
        }
        'Not' {
            $inner = Test-MtDexpoRuleNode -Node $Node.Inner -Guest $Guest
            if ($null -eq $inner) { return $null }
            return -not $inner
        }
        'Group' { return Test-MtDexpoRuleNode -Node $Node.Inner -Guest $Guest }
        'Condition' {
            # The condition of -any and -all reads another object, such as a plan: it says nothing of the guest.
            if ($Node.Shape -eq 'Inner') { return $null }
            return Test-MtDexpoRuleCondition -Property $Node.Property -Operator $Node.Operator -Value $Node.Values -Guest $Guest
        }
    }
    $null
}

function Test-MtDexpoRuleCondition {
    <#
    .SYNOPSIS
    Returns whether one condition of a membership rule is true for a guest, or $null when it does not say.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        # The property the condition reads, such as user.userType.
        [Parameter(Mandatory)]
        [string] $Property,

        # The operator, without its hyphen.
        [Parameter(Mandatory)]
        [string] $Operator,

        # The value, or the values of a list.
        [Parameter()]
        [AllowEmptyCollection()]
        [string[]] $Value = @(),

        # The guest: Marked, whose user principal name holds #EXT#, or Unmarked.
        [Parameter()]
        [ValidateSet('Marked', 'Unmarked')]
        [string] $Guest = 'Marked'
    )

    $isNull = $Value.Count -eq 1 -and $Value[0] -match '^\$?null$'
    $text = @($Value | ForEach-Object { $_.Trim('"', "'") })
    switch ($Property) {
        'user.objectId' { if ($isNull -and $Operator -in 'eq', 'ne') { return $Operator -eq 'ne' } }
        'user.accountEnabled' { if ($Operator -in 'eq', 'ne' -and $text.Count -eq 1 -and $text[0] -in 'true', 'false') { return ($Operator -eq 'eq') -eq ($text[0] -eq 'true') } }
        'user.userType' {
            if ($Operator -in 'eq', 'in') { return $text -contains 'Guest' }
            if ($Operator -in 'ne', 'notIn') { return $text -notcontains 'Guest' }
        }
        'user.userPrincipalName' {
            if ($isNull -and $Operator -in 'eq', 'ne') { return $Operator -eq 'ne' }
            # Text for -contains, a regular expression for -match. Both ignore case. A value that finds #EXT# finds it in
            # the account of the marked guest only.
            $findsMark = $text.Count -eq 1 -and (($Operator -in 'contains', 'notContains' -and $text[0] -match '^#EXT#@?$') -or ($Operator -in 'match', 'notMatch' -and $text[0] -match '^(?:\^?\.\*)?#EXT#@?(?:\.\*\$?)?$'))
            if ($findsMark) { return ($Operator -in 'contains', 'match') -eq ($Guest -eq 'Marked') }
        }
    }
    $null
}
