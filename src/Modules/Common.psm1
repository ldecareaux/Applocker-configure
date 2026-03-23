Set-StrictMode -Version Latest

function Test-IsWindowsPlatform {
    return [System.Environment]::OSVersion.Platform -eq [System.PlatformID]::Win32NT
}

function Get-TimestampString {
    return (Get-Date).ToString('yyyyMMdd-HHmmss')
}

function New-SafeGuidString {
    return ([guid]::NewGuid()).Guid
}

function Test-CommandAvailable {
    param(
        [Parameter(Mandatory)]
        [string]$Name
    )

    return ($null -ne (Get-Command -Name $Name -ErrorAction Ignore))
}

function Write-ApplicationLog {
    param(
        [Parameter(Mandatory)]
        [string]$Message,

        [ValidateSet('INFO', 'WARN', 'ERROR', 'DEBUG')]
        [string]$Level = 'INFO',

        [string]$LogFile
    )

    $entry = '{0} [{1}] {2}' -f (Get-Date).ToString('s'), $Level, $Message
    Write-Verbose -Message $entry

    if ($LogFile) {
        $directory = Split-Path -Parent $LogFile
        if ($directory -and -not (Test-Path -LiteralPath $directory)) {
            New-Item -Path $directory -ItemType Directory -Force | Out-Null
        }

        Add-Content -LiteralPath $LogFile -Value $entry -Encoding UTF8
    }
}

function Initialize-AppEnvironment {
    param(
        [Parameter(Mandatory)]
        [string]$RootPath
    )

    $logsPath = Join-Path $RootPath 'logs'
    $exportsPath = Join-Path $RootPath 'exports'
    $sessionsPath = Join-Path $RootPath 'sessions'
    $cachePath = Join-Path $RootPath 'cache'

    foreach ($path in @($logsPath, $exportsPath, $sessionsPath, $cachePath)) {
        if (-not (Test-Path -LiteralPath $path)) {
            New-Item -Path $path -ItemType Directory -Force | Out-Null
        }
    }

    $logFile = Join-Path $logsPath ('app-{0}.log' -f (Get-TimestampString))

    return [pscustomobject]@{
        RootPath    = $RootPath
        LogsPath    = $logsPath
        ExportsPath = $exportsPath
        SessionsPath = $sessionsPath
        CachePath   = $cachePath
        LogFile     = $logFile
    }
}

function Test-IsAdministrator {
    if (-not (Test-IsWindowsPlatform)) {
        return $false
    }

    try {
        $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
        $principal = New-Object Security.Principal.WindowsPrincipal($identity)
        return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    }
    catch {
        return $false
    }
}

function Get-EnvironmentFacts {
    $isWindows = Test-IsWindowsPlatform
    $osCaption = [System.Environment]::OSVersion.VersionString
    $windowsEdition = $null
    $windowsVersion = $null
    $windowsBuild = $null
    $productType = $null

    if ($isWindows) {
        try {
            $currentVersion = Get-ItemProperty -Path 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' -ErrorAction Stop
            $osCaption = $currentVersion.ProductName
            $windowsEdition = $currentVersion.EditionID
            $windowsVersion = $currentVersion.DisplayVersion
            if (-not $windowsVersion) {
                $windowsVersion = $currentVersion.ReleaseId
            }

            $windowsBuild = $currentVersion.CurrentBuild
            $productType = $currentVersion.InstallationType
        }
        catch {
        }
    }

    $appLockerCmdletsAvailable = (Test-CommandAvailable -Name 'Get-AppLockerPolicy') -or (Test-CommandAvailable -Name 'Set-AppLockerPolicy')
    $wdacCmdletsAvailable = (Test-CommandAvailable -Name 'New-CIPolicyRule') -or (Test-CommandAvailable -Name 'New-CIPolicy')

    $appLockerSupported = $false
    if ($isWindows) {
        $editionText = '{0} {1}' -f $windowsEdition, $productType
        if ($editionText -match 'Enterprise|Education|Server') {
            $appLockerSupported = $true
        }
        elseif ($appLockerCmdletsAvailable) {
            $appLockerSupported = $true
        }
    }

    $wdacSupported = $false
    if ($isWindows) {
        try {
            $version = [version][System.Environment]::OSVersion.Version
            if ($version.Major -ge 10) {
                $wdacSupported = $true
            }
        }
        catch {
            $wdacSupported = $wdacCmdletsAvailable
        }
    }

    return [pscustomobject]@{
        IsWindows                    = $isWindows
        OsCaption                    = $osCaption
        WindowsEdition              = $windowsEdition
        WindowsVersion              = $windowsVersion
        WindowsBuild                = $windowsBuild
        PowerShellVersion           = $PSVersionTable.PSVersion.ToString()
        PowerShellEdition           = $PSVersionTable.PSEdition
        IsAdministrator             = (Test-IsAdministrator)
        AppLockerSupported          = $appLockerSupported
        AppLockerCmdletsAvailable   = $appLockerCmdletsAvailable
        WDACSupported               = $wdacSupported
        WDACCmdletsAvailable        = $wdacCmdletsAvailable
    }
}

