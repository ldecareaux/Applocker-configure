Set-StrictMode -Version Latest

function New-DeploymentGuidance {
    param(
        [Parameter(Mandatory)]
        [pscustomobject]$Project,

        [Parameter(Mandatory)]
        [pscustomobject]$Build
    )

    $assignmentSection = @(
        '# Assignment target vs enforcement scope',
        '',
        '- Assignment target is the Intune or AD/GPO scope that receives the policy.',
        '- Enforcement scope is what the OS actually enforces after the policy reaches the endpoint.',
        '- AppLocker can scope individual rules to specific users or groups, but the AppLocker policy is still delivered to the computer.',
        '- WDAC/App Control for Business is enforced device-wide. User-group style selective enforcement is not supported by WDAC in the same way AppLocker supports it.'
    ) -join [Environment]::NewLine

    $intuneSection = switch ($Build.PolicyType) {
        'AppLocker' {
            @(
                '# Intune deployment',
                '',
                '1. Create an Intune custom profile for Windows 10/11 or use Settings Catalog/AppLocker CSP where available.',
                '2. Import the exported AppLocker XML.',
                '3. Assign the Intune profile to device groups. The rule-level user/group filtering occurs inside the AppLocker XML by SID.',
                '4. Start with AuditOnly. Review AppLocker event logs and this tool''s blocked-app report before switching to Enforce.',
                '',
                'Practical targeting note:',
                'AppLocker user/group behavior works inside the XML rules. Intune assignment still targets devices, not users, for the underlying policy object.'
            ) -join [Environment]::NewLine
        }
        'WDAC' {
            @(
                '# Intune deployment',
                '',
                '1. Use the exported WDAC XML/CIP if native compilation succeeded, or run Build-WDACPolicy.ps1 on a Windows authoring workstation first.',
                '2. Deploy through Intune App Control for Business policy or a custom OMA-URI profile, depending on your management design.',
                '3. Assign to device groups only. WDAC enforcement is machine-wide after deployment.',
                '4. Pilot in AuditOnly or in a small device collection before enforced rollout.',
                '',
                'Practical targeting note:',
                'WDAC cannot selectively enforce by user group on a shared device. If user-group differentiation is mandatory, prefer AppLocker for that scenario.'
            ) -join [Environment]::NewLine
        }
    }

    $gpoSection = switch ($Build.PolicyType) {
        'AppLocker' {
            @(
                '# Active Directory / GPO deployment',
                '',
                '1. Import the AppLocker XML into a test GPO using AppLocker policy management or Set-AppLockerPolicy -XmlPolicy <file> -Merge.',
                '2. Link the GPO to a pilot OU or use security filtering/WMI filters as appropriate.',
                '3. Remember that the GPO is computer-scoped, while AppLocker rules can still target user/group SIDs internally.',
                '4. Validate AppIDSvc service behavior and collect AppLocker event log data before enforced rollout.'
            ) -join [Environment]::NewLine
        }
        'WDAC' {
            @(
                '# Active Directory / GPO deployment',
                '',
                '1. Use the compiled WDAC XML/CIP artifacts from the export package.',
                '2. Deploy via approved WDAC rollout process for the enterprise, such as startup scripts, configuration management, or existing base-policy merge workflow.',
                '3. Use OU scoping or security filtering to select which computers receive the deployment.',
                '4. Do not treat OU or group assignment as user-scoped enforcement. Once WDAC is active on the device, the code integrity decisions are machine-wide.'
            ) -join [Environment]::NewLine
        }
    }

    $rollbackSection = @(
        '# Rollback and safety',
        '',
        '- Keep a copy of the previous XML/CIP artifacts before replacing them.',
        '- Pilot deny-heavy policies first.',
        '- For WDAC, maintain an emergency recovery workflow and alternate admin access path before enforced rollout.',
        '- For AppLocker, keep the Application Identity service configuration under change control and review event logs before moving from AuditOnly to Enforce.'
    ) -join [Environment]::NewLine

    return @(
        $assignmentSection,
        '',
        $intuneSection,
        '',
        $gpoSection,
        '',
        $rollbackSection
    ) -join [Environment]::NewLine
}

Export-ModuleMember -Function *-*
