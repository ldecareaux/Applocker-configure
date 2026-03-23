Set-StrictMode -Version Latest

function New-PolicyProject {
    param(
        [string]$ProjectName = 'ApplicationControlProject'
    )

    $environment = Get-EnvironmentFacts
    $timestamp = Get-Date

    return [pscustomobject]@{
        ProjectName = $ProjectName
        CreatedOn = $timestamp
        ModifiedOn = $timestamp
        Environment = $environment
        Settings = [pscustomobject]@{
            PolicyType = 'AppLocker'
            PolicyMode = 'DenyList'
            EnforcementMode = 'AuditOnly'
            AppLockerTargetName = 'Everyone'
            AppLockerTargetSid = 'S-1-1-0'
            WDACBasePolicyPath = $null
            ExportRoot = $null
            Notes = @()
        }
        Applications = @()
        LastDiscoverySummary = $null
        LastValidation = @()
        LastBuild = $null
        LastExport = $null
    }
}

function Update-ProjectApplications {
    param(
        [Parameter(Mandatory)]
        [pscustomobject]$Project,

        [Parameter(Mandatory)]
        [object[]]$Applications,

        [object]$Summary
    )

    $Project.Applications = @($Applications)
    $Project.LastDiscoverySummary = $Summary
    $Project.ModifiedOn = Get-Date
    return $Project
}

function Set-ApplicationAction {
    param(
        [Parameter(Mandatory)]
        [pscustomobject]$Project,

        [Parameter(Mandatory)]
        [string[]]$ApplicationIds,

        [Parameter(Mandatory)]
        [ValidateSet('Allow', 'Block', 'NotConfigured')]
        [string]$Action
    )

    foreach ($application in $Project.Applications) {
        if ($ApplicationIds -contains $application.Id) {
            $application.CurrentState = $Action
            $application.RuleTypeUsed = $application.RecommendedRuleType
        }
    }

    $Project.ModifiedOn = Get-Date
    return $Project
}

function Set-AllApplicationActions {
    param(
        [Parameter(Mandatory)]
        [pscustomobject]$Project,

        [Parameter(Mandatory)]
        [ValidateSet('Allow', 'Block', 'NotConfigured')]
        [string]$Action
    )

    foreach ($application in $Project.Applications) {
        $application.CurrentState = $Action
        $application.RuleTypeUsed = $application.RecommendedRuleType
    }

    $Project.ModifiedOn = Get-Date
    return $Project
}

function Get-BlockedApplications {
    param(
        [Parameter(Mandatory)]
        [pscustomobject]$Project
    )

    return @($Project.Applications | Where-Object { $_.CurrentState -eq 'Block' } | Sort-Object Name, Path)
}

function Invoke-PolicyDryRun {
    param(
        [Parameter(Mandatory)]
        [pscustomobject]$Project
    )

    $results = foreach ($application in $Project.Applications) {
        $expectedOutcome = 'Unchanged'
        $note = $null

        switch ($Project.Settings.PolicyType) {
            'AppLocker' {
                if ($Project.Settings.PolicyMode -eq 'AllowList') {
                    $expectedOutcome = switch ($application.CurrentState) {
                        'Allow' { 'Allowed' }
                        'Block' { 'Blocked' }
                        default { 'BlockedByDefault' }
                    }
                    $note = 'AppLocker allow-list semantics rely on explicit allow rules plus implicit deny for untargeted binaries in configured rule collections.'
                }
                else {
                    $expectedOutcome = if ($application.CurrentState -eq 'Block') { 'Blocked' } else { 'AllowedUnlessOtherPolicyBlocks' }
                    $note = 'Deny-list mode uses safe default-allow baselines plus explicit denies.'
                }
            }
            'WDAC' {
                if ($Project.Settings.PolicyMode -eq 'AllowList') {
                    $expectedOutcome = switch ($application.CurrentState) {
                        'Allow' { 'AllowedIfBasePolicyAlsoAllowsPlatformDependencies' }
                        'Block' { 'Blocked' }
                        default { 'UnknownUntilMergedWithBasePolicy' }
                    }
                    $note = 'WDAC allow-list results depend on the selected base policy and runtime dependencies.'
                }
                else {
                    $expectedOutcome = if ($application.CurrentState -eq 'Block') { 'BlockedMachineWide' } else { 'AllowedUnlessBlockedByAnotherWDACPolicy' }
                    $note = 'WDAC deny-list mode is device-wide even if assigned to a subset of devices through Intune or AD.'
                }
            }
        }

        [pscustomobject]@{
            Name = $application.Name
            Path = $application.Path
            CurrentState = $application.CurrentState
            PolicyType = $Project.Settings.PolicyType
            PolicyMode = $Project.Settings.PolicyMode
            ExpectedOutcome = $expectedOutcome
            Note = $note
        }
    }

    return $results
}

function Invoke-PolicyBuild {
    param(
        [Parameter(Mandatory)]
        [pscustomobject]$Project,

        [string]$WorkingDirectory,

        [string]$LogFile
    )

    $build = switch ($Project.Settings.PolicyType) {
        'AppLocker' {
            New-AppLockerPolicyDefinition -Project $Project -WorkingDirectory $WorkingDirectory -LogFile $LogFile
        }
        'WDAC' {
            New-WDACPolicyDefinition -Project $Project -WorkingDirectory $WorkingDirectory -LogFile $LogFile
        }
        default {
            throw "Unsupported policy type: $($Project.Settings.PolicyType)"
        }
    }

    $build | Add-Member -NotePropertyName DryRun -NotePropertyValue (Invoke-PolicyDryRun -Project $Project) -Force
    $Project.LastBuild = $build
    $Project.ModifiedOn = Get-Date
    return $build
}

Export-ModuleMember -Function *-*