function Backup-FileIfExists {
    param(
        [Parameter(Mandatory)]
        [string]$Path
    )

    if (-not (Test-Path -LiteralPath $Path)) {
        return $null
    }

    $backupPath = '{0}.{1}.bak' -f $Path, (Get-TimestampString)
    Copy-Item -LiteralPath $Path -Destination $backupPath -Force
    return $backupPath
}

function Save-JsonFile {
    param(
        [Parameter(Mandatory)]
        [object]$InputObject,

        [Parameter(Mandatory)]
        [string]$Path
    )

    $directory = Split-Path -Parent $Path
    if ($directory -and -not (Test-Path -LiteralPath $directory)) {
        New-Item -Path $directory -ItemType Directory -Force | Out-Null
    }

    $json = $InputObject | ConvertTo-Json -Depth 32
    Set-Content -LiteralPath $Path -Value $json -Encoding UTF8
}

function Read-JsonFile {
    param(
        [Parameter(Mandatory)]
        [string]$Path
    )

    if (-not (Test-Path -LiteralPath $Path)) {
        throw "JSON file not found: $Path"
    }

    return (Get-Content -LiteralPath $Path -Raw -Encoding UTF8 | ConvertFrom-Json -Depth 32)
}

function ConvertTo-PortablePathRuleValue {
    param(
        [Parameter(Mandatory)]
        [string]$Path
    )

    $resolved = $Path
    $candidates = @(
        @{ Root = $env:windir; Macro = '%WINDIR%' },
        @{ Root = $env:ProgramFiles; Macro = '%PROGRAMFILES%' },
        @{ Root = ${env:ProgramFiles(x86)}; Macro = '%PROGRAMFILES(X86)%' },
        @{ Root = $env:ProgramData; Macro = '%PROGRAMDATA%' },
        @{ Root = $env:SystemDrive; Macro = '%SYSTEMDRIVE%' }
    ) | Where-Object { $_.Root }

    foreach ($candidate in $candidates) {
        if ($resolved.StartsWith($candidate.Root, [System.StringComparison]::OrdinalIgnoreCase)) {
            return ($candidate.Macro + $resolved.Substring($candidate.Root.Length)).TrimEnd('\')
        }
    }

    return $resolved
}

function Get-Sha256HashSafe {
    param(
        [string]$Path
    )

    if (-not $Path -or -not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        return $null
    }

    try {
        return (Get-FileHash -LiteralPath $Path -Algorithm SHA256 -ErrorAction Stop).Hash
    }
    catch {
        return $null
    }
}

function Get-AuthenticodeMetadata {
    param(
        [string]$Path
    )

    $default = [pscustomobject]@{
        SignatureStatus = 'Unknown'
        Publisher       = $null
        SignerSubject   = $null
    }

    if (-not (Test-IsWindowsPlatform)) {
        return $default
    }

    if (-not $Path -or -not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        return $default
    }

    if (-not (Test-CommandAvailable -Name 'Get-AuthenticodeSignature')) {
        return $default
    }

    try {
        $signature = Get-AuthenticodeSignature -FilePath $Path -ErrorAction Stop
        $publisher = $null
        if ($signature.SignerCertificate) {
            $publisher = $signature.SignerCertificate.Subject
        }

        return [pscustomobject]@{
            SignatureStatus = [string]$signature.Status
            Publisher       = $publisher
            SignerSubject   = $publisher
        }
    }
    catch {
        return $default
    }
}

function Resolve-GroupTarget {
    param(
        [string]$Name,
        [string]$Sid
    )

    if ($Sid) {
        return [pscustomobject]@{
            Name = if ($Name) { $Name } else { $Sid }
            Sid  = $Sid
            Resolved = $true
            Message = 'SID provided directly.'
        }
    }

    if (-not $Name) {
        return [pscustomobject]@{
            Name = 'Everyone'
            Sid  = 'S-1-1-0'
            Resolved = $true
            Message = 'Defaulted to Everyone.'
        }
    }

    if (-not (Test-IsWindowsPlatform)) {
        return [pscustomobject]@{
            Name = $Name
            Sid = $null
            Resolved = $false
            Message = 'Group resolution requires Windows.'
        }
    }

    try {
        $ntAccount = New-Object System.Security.Principal.NTAccount($Name)
        $sidValue = $ntAccount.Translate([System.Security.Principal.SecurityIdentifier]).Value
        return [pscustomobject]@{
            Name = $Name
            Sid = $sidValue
            Resolved = $true
            Message = 'Resolved by NTAccount translation.'
        }
    }
    catch {
        return [pscustomobject]@{
            Name = $Name
            Sid = $null
            Resolved = $false
            Message = $_.Exception.Message
        }
    }
}

function New-OperationResult {
    param(
        [string]$Severity = 'Info',
        [string]$Category,
        [string]$Message,
        [string]$Recommendation
    )

    return [pscustomobject]@{
        Severity = $Severity
        Category = $Category
        Message = $Message
        Recommendation = $Recommendation
    }
}

Export-ModuleMember -Function *-*
