@{
    Severity     = @('Error', 'Warning')
    ExcludeRules = @(
        # Pester test files define helper functions and mocks without approved verbs/help.
        'PSUseDeclaredVarsMoreThanAssignments'
    )
    Rules        = @{
        PSUseCompatibleSyntax = @{
            Enable         = $true
            TargetVersions = @('5.1', '7.4')
        }
    }
}
