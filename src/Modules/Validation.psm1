Set-StrictMode -Version Latest

function Test-ProjectPreflight {
    param(
        [Parameter(Mandatory)]
        [pscustomobject]$Project
    )

    $results = New-Object System.Collections.Generic.List[object]
    $environment = Get-EnvironmentFacts

    if (-not $environment.IsWindows) {
        $results.Add((New-OperationResult -Severity 'Error' -Category 'Platform' -Message 'This application is designed for Windows. Non-Windows hosts can only use demo data and offline editing.' -Recommendation 'Run the UI and final export on a Windows authoring workstation.'))
    }

    if (-not $environment.IsAdministrator) {
        $results.Add((New-OperationResult -Severity 'Warning' -Category 'Privileges' -Message 'The current session is not elevated. Some discovery sources and final policy deployment actions require Administrator rights.' -Recommendation 'Run PowerShell elevated for live discovery, all-user packaged app inventory, and local validation.'))
    }

    if ($Project.Applications.Count -eq 0) {
        $results.Add((New-OperationResult -Severity 'Warning' -Category 'Discovery' -Message 'No applications are currently loaded.' -Recommendation 'Run discovery or load a saved session before exporting a policy.'))
    }

    if ($Project.Settings.PolicyType -eq 'AppLocker') {
        $target = Resolve-GroupTarget -Name $Project.Settings.AppLockerTargetName -Sid $Project.Settings.AppLockerTargetSid
        if (-not $target.Sid) {
            $results.Add((New-OperationResult -Severity 'Error' -Category 'AppLockerTarget' -Message 'AppLocker target identity could not be resolved to a SID.' -Recommendation 'Provide a well-known SID, a built-in group SID, or resolve the AD group on a domain-joined authoring workstation.'))
        }
    }

    if ($Project.Settings.PolicyType -eq 'WDAC') {
        if ($Project.Settings.PolicyMode -eq 'AllowList' -and -not $Project.Settings.WDACBasePolicyPath) {
            $results.Add((New-OperationResult -Severity 'Error' -Category 'WDACBasePolicy' -Message 'WDAC allow-list mode requires a base policy path.' -Recommendation 'Provide an approved enterprise WDAC base policy XML before exporting allow-list mode.'))
        }

        if (-not $environment.WDACSupported) {
            $results.Add((New-OperationResult -Severity 'Error' -Category 'WDACSupport' -Message 'The operating system does not appear to support WDAC/App Control for Business authoring or deployment.' -Recommendation 'Use a supported Windows 10/11 Enterprise or Windows Server authoring device.'))
        }
    }

    $blockedCount = @($Project.Applications | Where-Object { $_.CurrentState -eq 'Block' }).Count
    if ($blockedCount -gt 25) {
        $results.Add((New-OperationResult -Severity 'Warning' -Category 'PolicyRisk' -Message "The project currently blocks $blockedCount items." -Recommendation 'Review deny-heavy policies carefully and pilot in AuditOnly before broad rollout.'))
    }

    $unsafePathRules = @(
        $Project.Applications | Where-Object {
            $_.CurrentState -ne 'NotConfigured' -and
            $_.RuleTypeUsed -eq 'Path' -and
            $_.Path -match '\\Users\\|\\Temp\\|\\AppData\\Local\\Temp\\'
        }
    )

    if ($unsafePathRules.Count -gt 0) {
        $results.Add((New-OperationResult -Severity 'Warning' -Category 'PathRules' -Message 'One or more selected items would rely on path rules under user or temp locations.' -Recommendation 'Prefer Publisher or Hash rules for portable, enterprise-safe enforcement.'))
    }

    return $results.ToArray()
}

