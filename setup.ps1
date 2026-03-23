[CmdletBinding()]
param(
    [Alias("SkipLauch")]
    [switch]$SkipLaunch
)

$ErrorActionPreference = "Stop"
Set-StrictMode -Version Latest

function Write-Status {
    param([string]$Message)
    Write-Host "[App Lock Configurator] $Message" -ForegroundColor Cyan
}

function Write-CommandText {
    param([string]$Message)
    Write-Host "  > $Message" -ForegroundColor DarkGray
}

function Fail-Safely {
    param([string]$Message)
    Write-Error $Message
    exit 1
}

function Test-CommandExists {
    param([string]$Name)
    return [bool](Get-Command $Name -ErrorAction SilentlyContinue)
}

function Get-ProjectRoot {
    return $PSScriptRoot
}

function Refresh-ProcessPath {
    $machinePath = [Environment]::GetEnvironmentVariable("Path", "Machine")
    $userPath = [Environment]::GetEnvironmentVariable("Path", "User")
    $combined = @($machinePath, $userPath) -join ";"
    if (-not [string]::IsNullOrWhiteSpace($combined)) {
        $env:Path = $combined
    }
}

function Test-PythonCommand {
    param(
        [string]$Executable,
        [string[]]$PrefixArgs
    )

    try {
        & $Executable @PrefixArgs -c "import sys; print(sys.version)" *> $null
        return ($LASTEXITCODE -eq 0)
    }
    catch {
        return $false
    }
}

function Resolve-PythonCommand {
    if ((Test-CommandExists "py") -and (Test-PythonCommand -Executable "py" -PrefixArgs @("-3"))) {
        Write-Status "Python launcher found."
        return @{
            Executable = "py"
            PrefixArgs = @("-3")
        }
    }

    if ((Test-CommandExists "python") -and (Test-PythonCommand -Executable "python" -PrefixArgs @())) {
        Write-Status "Python executable found."
        return @{
            Executable = "python"
            PrefixArgs = @()
        }
    }

    return $null
}

