Set-StrictMode -Version Latest

function Get-ObjectPropertyValue {
    param(
        [Parameter(Mandatory)]
        [object]$InputObject,

        [Parameter(Mandatory)]
        [string]$PropertyName
    )

    $property = $InputObject.PSObject.Properties[$PropertyName]
    if ($property) {
        return $property.Value
    }

    return $null
}

function New-InventoryRecord {
    param(
        [string]$Name,
        [string]$Publisher,
        [string]$Version,
        [string]$Path,
        [string]$FileType,
        [string]$Source,
        [string]$PackageFamilyName,
        [bool]$IsPackagedApp = $false,
        [string]$Notes
    )

    $signature = Get-AuthenticodeMetadata -Path $Path
    $hash = $null

    if ($Path -and (Test-Path -LiteralPath $Path -PathType Leaf)) {
        $hash = Get-Sha256HashSafe -Path $Path
    }

    $recommendedRuleType = Get-RecommendedRuleType -SignatureStatus $signature.SignatureStatus -Path $Path

    return [pscustomobject]@{
        Id                   = (New-SafeGuidString)
        Name                 = if ($Name) { $Name } else { [System.IO.Path]::GetFileNameWithoutExtension($Path) }
        Publisher            = if ($Publisher) { $Publisher } else { $signature.Publisher }
        Version              = $Version
        Path                 = $Path
        FileType             = $FileType
        SignatureStatus      = $signature.SignatureStatus
        CurrentState         = 'NotConfigured'
        RecommendedRuleType  = $recommendedRuleType
        RuleTypeUsed         = $recommendedRuleType
        Source               = @($Source)
        PackageFamilyName    = $PackageFamilyName
        IsPackagedApp        = $IsPackagedApp
        HashSha256           = $hash
        Notes                = $Notes
    }
}

function Get-RecommendedRuleType {
    param(
        [string]$SignatureStatus,
        [string]$Path
    )

    if ($SignatureStatus -in @('Valid', 'ValidCatalogSigned', 'UnknownError')) {
        return 'Publisher'
    }

    if ($Path -and (Test-Path -LiteralPath $Path -PathType Leaf)) {
        return 'Hash'
    }

    return 'Path'
}

function Get-DemoApplicationInventory {
    return @(
        (New-InventoryRecord -Name 'Contoso Payroll' -Publisher 'CN=Contoso LLC, O=Contoso LLC, C=US' -Version '6.4.1' -Path 'C:\Program Files\Contoso\Payroll\Payroll.exe' -FileType 'Exe' -Source 'Demo'),
        (New-InventoryRecord -Name 'Fabrikam Browser Helper' -Publisher 'CN=Fabrikam, O=Fabrikam, C=US' -Version '3.2.0' -Path 'C:\Program Files\Fabrikam\Helper\Helper.dll' -FileType 'Dll' -Source 'Demo'),
        (New-InventoryRecord -Name 'Legacy VBScript Login' -Publisher 'Unsigned' -Version '1.0.0' -Path 'C:\ProgramData\Contoso\Scripts\Login.vbs' -FileType 'Script' -Source 'Demo'),
        (New-InventoryRecord -Name 'Wingtip Installer' -Publisher 'Unsigned' -Version '2.0.0' -Path 'C:\Installers\WingtipSetup.msi' -FileType 'Msi' -Source 'Demo'),
        (New-InventoryRecord -Name 'Microsoft Teams' -Publisher 'CN=Microsoft Corporation, O=Microsoft Corporation, L=Redmond, S=Washington, C=US' -Version '2401.1.0.0' -Path 'C:\Program Files\WindowsApps\MSTeams' -FileType 'PackagedApp' -Source 'Demo' -PackageFamilyName 'MSTeams_8wekyb3d8bbwe' -IsPackagedApp $true)
    )
}

