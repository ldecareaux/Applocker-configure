Set-StrictMode -Version Latest

function Export-PolicyPackage {
    param(
        [Parameter(Mandatory)]
        [pscustomobject]$Project,

        [Parameter(Mandatory)]
        [pscustomobject]$Build,

        [Parameter(Mandatory)]
        [object[]]$ValidationResults,

        [Parameter(Mandatory)]
        [string]$OutputRoot,

        [string]$LogFile
    )

    $packageDirectory = Join-Path $OutputRoot ('{0}-{1}-{2}' -f $Project.ProjectName, $Build.PolicyType, (Get-TimestampString))
    $artifactsDirectory = Join-Path $packageDirectory 'Artifacts'
    $reportsDirectory = Join-Path $packageDirectory 'Reports'
    $projectDirectory = Join-Path $packageDirectory 'Project'
    $deploymentDirectory = Join-Path $packageDirectory 'Deployment'

    foreach ($directory in @($packageDirectory, $artifactsDirectory, $reportsDirectory, $projectDirectory, $deploymentDirectory)) {
        if (-not (Test-Path -LiteralPath $directory)) {
            New-Item -Path $directory -ItemType Directory -Force | Out-Null
        }
    }

    if ($Build.PolicyType -eq 'AppLocker' -and $Build.Xml) {
        $targetPath = Join-Path $artifactsDirectory 'AppLockerPolicy.xml'
        Set-Content -LiteralPath $targetPath -Value $Build.Xml -Encoding UTF8
        $Build.XmlPath = $targetPath
    }

    if ($Build.PolicyType -eq 'WDAC') {
        if ($Build.XmlPath -and (Test-Path -LiteralPath $Build.XmlPath)) {
            Copy-Item -LiteralPath $Build.XmlPath -Destination (Join-Path $artifactsDirectory 'WDACPolicy.xml') -Force
        }

        if ($Build.BinaryPath -and (Test-Path -LiteralPath $Build.BinaryPath)) {
            Copy-Item -LiteralPath $Build.BinaryPath -Destination (Join-Path $artifactsDirectory 'WDACPolicy.cip') -Force
        }

        if ($Build.ManifestPath -and (Test-Path -LiteralPath $Build.ManifestPath)) {
            Copy-Item -LiteralPath $Build.ManifestPath -Destination (Join-Path $artifactsDirectory 'WDACRuleManifest.json') -Force
        }

        if ($Build.BuildScriptPath -and (Test-Path -LiteralPath $Build.BuildScriptPath)) {
            Copy-Item -LiteralPath $Build.BuildScriptPath -Destination (Join-Path $deploymentDirectory 'Build-WDACPolicy.ps1') -Force
        }
    }

    $summary = Export-PolicyReports -Project $Project -Build $Build -ValidationResults $ValidationResults -OutputDirectory $reportsDirectory
    $deploymentGuidance = New-DeploymentGuidance -Project $Project -Build $Build
    Set-Content -LiteralPath (Join-Path $deploymentDirectory 'DeploymentGuide.md') -Value $deploymentGuidance -Encoding UTF8

    Save-JsonFile -InputObject $Project -Path (Join-Path $projectDirectory 'ProjectSession.json')
    if ($Build) {
        Save-JsonFile -InputObject $Build -Path (Join-Path $projectDirectory 'BuildResult.json')
    }

    $Project.LastExport = [pscustomobject]@{
        PackageDirectory = $packageDirectory
        ExportedOn = Get-Date
    }

    Write-ApplicationLog -Message "Exported policy package to $packageDirectory" -LogFile $LogFile

    return [pscustomobject]@{
        PackageDirectory = $packageDirectory
        ArtifactsDirectory = $artifactsDirectory
        ReportsDirectory = $reportsDirectory
        DeploymentDirectory = $deploymentDirectory
        Summary = $summary
    }
}

Export-ModuleMember -Function *-*