function Install-Python {
    $resolved = Resolve-PythonCommand
    if ($null -ne $resolved) {
        return $resolved
    }

    Write-Status "Python was not detected. Installing a user-scoped Python runtime."

    if (Test-CommandExists "winget") {
        $wingetArgs = @(
            "install",
            "--id", "Python.Python.3.12",
            "--exact",
            "--scope", "user",
            "--accept-package-agreements",
            "--accept-source-agreements"
        )
        Write-CommandText ("winget " + ($wingetArgs -join " "))
        & winget @wingetArgs
    }
    else {
        $installerVersion = "3.12.10"
        $installerName = "python-$installerVersion-amd64.exe"
        $downloadUrl = "https://www.python.org/ftp/python/$installerVersion/$installerName"
        $downloadPath = Join-Path $env:TEMP $installerName

        Write-Status "winget is unavailable. Downloading the official Python installer."
        Write-CommandText "Invoke-WebRequest -Uri $downloadUrl -OutFile $downloadPath"
        Invoke-WebRequest -Uri $downloadUrl -OutFile $downloadPath

        $installerArgs = @(
            "/passive",
            "InstallAllUsers=0",
            "PrependPath=1",
            "Include_test=0"
        )
        Write-CommandText ("Start-Process -FilePath `"$downloadPath`" -ArgumentList `"" + ($installerArgs -join " ") + "`" -Wait")
        Start-Process -FilePath $downloadPath -ArgumentList $installerArgs -Wait
    }

    Refresh-ProcessPath
    $resolved = Resolve-PythonCommand
    if ($null -eq $resolved) {
        Fail-Safely "Python installation did not complete successfully. Install Python 3.12+ and rerun setup.ps1."
    }
    return $resolved
}

function Invoke-Python {
    param(
        [hashtable]$PythonCommand,
        [string[]]$Arguments
    )

    $exe = $PythonCommand.Executable
    $prefixArgs = @($PythonCommand.PrefixArgs)
    $fullCommand = $exe + " " + (($prefixArgs + $Arguments) -join " ")
    Write-CommandText $fullCommand
    & $exe @prefixArgs @Arguments
    if ($LASTEXITCODE -ne 0) {
        Fail-Safely "Python command failed with exit code ${LASTEXITCODE}: $fullCommand"
    }
}

function Ensure-Venv {
    param(
        [hashtable]$PythonCommand,
        [string]$ProjectRoot
    )

    $venvPath = Join-Path $ProjectRoot ".venv"
    $venvPython = Join-Path $venvPath "Scripts\python.exe"
    if (-not (Test-Path $venvPython)) {
        Write-Status "Creating virtual environment."
        Invoke-Python -PythonCommand $PythonCommand -Arguments @("-m", "venv", $venvPath)
    }
    else {
        Write-Status "Reusing existing virtual environment."
    }
    return $venvPython
}

function Install-Dependencies {
    param(
        [string]$VenvPython,
        [string]$ProjectRoot
    )

    $requirementsPath = Join-Path $ProjectRoot "requirements.txt"
    if (-not (Test-Path $requirementsPath)) {
        Fail-Safely "requirements.txt was not found at $requirementsPath"
    }

    Write-Status "Upgrading pip."
    Write-CommandText "$VenvPython -m pip install --upgrade pip"
    & $VenvPython -m pip install --upgrade pip
    if ($LASTEXITCODE -ne 0) {
        Fail-Safely "Failed to upgrade pip."
    }

    Write-Status "Installing Python dependencies from requirements.txt."
    Write-CommandText "$VenvPython -m pip install -r $requirementsPath"
    & $VenvPython -m pip install -r $requirementsPath
    if ($LASTEXITCODE -ne 0) {
        Fail-Safely "Dependency installation failed."
    }
}

function Verify-Environment {
    param(
        [string]$VenvPython
    )

    Write-Status "Verifying required Python modules."
    $verificationCode = @'
import importlib
modules = ["PySide6", "psutil", "PyInstaller"]
missing = []
for name in modules:
    try:
        importlib.import_module(name)
    except Exception:
        missing.append(name)
if missing:
    raise SystemExit("Missing modules: " + ", ".join(missing))
print("Environment verification passed.")
'@

    $tempScript = Join-Path $env:TEMP "app_lock_configurator_verify.py"
    try {
        Set-Content -Path $tempScript -Value $verificationCode -Encoding UTF8
        Write-CommandText "$VenvPython $tempScript"
        & $VenvPython $tempScript
        if ($LASTEXITCODE -ne 0) {
            Fail-Safely "Module verification failed."
        }
    }
    finally {
        if (Test-Path $tempScript) {
            Remove-Item -Path $tempScript -Force -ErrorAction SilentlyContinue
        }
    }
}

function Ensure-ProjectFiles {
    param(
        [string]$ProjectRoot
    )

    $dataRoot = if ($env:LOCALAPPDATA) {
        Join-Path $env:LOCALAPPDATA "AppLockConfigurator"
    }
    elseif ($env:APPDATA) {
        Join-Path $env:APPDATA "AppLockConfigurator"
    }
    else {
        Join-Path $ProjectRoot "runtime_data"
    }
    $configPath = Join-Path $dataRoot "config.json"
    $sampleConfig = Join-Path $ProjectRoot "config.sample.json"

    if (-not (Test-Path $dataRoot)) {
        Write-Status "Creating application data directory."
        New-Item -ItemType Directory -Path $dataRoot | Out-Null
    }

    if (-not (Test-Path $configPath) -and (Test-Path $sampleConfig)) {
        Write-Status "Creating initial config.json from sample config."
        Copy-Item -Path $sampleConfig -Destination $configPath
    }
}

function Launch-App {
    param(
        [string]$VenvPython,
        [string]$ProjectRoot
    )

    $mainPath = Join-Path $ProjectRoot "main.py"
    if (-not (Test-Path $mainPath)) {
        Fail-Safely "main.py was not found at $mainPath"
    }

    Write-Status "Launching App Lock Configurator."
    Write-CommandText "$VenvPython $mainPath"
    & $VenvPython $mainPath
}

try {
    $projectRoot = Get-ProjectRoot
    Write-Status "Project root: $projectRoot"

    $python = Install-Python
    $venvPython = Ensure-Venv -PythonCommand $python -ProjectRoot $projectRoot
    Install-Dependencies -VenvPython $venvPython -ProjectRoot $projectRoot
    Verify-Environment -VenvPython $venvPython
    Ensure-ProjectFiles -ProjectRoot $projectRoot

    if (-not $SkipLaunch) {
        Launch-App -VenvPython $venvPython -ProjectRoot $projectRoot
    }
    else {
        Write-Status "Setup completed. Launch skipped because -SkipLaunch was supplied."
    }
}
catch {
    Fail-Safely $_.Exception.Message
}