function Get-RegistryApplicationInventory {
    param(
        [string]$LogFile
    )

    if (-not (Test-IsWindowsPlatform)) {
        return @()
    }

    $paths = @(
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
        'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*',
        'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*'
    )

    $results = foreach ($path in $paths) {
        try {
            Get-ItemProperty -Path $path -ErrorAction Stop
        }
        catch {
            Write-ApplicationLog -Message ('Registry discovery skipped path {0}: {1}' -f $path, $_.Exception.Message) -Level 'DEBUG' -LogFile $LogFile
        }
    }

    $inventory = foreach ($item in $results) {
        $displayName = Get-ObjectPropertyValue -InputObject $item -PropertyName 'DisplayName'
        if ([string]::IsNullOrWhiteSpace([string]$displayName)) {
            continue
        }

        $displayIcon = Get-ObjectPropertyValue -InputObject $item -PropertyName 'DisplayIcon'
        $installLocation = Get-ObjectPropertyValue -InputObject $item -PropertyName 'InstallLocation'
        $publisher = Get-ObjectPropertyValue -InputObject $item -PropertyName 'Publisher'
        $displayVersion = Get-ObjectPropertyValue -InputObject $item -PropertyName 'DisplayVersion'
        $candidatePath = $null
        if ($displayIcon) {
            $candidatePath = ($displayIcon -split ',')[0].Trim('"')
        }
        elseif ($installLocation -and (Test-Path -LiteralPath $installLocation)) {
            $candidatePath = $installLocation
        }

        New-InventoryRecord `
            -Name $displayName `
            -Publisher $publisher `
            -Version $displayVersion `
            -Path $candidatePath `
            -FileType 'InstalledApplication' `
            -Source 'Registry' `
            -Notes 'Discovered from uninstall registry keys.'
    }

    return $inventory
}

function Get-ExecutableFileInventory {
    param(
        [string[]]$Roots,
        [string]$LogFile
    )

    if (-not (Test-IsWindowsPlatform)) {
        return @()
    }

    $candidateRoots = if ($Roots) {
        $Roots
    }
    else {
        @(
            $env:ProgramFiles,
            ${env:ProgramFiles(x86)},
            $env:ProgramData
        ) | Where-Object { $_ -and (Test-Path -LiteralPath $_) }
    }

    $extensions = @('.exe', '.com', '.msi', '.ps1', '.bat', '.cmd', '.vbs', '.js', '.wsf', '.dll')
    $includePatterns = @('*.exe', '*.com', '*.msi', '*.ps1', '*.bat', '*.cmd', '*.vbs', '*.js', '*.wsf', '*.dll')
    $excludedPathFragments = @('\WindowsApps\', '\Package Cache\')
    $inventory = New-Object System.Collections.Generic.List[object]

    foreach ($root in $candidateRoots) {
        try {
            Get-ChildItem -LiteralPath $root -Include $includePatterns -Recurse -File -ErrorAction SilentlyContinue | Where-Object {
                $fullName = $_.FullName
                foreach ($fragment in $excludedPathFragments) {
                    if ($fullName.IndexOf($fragment, [System.StringComparison]::OrdinalIgnoreCase) -ge 0) {
                        return $false
                    }
                }

                return $true
            } | ForEach-Object {
                if ($extensions -notcontains $_.Extension.ToLowerInvariant()) {
                    return
                }

                $fileType = switch ($_.Extension.ToLowerInvariant()) {
                    '.msi' { 'Msi' }
                    '.dll' { 'Dll' }
                    '.ps1' { 'Script' }
                    '.bat' { 'Script' }
                    '.cmd' { 'Script' }
                    '.vbs' { 'Script' }
                    '.js'  { 'Script' }
                    '.wsf' { 'Script' }
                    default { 'Exe' }
                }

                $inventory.Add(
                    (New-InventoryRecord `
                        -Name $_.BaseName `
                        -Version $_.VersionInfo.FileVersion `
                        -Publisher $_.VersionInfo.CompanyName `
                        -Path $_.FullName `
                        -FileType $fileType `
                        -Source 'FileSystem' `
                        -Notes 'Discovered from common program directories.')
                )
            }
        }
        catch {
            Write-ApplicationLog -Message ('Filesystem discovery skipped root {0}: {1}' -f $root, $_.Exception.Message) -Level 'WARN' -LogFile $LogFile
        }
    }

    return $inventory
}

