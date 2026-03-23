Set-StrictMode -Version Latest

function Get-WDACRuleLevel {
    param(
        [Parameter(Mandatory)]
        [pscustomobject]$Application
    )

    switch ($Application.RuleTypeUsed) {
        'Publisher' { return 'FilePublisher' }
        'Hash' { return 'Hash' }
        default { return 'FilePath' }
    }
}

function Get-WDACRuleSpecs {
    param(
        [Parameter(Mandatory)]
        [pscustomobject]$Project
    )

    $specs = foreach ($application in $Project.Applications) {
        if ($Project.Settings.PolicyMode -eq 'DenyList' -and $application.CurrentState -ne 'Block') {
            continue
        }

        if ($Project.Settings.PolicyMode -eq 'AllowList' -and $application.CurrentState -eq 'NotConfigured') {
            continue
        }

        [pscustomobject]@{
            Name = $application.Name
            Path = $application.Path
            Action = if ($application.CurrentState -eq 'Block') { 'Block' } else { 'Allow' }
            Level = (Get-WDACRuleLevel -Application $application)
            Fallback = if ($application.RuleTypeUsed -eq 'Publisher') { @('SignedVersion', 'Publisher', 'Hash') } elseif ($application.RuleTypeUsed -eq 'Path') { @('Hash') } else { @() }
            RuleTypeUsed = $application.RuleTypeUsed
            Publisher = $application.Publisher
        }
    }

    return @($specs)
}

function Get-WDACDefaultBasePolicyPath {
    if (-not (Test-IsWindowsPlatform)) {
        return $null
    }

    $examplePolicyRoot = Join-Path $env:windir 'schemas\CodeIntegrity\ExamplePolicies'
    $allowAll = Join-Path $examplePolicyRoot 'AllowAll.xml'
    if (Test-Path -LiteralPath $allowAll) {
        return $allowAll
    }

    return $null
}

