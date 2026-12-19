function Format-MtDexpoRule {
    <#
    .SYNOPSIS
    Returns a membership rule with each of its values replaced by "…": its properties, operators and parentheses stay.

    .DESCRIPTION
    A value of a rule can name a person, by a name, an account, an employee ID, an object ID or a date. The report never
    shows them, masked or not. The rule is read by the same reader as Test-MtDexpoGuestRule, and written again from its
    parts: properties, operators, parentheses, lists, and the words true, false, null and system.now, which name no
    one. Every other value becomes "…", with or without quotes. A rule that cannot be read in full is not shown at all.

    .EXAMPLE
    Format-MtDexpoRule -Rule '(user.accountEnabled -eq true) -and (user.displayName -ne "Jane Doe")'

    Returns '(user.accountEnabled -eq true) -and (user.displayName -ne "…")'.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        # The rule, as Microsoft Entra ID returns it.
        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [string] $Rule
    )

    if ([string]::IsNullOrWhiteSpace($Rule)) { return '' }
    if ($Rule.Trim() -match '^All Users$') { return 'All Users' }
    if ($Rule.Trim() -match '^Direct Reports for\s+"[^"`]*"$') { return 'Direct Reports for "…"' }
    try { $tree = Get-MtDexpoRuleTree -Rule $Rule } catch {
        Write-Verbose "The membership rule was not read in full: $($_.Exception.Message)"
        return 'Rule not shown: it could not be read in full'
    }
    ConvertTo-MtDexpoRuleText -Node $tree
}

function ConvertTo-MtDexpoRuleText {
    <#
    .SYNOPSIS
    Writes a part of a membership rule again, without its values.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        # A part that Get-MtDexpoRuleTree returned.
        [Parameter(Mandatory)]
        [object] $Node
    )

    switch ($Node.Kind) {
        { $_ -in 'Or', 'And' } {
            $text = ConvertTo-MtDexpoRuleText -Node $Node.Parts[0]
            for ($i = 1; $i -lt $Node.Parts.Count; $i++) { $text += " $($Node.Words[$i - 1]) $(ConvertTo-MtDexpoRuleText -Node $Node.Parts[$i])" }
            return $text
        }
        'Not' { return "$($Node.Word) $(ConvertTo-MtDexpoRuleText -Node $Node.Inner)" }
        'Group' { return "($(ConvertTo-MtDexpoRuleText -Node $Node.Inner))" }
        'Condition' {
            $value = switch ($Node.Shape) {
                'Inner' { "($(ConvertTo-MtDexpoRuleText -Node $Node.Inner))" }
                'List' { "[$((@($Node.Values) | ForEach-Object { Format-MtDexpoRuleValue -Value $_ }) -join ',')]" }
                default { Format-MtDexpoRuleValue -Value $Node.Values[0] }
            }
            if ($Node.Offset) { $value += " $($Node.Offset.Word) $(Format-MtDexpoRuleValue -Value $Node.Offset.Value)" }
            return "$($Node.Property) $($Node.OperatorText) $value"
        }
    }
    throw "A part of the rule has no known kind."
}

function Format-MtDexpoRuleValue {
    <#
    .SYNOPSIS
    Returns a value of a membership rule as the report shows it: true, false, null and system.now as they are, "…" for
    any other.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        # The value, as the rule writes it.
        [Parameter(Mandatory)]
        [string] $Value
    )

    if ($Value -match '^(?:\$?(?:true|false|null)|system\.now)$') { $Value } else { '"…"' }
}
