# App Lock Configurator

## Architecture Overview

App Lock Configurator is a transparent Windows 10/11 desktop utility built in Python with PySide6. It scans the machine for installed applications, lets the user choose executables to protect, stores configuration in JSON, and monitors running processes. When a locked application starts, the UI prompts for the locally configured PIN/password. If the secret is not provided or is incorrect, the process is terminated using standard local process management APIs.

On Windows, runtime data is stored in `%LOCALAPPDATA%\AppLockConfigurator\`. In non-Windows development environments, the fallback path is `runtime_data/` under the project root.

### Main Components

- `main.py`: application entry point that initializes logging, config storage, and the main window.
- `app_lock_configurator/scanner.py`: scans uninstall registry keys, Start Menu shortcuts, and common install folders.
- `app_lock_configurator/config_manager.py`: loads, validates, saves, imports, and exports JSON configuration.
- `app_lock_configurator/auth.py`: handles salted password hashing and verification.
- `app_lock_configurator/process_monitor.py`: polls running processes and emits events when locked executables appear.
- `app_lock_configurator/policy_exporter.py`: exports Group Policy AppLocker XML and generates App Control for Business XML through Microsoft ConfigCI cmdlets.
- `app_lock_configurator/ui/main_window.py`: searchable table UI, config actions, logging pane, and unlock flow.
- `setup.ps1`: idempotent bootstrap script for installing Python, creating the virtual environment, installing dependencies, verifying the environment, and launching the app.

## Folder Structure

```text
applocker/
├── app_lock_configurator/
│   ├── __init__.py
│   ├── auth.py
│   ├── config_manager.py
│   ├── constants.py
│   ├── logger.py
│   ├── models.py
│   ├── policy_exporter.py
│   ├── process_monitor.py
│   ├── scanner.py
│   ├── tests/
│   │   ├── test_auth.py
│   │   ├── test_config_manager.py
│   │   ├── test_policy_exporter.py
│   │   └── test_scanner.py
│   └── ui/
│       ├── __init__.py
│       ├── auth_dialogs.py
│       └── main_window.py
├── config.sample.json
├── main.py
├── README.md
├── requirements.txt
├── runtime_data/
└── setup.ps1
```

## Setup Instructions

### PowerShell Bootstrap

Run this from Windows PowerShell in the project folder:

```powershell
Set-ExecutionPolicy -Scope Process Bypass
.\setup.ps1
```

To prepare the environment without launching the app:

```powershell
.\setup.ps1 -SkipLaunch
```

### Manual Setup

```powershell
py -3 -m venv .venv
.\.venv\Scripts\python.exe -m pip install --upgrade pip
.\.venv\Scripts\python.exe -m pip install -r requirements.txt
.\.venv\Scripts\python.exe .\main.py
```

## Build Instructions

Build a standalone Windows executable with PyInstaller:

```powershell
.\.venv\Scripts\python.exe -m PyInstaller `
  --name "App Lock Configurator" `
  --noconsole `
  --windowed `
  --clean `
  --onedir `
  --add-data "config.sample.json;." `
  .\main.py
```

The packaged app will be placed under `dist\App Lock Configurator\`.

## Automated Tests

Run the core automated tests:

```powershell
.\.venv\Scripts\python.exe -m unittest discover -s app_lock_configurator/tests -v
```

## XML Policy Export

- `Export AppLocker XML` writes an AppLocker executable-rule policy that you can import into local or Group Policy AppLocker management.
- `Export App Control XML` generates a WDAC/App Control for Business XML policy by calling the built-in Windows `ConfigCI` PowerShell cmdlets and merging the selected deny rules into Microsoft's `AllowAll.xml` example base policy.
- These Windows policy exports do not preserve the desktop app's PIN-based unlock prompt. After import, Windows enforces the deny rules directly.

## Manual Test Checklist

1. Launch the app and confirm the app list populates from registry and/or Start Menu items.
2. Search for a known installed application and confirm the table filters correctly.
3. Mark one or more apps as locked, save, close the app, relaunch, and confirm selections persist.
4. Set a new master PIN/password and verify that an invalid confirmation is rejected.
5. Start monitoring, launch a locked application, and confirm an unlock dialog appears.
6. Enter the correct PIN/password and confirm the locked application stays open for the current App Lock Configurator session.
7. Launch the same locked application again during the same session and confirm it remains allowed.
8. Clear session unlocks, launch the same locked app again, and confirm a fresh unlock prompt appears.
9. Launch a locked app and press Cancel; confirm the target process is terminated.
10. Launch a locked app and enter the wrong secret; confirm the target process is terminated.
11. Export the config, delete `%LOCALAPPDATA%\AppLockConfigurator\config.json`, import the exported file, and confirm the settings return.
12. Export AppLocker XML and confirm the file contains executable deny rules for the selected apps.
13. Export App Control XML on Windows and confirm the file is produced without PowerShell/ConfigCI errors.
14. Open the log pane, trigger success and failure cases, and confirm readable log entries are written.
15. Add or keep a config entry for a missing executable path and confirm it is preserved instead of being silently discarded.

## Known Limitations

- Start Menu shortcut resolution depends on `pywin32`, which is only installed on Windows.
- Common-directory scanning is intentionally conservative and may not find every executable in large or unusual installations.
- Session unlocks are stored in memory for the lifetime of the configurator process; restarting the app clears them.
- Some protected or elevated processes may not expose an executable path or may resist termination due to Windows permissions.
- Exported AppLocker and App Control XML policies are OS-level enforcement artifacts. They block execution directly and cannot offer the app's interactive PIN unlock flow after deployment.
