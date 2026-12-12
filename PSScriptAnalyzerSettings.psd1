@{
    Severity     = @('Error', 'Warning')
    ExcludeRules = @(
        # Collector names describe collections (Get-InvPrograms, Get-InvServices).
        'PSUseSingularNouns',
        # Every collector takes the same context parameter, even when it doesn't need it.
        'PSReviewUnusedParameter'
    )
}