function Test-AppLockerPolicyXml {
    param(
        [Parameter(Mandatory)]
        [string]$Xml
    )

    $results = New-Object System.Collections.Generic.List[object]

    try {
        [xml]$document = $Xml
    }
    catch {
        $results.Add((New-OperationResult -Severity 'Error' -Category 'AppLockerXml' -Message "AppLocker XML parsing failed: $($_.Exception.Message)" -Recommendation 'Rebuild the policy and inspect malformed rule content.'))
        return @($results)
    }

    if ($document.DocumentElement.Name -ne 'AppLockerPolicy') {
        $results.Add((New-OperationResult -Severity 'Error' -Category 'AppLockerXml' -Message 'AppLocker XML root element is not AppLockerPolicy.' -Recommendation 'Re-export the policy.'))
    }

    $ruleIds = @()
    foreach ($rule in $document.SelectNodes('//FilePathRule|//FileHashRule|//FilePublisherRule')) {
        if ($rule.Id) {
            $ruleIds += $rule.Id
        }
    }

    $duplicateRuleGroups = @($ruleIds | Group-Object | Where-Object { $_.Count -gt 1 })
    if ($duplicateRuleGroups.Count -gt 0) {
        $results.Add((New-OperationResult -Severity 'Error' -Category 'AppLockerXml' -Message 'Duplicate rule identifiers were detected.' -Recommendation 'Rebuild the policy to regenerate unique IDs.'))
    }

    if ($results.Count -eq 0) {
        $results.Add((New-OperationResult -Severity 'Info' -Category 'AppLockerXml' -Message 'AppLocker XML parsed successfully.' -Recommendation 'Proceed to test deployment in AuditOnly or a pilot OU/device group.'))
    }

    return $results.ToArray()
}

function Test-WDACPolicyArtifacts {
    param(
        [pscustomobject]$Build
    )

    $results = New-Object System.Collections.Generic.List[object]

    if ($Build.Xml) {
        try {
            [xml]$document = $Build.Xml
            if ($document.DocumentElement.Name -ne 'SiPolicy') {
                $results.Add((New-OperationResult -Severity 'Error' -Category 'WDACXml' -Message 'WDAC XML root element is not SiPolicy.' -Recommendation 'Rebuild on a supported Windows authoring workstation.'))
            }
            else {
                $results.Add((New-OperationResult -Severity 'Info' -Category 'WDACXml' -Message 'WDAC XML parsed successfully.' -Recommendation 'Pilot the resulting XML/CIP on a device collection before wide assignment.'))
            }
        }
        catch {
            $results.Add((New-OperationResult -Severity 'Error' -Category 'WDACXml' -Message "WDAC XML parsing failed: $($_.Exception.Message)" -Recommendation 'Recompile from the manifest on a supported Windows workstation.'))
        }
    }
    else {
        $results.Add((New-OperationResult -Severity 'Warning' -Category 'WDACCompilation' -Message 'Deployable WDAC XML was not compiled on this host.' -Recommendation 'Use the exported Build-WDACPolicy.ps1 and manifest on a Windows authoring workstation with WDAC cmdlets installed.'))
    }

    if (-not $Build.BinaryPath) {
        $results.Add((New-OperationResult -Severity 'Warning' -Category 'WDACBinary' -Message 'WDAC binary policy (.cip) was not generated.' -Recommendation 'Run ConvertFrom-CIPolicy during the build step on Windows when binary deployment is required.'))
    }

    return $results.ToArray()
}

function Invoke-ProjectValidation {
    param(
        [Parameter(Mandatory)]
        [pscustomobject]$Project,

        [pscustomobject]$Build
    )

    $results = New-Object System.Collections.Generic.List[object]
    foreach ($item in (Test-ProjectPreflight -Project $Project)) {
        $results.Add($item)
    }

    if ($Build) {
        if ($Build.PolicyType -eq 'AppLocker' -and $Build.Xml) {
            foreach ($item in (Test-AppLockerPolicyXml -Xml $Build.Xml)) {
                $results.Add($item)
            }
        }

        if ($Build.PolicyType -eq 'WDAC') {
            foreach ($item in (Test-WDACPolicyArtifacts -Build $Build)) {
                $results.Add($item)
            }
        }
    }

    return $results.ToArray()
}

Export-ModuleMember -Function *-*