function New-WDACBuildScript {
    param(
        [Parameter(Mandatory)]
        [pscustomobject]$Project,

        [Parameter(Mandatory)]
        [string]$ManifestPath,

        [Parameter(Mandatory)]
        [string]$OutputDirectory
    )

    $script = @"
param(
    [string]`$ManifestPath = '$ManifestPath',
    [string]`$OutputDirectory = '$OutputDirectory'
)

Set-StrictMode -Version Latest
`$ErrorActionPreference = 'Stop'

if (-not (Get-Command -Name 'New-CIPolicyRule' -ErrorAction SilentlyContinue)) {
    throw 'WDAC authoring cmdlets are required on the build workstation.'
}

`$manifest = Get-Content -LiteralPath `$ManifestPath -Raw -Encoding UTF8 | ConvertFrom-Json -Depth 32
if (-not (Test-Path -LiteralPath `$OutputDirectory)) {
    New-Item -Path `$OutputDirectory -ItemType Directory -Force | Out-Null
}

`$rules = @()
foreach (`$rule in `$manifest.RuleSpecs) {
    if (-not `$rule.Path -or -not (Test-Path -LiteralPath `$rule.Path -PathType Leaf)) {
        Write-Warning ('Skipping missing file: {0}' -f `$rule.Path)
        continue
    }

    `$params = @{
        Level = `$rule.Level
        DriverFilePath = `$rule.Path
    }

    if (`$rule.Action -eq 'Block') {
        `$params['Deny'] = `$true
    }

    if (`$rule.Fallback.Count -gt 0 -and `$rule.Level -ne 'Hash') {
        `$params['Fallback'] = `$rule.Fallback
    }

    `$rules += New-CIPolicyRule @params
}

if (`$rules.Count -eq 0) {
    throw 'No WDAC rules could be materialized from the manifest.'
}

`$xmlPath = Join-Path `$OutputDirectory 'WDACPolicy.xml'
Merge-CIPolicy -PolicyPaths `$manifest.BasePolicyPaths -OutputFilePath `$xmlPath -Rules `$rules
Set-CiPolicyIdInfo -FilePath `$xmlPath -PolicyName `$manifest.PolicyName -ResetPolicyID

if (Get-Command -Name 'Set-RuleOption' -ErrorAction SilentlyContinue) {
    if (`$manifest.EnforcementMode -eq 'AuditOnly') {
        Set-RuleOption -FilePath `$xmlPath -Option 3
    }
    else {
        Set-RuleOption -FilePath `$xmlPath -Option 3 -Delete
        Set-RuleOption -FilePath `$xmlPath -Option 9
        Set-RuleOption -FilePath `$xmlPath -Option 10
    }
}

if (Get-Command -Name 'ConvertFrom-CIPolicy' -ErrorAction SilentlyContinue) {
    `$binaryPath = Join-Path `$OutputDirectory 'WDACPolicy.cip'
    ConvertFrom-CIPolicy `$xmlPath `$binaryPath
    Write-Host ('Binary policy: {0}' -f `$binaryPath)
}

Write-Host ('WDAC XML: {0}' -f `$xmlPath)
"@

    return $script
}

function Invoke-WDACNativeCompilation {
    param(
        [Parameter(Mandatory)]
        [pscustomobject[]]$RuleSpecs,

        [Parameter(Mandatory)]
        [string[]]$BasePolicyPaths,

        [Parameter(Mandatory)]
        [string]$OutputDirectory,

        [Parameter(Mandatory)]
        [string]$PolicyName,

        [Parameter(Mandatory)]
        [ValidateSet('AuditOnly', 'Enforce')]
        [string]$EnforcementMode
    )

    if (-not (Test-IsWindowsPlatform)) {
        throw 'WDAC native compilation requires Windows.'
    }

    foreach ($commandName in @('New-CIPolicyRule', 'Merge-CIPolicy', 'Set-CiPolicyIdInfo')) {
        if (-not (Test-CommandAvailable -Name $commandName)) {
            throw "Missing required WDAC cmdlet: $commandName"
        }
    }

    if (-not (Test-Path -LiteralPath $OutputDirectory)) {
        New-Item -Path $OutputDirectory -ItemType Directory -Force | Out-Null
    }

    $rules = @()
    $warnings = @()

    foreach ($ruleSpec in $RuleSpecs) {
        if (-not $ruleSpec.Path -or -not (Test-Path -LiteralPath $ruleSpec.Path -PathType Leaf)) {
            $warnings += "Skipped WDAC rule for missing file: $($ruleSpec.Path)"
            continue
        }

        $parameters = @{
            Level = $ruleSpec.Level
            DriverFilePath = $ruleSpec.Path
        }

        if ($ruleSpec.Action -eq 'Block') {
            $parameters['Deny'] = $true
        }

        if ($ruleSpec.Fallback.Count -gt 0 -and $ruleSpec.Level -ne 'Hash') {
            $parameters['Fallback'] = $ruleSpec.Fallback
        }

        $rules += New-CIPolicyRule @parameters
    }

    if ($rules.Count -eq 0) {
        throw 'No WDAC rule objects could be built from the selected applications.'
    }

    $xmlPath = Join-Path $OutputDirectory 'WDACPolicy.xml'
    Merge-CIPolicy -PolicyPaths $BasePolicyPaths -OutputFilePath $xmlPath -Rules $rules
    Set-CiPolicyIdInfo -FilePath $xmlPath -PolicyName $PolicyName -ResetPolicyID

    if (Test-CommandAvailable -Name 'Set-RuleOption') {
        if ($EnforcementMode -eq 'AuditOnly') {
            Set-RuleOption -FilePath $xmlPath -Option 3
        }
        else {
            Set-RuleOption -FilePath $xmlPath -Option 3 -Delete
            Set-RuleOption -FilePath $xmlPath -Option 9
            Set-RuleOption -FilePath $xmlPath -Option 10
        }
    }

    $binaryPath = $null
    if (Test-CommandAvailable -Name 'ConvertFrom-CIPolicy') {
        $binaryPath = Join-Path $OutputDirectory 'WDACPolicy.cip'
        ConvertFrom-CIPolicy $xmlPath $binaryPath
    }

    $policyXml = Get-Content -LiteralPath $xmlPath -Raw -Encoding UTF8
    $policyId = $null
    try {
        [xml]$xmlDocument = $policyXml
        $policyId = $xmlDocument.SiPolicy.PolicyID
    }
    catch {
    }

    return [pscustomobject]@{
        XmlPath = $xmlPath
        Xml = $policyXml
        BinaryPath = $binaryPath
        PolicyId = $policyId
        Warnings = $warnings
    }
}

function New-WDACPolicyDefinition {
    param(
        [Parameter(Mandatory)]
        [pscustomobject]$Project,

        [string]$WorkingDirectory,

        [string]$LogFile
    )

    $ruleSpecs = Get-WDACRuleSpecs -Project $Project
    $warnings = @()
    $basePolicies = @()

    if ($Project.Settings.WDACBasePolicyPath) {
        $basePolicies += $Project.Settings.WDACBasePolicyPath
    }
    elseif ($Project.Settings.PolicyMode -eq 'DenyList') {
        $defaultBase = Get-WDACDefaultBasePolicyPath
        if ($defaultBase) {
            $basePolicies += $defaultBase
        }
    }

    if ($Project.Settings.PolicyMode -eq 'AllowList' -and $basePolicies.Count -eq 0) {
        $warnings += 'WDAC allow-list mode requires an explicit base policy path so platform and dependency trust remains intentional.'
    }

    if ($Project.Settings.PolicyMode -eq 'DenyList' -and $basePolicies.Count -eq 0) {
        $warnings += 'AllowAll.xml was not found automatically. Provide a WDAC base policy path before compiling a production deny-list policy.'
    }

    $working = if ($WorkingDirectory) { $WorkingDirectory } else { $env:TEMP }
    $manifestPath = Join-Path $working 'WDACRuleManifest.json'
    $buildScriptPath = Join-Path $working 'Build-WDACPolicy.ps1'

    $manifest = [pscustomobject]@{
        PolicyName = $Project.ProjectName
        PolicyType = 'WDAC'
        PolicyMode = $Project.Settings.PolicyMode
        EnforcementMode = $Project.Settings.EnforcementMode
        BasePolicyPaths = $basePolicies
        RuleSpecs = $ruleSpecs
        Notes = @(
            'WDAC is enforced at machine scope.',
            'Deployment assignment can target device groups, but enforcement remains device-wide after policy application.'
        )
    }

    Save-JsonFile -InputObject $manifest -Path $manifestPath
    Set-Content -LiteralPath $buildScriptPath -Value (New-WDACBuildScript -Project $Project -ManifestPath $manifestPath -OutputDirectory $working) -Encoding UTF8

    $nativeBuild = $null
    if ((Test-IsWindowsPlatform) -and (Test-CommandAvailable -Name 'New-CIPolicyRule') -and ($basePolicies.Count -gt 0)) {
        try {
            $nativeBuild = Invoke-WDACNativeCompilation `
                -RuleSpecs $ruleSpecs `
                -BasePolicyPaths $basePolicies `
                -OutputDirectory $working `
                -PolicyName $Project.ProjectName `
                -EnforcementMode $Project.Settings.EnforcementMode
        }
        catch {
            $warnings += "Native WDAC compilation failed: $($_.Exception.Message)"
            Write-ApplicationLog -Message "WDAC native compilation failed: $($_.Exception.Message)" -Level 'WARN' -LogFile $LogFile
        }
    }
    else {
        $warnings += 'Native WDAC authoring cmdlets or base policy inputs are unavailable on this host. The export includes a manifest and build script for a supported Windows authoring workstation.'
    }

    $blockedApps = @($Project.Applications | Where-Object { $_.CurrentState -eq 'Block' } | ForEach-Object {
        [pscustomobject]@{
            Name = $_.Name
            Path = $_.Path
            Publisher = $_.Publisher
            PolicyType = 'WDAC'
            RuleType = $_.RuleTypeUsed
            IntendedScope = 'Device-wide enforcement after deployment.'
            ReasonForBlock = 'Administrator selected Block.'
        }
    })

    return [pscustomobject]@{
        PolicyType = 'WDAC'
        PolicyMode = $Project.Settings.PolicyMode
        AssignmentScope = 'Intune or AD targets devices. WDAC itself is not user-scoped.'
        EnforcementScope = 'Machine-wide'
        Manifest = $manifest
        ManifestPath = $manifestPath
        BuildScriptPath = $buildScriptPath
        Xml = if ($nativeBuild) { $nativeBuild.Xml } else { $null }
        XmlPath = if ($nativeBuild) { $nativeBuild.XmlPath } else { $null }
        BinaryPath = if ($nativeBuild) { $nativeBuild.BinaryPath } else { $null }
        PolicyId = if ($nativeBuild) { $nativeBuild.PolicyId } else { $null }
        Rules = $ruleSpecs
        Warnings = @($warnings + $(if ($nativeBuild) { $nativeBuild.Warnings } else { @() }))
        BlockedApps = $blockedApps
        BuildNotes = @(
            'Publisher-based WDAC rules are preferred, then hash, then path, matching Microsoft guidance for maintainability and safety.',
            'Deny policies in WDAC are best started as device-scoped deny-lists merged with an allow baseline such as AllowAll.xml or an approved enterprise base policy.',
            'Strict WDAC allow-list mode should be piloted only after audit data and dependency analysis.'
        )
    }
}

Export-ModuleMember -Function *-*
