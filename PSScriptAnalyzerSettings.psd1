@{
    Severity     = @('Error', 'Warning')
    ExcludeRules = @(
        # Some helpers return lists and say so (Get-RbWslDistros, Get-RbInstalledProgramNames).
        'PSUseSingularNouns',
        # Step scripts and helpers keep one parameter shape even where a parameter goes unused.
        'PSReviewUnusedParameter'
    )
}
