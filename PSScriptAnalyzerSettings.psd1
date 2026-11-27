@{
    Severity     = @('Error', 'Warning')
    ExcludeRules = @(
        # Double-click wrapper prints a single red line in the entry script.
        'PSAvoidUsingWriteHost'
        # File changes are gated once, by Invoke-DeusExFix's -WhatIf.
        'PSUseShouldProcessForStateChangingFunctions'
    )
}