function Get-ShortcutApplicationInventory {
    param(
        [string]$LogFile
    )

    if (-not (Test-IsWindowsPlatform)) {
        return @()
    }

    $shortcutRoots = @(
        (Join-Path $env:ProgramData 'Microsoft\Windows\Start Menu\Programs'),
        (Join-Path $env:AppData 'Microsoft\Windows\Start Menu\Programs')
    ) | Where-Object { $_ -and (Test-Path -LiteralPath $_) }

    $inventory = New-Object System.Collections.Generic.List[object]

    try {
        $shell = New-Object -ComObject WScript.Shell
    }
    catch {
        Write-ApplicationLog -Message "Unable to create WScript.Shell for shortcut discovery: $($_.Exception.Message)" -Level 'WARN' -LogFile $LogFile
        return @()
    }

    foreach ($root in $shortcutRoots) {
        Get-ChildItem -LiteralPath $root -Filter '*.lnk' -Recurse -File -ErrorAction SilentlyContinue | ForEach-Object {
            try {
                $shortcut = $shell.CreateShortcut($_.FullName)
                if (-not $shortcut.TargetPath) {
                    return
                }

                $targetPath = $shortcut.TargetPath
                $extension = [System.IO.Path]::GetExtension($targetPath)
                $fileType = if ($extension) {
                    switch ($extension.ToLowerInvariant()) {
                        '.msi' { 'Msi' }
                        '.dll' { 'Dll' }
                        '.ps1' { 'Script' }
                        '.bat' { 'Script' }
                        '.cmd' { 'Script' }
                        '.vbs' { 'Script' }
                        '.js' { 'Script' }
                        default { 'Exe' }
                    }
                }
                else {
                    'Shortcut'
                }

                $inventory.Add(
                    (New-InventoryRecord `
                        -Name $_.BaseName `
                        -Path $targetPath `
                        -FileType $fileType `
                        -Source 'StartMenuShortcut' `
                        -Notes ('Discovered from shortcut: {0}' -f $_.FullName))
                )
            }
            catch {
                Write-ApplicationLog -Message "Shortcut discovery skipped $($_.FullName): $($_.Exception.Message)" -Level 'DEBUG' -LogFile $LogFile
            }
        }
    }

    return $inventory
}

function Get-PackagedApplicationInventory {
    param(
        [string]$LogFile
    )

    if (-not (Test-IsWindowsPlatform)) {
        return @()
    }

    if (-not (Test-CommandAvailable -Name 'Get-AppxPackage')) {
        return @()
    }

    try {
        $packages = if (Test-IsAdministrator) {
            Get-AppxPackage -AllUsers -ErrorAction Stop
        }
        else {
            Get-AppxPackage -ErrorAction Stop
        }
    }
    catch {
        Write-ApplicationLog -Message "Packaged app discovery failed: $($_.Exception.Message)" -Level 'WARN' -LogFile $LogFile
        return @()
    }

    $inventory = foreach ($package in $packages) {
        New-InventoryRecord `
            -Name $package.Name `
            -Publisher $package.Publisher `
            -Version $package.Version.ToString() `
            -Path $package.InstallLocation `
            -FileType 'PackagedApp' `
            -Source 'AppxPackage' `
            -PackageFamilyName $package.PackageFamilyName `
            -IsPackagedApp $true `
            -Notes 'Discovered from Get-AppxPackage.'
    }

    return $inventory
}

function Merge-ApplicationInventory {
    param(
        [Parameter(Mandatory)]
        [object[]]$Records
    )

    $index = @{}

    foreach ($record in $Records) {
        if (-not $record) {
            continue
        }

        $key = if ($record.Path) {
            'path::{0}' -f $record.Path.ToLowerInvariant()
        }
        elseif ($record.PackageFamilyName) {
            'pkg::{0}' -f $record.PackageFamilyName.ToLowerInvariant()
        }
        else {
            $safeName = if ($record.Name) { $record.Name } else { '' }
            $safePublisher = if ($record.Publisher) { $record.Publisher } else { '' }
            $safeVersion = if ($record.Version) { $record.Version } else { '' }
            'name::{0}::{1}::{2}' -f $safeName.ToLowerInvariant(), $safePublisher.ToLowerInvariant(), $safeVersion
        }

        if (-not $index.ContainsKey($key)) {
            $index[$key] = $record
            continue
        }

        $existing = $index[$key]
        $existing.Source = @($existing.Source + $record.Source | Select-Object -Unique)

        foreach ($property in @('Publisher', 'Version', 'Path', 'Notes', 'PackageFamilyName', 'HashSha256')) {
            if (-not $existing.$property -and $record.$property) {
                $existing.$property = $record.$property
            }
        }

        if (($existing.SignatureStatus -eq 'Unknown') -and ($record.SignatureStatus -ne 'Unknown')) {
            $existing.SignatureStatus = $record.SignatureStatus
        }
    }

    return @($index.Values | Sort-Object Name, Publisher, Path)
}

function Get-ApplicationInventory {
    [CmdletBinding()]
    param(
        [switch]$DemoMode,
        [string[]]$DiscoveryRoots,
        [string]$LogFile
    )

    if ($DemoMode) {
        $demoInventory = Get-DemoApplicationInventory
        return [pscustomobject]@{
            Applications = $demoInventory
            Summary = [pscustomobject]@{
                Total = $demoInventory.Count
                DiscoveryMode = 'Demo'
                Notes = @(
                    'Demo mode returns representative Win32, script, DLL, MSI, and packaged-app records.',
                    'Real-world discovery is best effort and cannot guarantee every transient or user-profile-scoped binary.'
                )
            }
        }
    }

    $allRecords = @()
    $allRecords += Get-RegistryApplicationInventory -LogFile $LogFile
    $allRecords += Get-ExecutableFileInventory -Roots $DiscoveryRoots -LogFile $LogFile
    $allRecords += Get-ShortcutApplicationInventory -LogFile $LogFile
    $allRecords += Get-PackagedApplicationInventory -LogFile $LogFile

    $merged = Merge-ApplicationInventory -Records $allRecords

    return [pscustomobject]@{
        Applications = $merged
        Summary = [pscustomobject]@{
            Total = $merged.Count
            DiscoveryMode = 'Live'
            Notes = @(
                'Installed apps, executables, scripts, installers, and packaged apps are normalized into one model.',
                'Discovery is best effort. It cannot perfectly enumerate every transient process, unpacked binary, mapped network binary, or user-generated portable executable on a PC.'
            )
        }
    }
}

Export-ModuleMember -Function *-*
