Set-StrictMode -Version Latest

function New-PolicySummaryReport {
    param(
        [Parameter(Mandatory)]
        [pscustomobject]$Project,

        [Parameter(Mandatory)]
        [pscustomobject]$Build,

        [object[]]$ValidationResults
    )

    $allowedApps = @($Project.Applications | Where-Object { $_.CurrentState -eq 'Allow' })
    $blockedApps = @($Project.Applications | Where-Object { $_.CurrentState -eq 'Block' })
    $warnings = @($ValidationResults | Where-Object { $_.Severity -eq 'Warning' } | Select-Object -ExpandProperty Message)
    $errors = @($ValidationResults | Where-Object { $_.Severity -eq 'Error' } | Select-Object -ExpandProperty Message)

    return [pscustomobject]@{
        ProjectName = $Project.ProjectName
        GeneratedOn = Get-Date
        PolicyType = $Build.PolicyType
        PolicyMode = $Build.PolicyMode
        AssignmentScope = $Build.AssignmentScope
        EnforcementScope = $Build.EnforcementScope
        AllowedCount = $allowedApps.Count
        BlockedCount = $blockedApps.Count
        AllowedApps = $allowedApps
        BlockedApps = $Build.BlockedApps
        ValidationResults = $ValidationResults
        Warnings = $warnings
        Errors = $errors
        BuildNotes = $Build.BuildNotes
    }
}

function Export-PolicyReports {
    param(
        [Parameter(Mandatory)]
        [pscustomobject]$Project,

        [Parameter(Mandatory)]
        [pscustomobject]$Build,

        [Parameter(Mandatory)]
        [object[]]$ValidationResults,

        [Parameter(Mandatory)]
        [string]$OutputDirectory
    )

    if (-not (Test-Path -LiteralPath $OutputDirectory)) {
        New-Item -Path $OutputDirectory -ItemType Directory -Force | Out-Null
    }

    $summary = New-PolicySummaryReport -Project $Project -Build $Build -ValidationResults $ValidationResults
    $blockedApps = @($Build.BlockedApps)
    $applications = @($Project.Applications)

    Save-JsonFile -InputObject $summary -Path (Join-Path $OutputDirectory 'PolicySummary.json')
    Save-JsonFile -InputObject $blockedApps -Path (Join-Path $OutputDirectory 'BlockedApps.json')
    Save-JsonFile -InputObject $applications -Path (Join-Path $OutputDirectory 'Applications.json')

    $applications | Export-Csv -Path (Join-Path $OutputDirectory 'Applications.csv') -NoTypeInformation -Encoding UTF8
    $blockedApps | Export-Csv -Path (Join-Path $OutputDirectory 'BlockedApps.csv') -NoTypeInformation -Encoding UTF8
    $ValidationResults | Export-Csv -Path (Join-Path $OutputDirectory 'ValidationResults.csv') -NoTypeInformation -Encoding UTF8

    return $summary
}

Export-ModuleMember -Function *-*
