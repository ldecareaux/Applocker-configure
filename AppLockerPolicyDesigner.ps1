[CmdletBinding()]
param(
    [switch]$DemoMode,
    [string]$ProjectPath
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$script:ProjectRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
$moduleRoot = Join-Path $script:ProjectRoot 'src/Modules'

$moduleOrder = @(
    'Common.psm1',
    'Discovery.psm1',
    'AppLockerPolicy.psm1',
    'WDACPolicy.psm1',
    'Validation.psm1',
    'Reporting.psm1',
    'Deployment.psm1',
    'Export.psm1',
    'PolicyEngine.psm1',
    'UiController.psm1'
)

foreach ($moduleName in $moduleOrder) {
    $modulePath = Join-Path $moduleRoot $moduleName
    if (-not (Test-Path -LiteralPath $modulePath)) {
        throw "Required module not found: $modulePath"
    }

    Import-Module -Name $modulePath -Force -DisableNameChecking
}

$environment = Initialize-AppEnvironment -RootPath $script:ProjectRoot
Write-ApplicationLog -Message 'Starting Application Control Policy Designer.' -LogFile $environment.LogFile

Start-PolicyDesignerApplication `
    -RootPath $script:ProjectRoot `
    -Environment $environment `
    -DemoMode:$DemoMode `
    -ProjectPath $ProjectPath
