param(
    [string]$ManifestPath = '/home/liam/project/nomma/applocker/cache/WDACRuleManifest.json',
    [string]$OutputDirectory = '/home/liam/project/nomma/applocker/cache'
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

if (-not (Get-Command -Name 'New-CIPolicyRule' -ErrorAction SilentlyContinue)) {
    throw 'WDAC authoring cmdlets are required on the build workstation.'
}

$manifest = Get-Content -LiteralPath $ManifestPath -Raw -Encoding UTF8 | ConvertFrom-Json -Depth 32
if (-not (Test-Path -LiteralPath $OutputDirectory)) {
    New-Item -Path $OutputDirectory -ItemType Directory -Force | Out-Null
}

$rules = @()
foreach ($rule in $manifest.RuleSpecs) {
    if (-not $rule.Path -or -not (Test-Path -LiteralPath $rule.Path -PathType Leaf)) {
        Write-Warning ('Skipping missing file: {0}' -f $rule.Path)
        continue
    }

    $params = @{
        Level = $rule.Level
        DriverFilePath = $rule.Path
    }

    if ($rule.Action -eq 'Block') {
        $params['Deny'] = $true
    }

    if ($rule.Fallback.Count -gt 0 -and $rule.Level -ne 'Hash') {
        $params['Fallback'] = $rule.Fallback
    }

    $rules += New-CIPolicyRule @params
}

if ($rules.Count -eq 0) {
    throw 'No WDAC rules could be materialized from the manifest.'
}

$xmlPath = Join-Path $OutputDirectory 'WDACPolicy.xml'
Merge-CIPolicy -PolicyPaths $manifest.BasePolicyPaths -OutputFilePath $xmlPath -Rules $rules
Set-CiPolicyIdInfo -FilePath $xmlPath -PolicyName $manifest.PolicyName -ResetPolicyID

if (Get-Command -Name 'Set-RuleOption' -ErrorAction SilentlyContinue) {
    if ($manifest.EnforcementMode -eq 'AuditOnly') {
        Set-RuleOption -FilePath $xmlPath -Option 3
    }
    else {
        Set-RuleOption -FilePath $xmlPath -Option 3 -Delete
        Set-RuleOption -FilePath $xmlPath -Option 9
        Set-RuleOption -FilePath $xmlPath -Option 10
    }
}

if (Get-Command -Name 'ConvertFrom-CIPolicy' -ErrorAction SilentlyContinue) {
    $binaryPath = Join-Path $OutputDirectory 'WDACPolicy.cip'
    ConvertFrom-CIPolicy $xmlPath $binaryPath
    Write-Host ('Binary policy: {0}' -f $binaryPath)
}

Write-Host ('WDAC XML: {0}' -f $xmlPath)
