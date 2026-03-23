# Application Control Policy Designer

## 1. Solution architecture

This project is a modular PowerShell application with a WPF GUI for enterprise authoring of:

- WDAC / App Control for Business policies
- AppLocker policies

Core design points:

- `Discovery` collects installed apps, executable files, scripts, installers, Start Menu targets, and packaged apps where practical.
- `PolicyEngine` maintains the project/session state and converts admin selections into a build request.
- `AppLockerPolicy` generates AppLocker XML with user/group SID-aware rules.
- `WDACPolicy` generates WDAC rule manifests and, when Microsoft WDAC cmdlets are available on Windows, compiles deployable XML and `.cip` output.
- `Validation` performs preflight checks, XML checks, and export readiness checks.
- `Export` produces deployment-ready packages with artifacts, reports, saved session data, and deployment instructions.
- `Reporting` writes blocked-app and full-app inventories to CSV and JSON.
- `UiController` hosts the WPF UI and connects the controls to the modular backend.

Enterprise targeting model:

- AppLocker:
  - Assignment target: device/computer delivery through Intune or GPO.
  - Enforcement scope: computer receives the policy, but rules can target specific users/groups by SID.
  - Best fit when you need differentiated behavior for users or groups on the same device.
- WDAC / App Control for Business:
  - Assignment target: device groups, OUs, or other device-scoped deployment collections.
  - Enforcement scope: machine-wide.
  - Best fit when you need stronger device-wide code integrity control.

Important honesty statement:

- This tool cannot guarantee discovery of every single app or binary on a PC.
- It inventories practical enterprise-relevant sources, but transient binaries, unpacked payloads, user-created portable tools, mapped network executables, and short-lived installers may still escape discovery.

## 2. Folder structure

```text
AppLockerPolicyDesigner.ps1
README.md
docs/
  DeploymentModels.md
  SecurityNotes.md
samples/
  demo-session.json
src/
  Modules/
    AppLockerPolicy.psm1
    Common.psm1
    Deployment.psm1
    Discovery.psm1
    Export.psm1
    PolicyEngine.psm1
    Reporting.psm1
    UiController.psm1
    Validation.psm1
    WDACPolicy.psm1
  UI/
    MainWindow.xaml
```

## 3. Full PowerShell code for every file

All code is included in the repository files above. The main entry point is:

- [AppLockerPolicyDesigner.ps1](/home/liam/project/nomma/applocker/AppLockerPolicyDesigner.ps1)

The backend modules are here:

- [Common.psm1](/home/liam/project/nomma/applocker/src/Modules/Common.psm1)
- [Discovery.psm1](/home/liam/project/nomma/applocker/src/Modules/Discovery.psm1)
- [PolicyEngine.psm1](/home/liam/project/nomma/applocker/src/Modules/PolicyEngine.psm1)
- [AppLockerPolicy.psm1](/home/liam/project/nomma/applocker/src/Modules/AppLockerPolicy.psm1)
- [WDACPolicy.psm1](/home/liam/project/nomma/applocker/src/Modules/WDACPolicy.psm1)
- [Validation.psm1](/home/liam/project/nomma/applocker/src/Modules/Validation.psm1)
- [Reporting.psm1](/home/liam/project/nomma/applocker/src/Modules/Reporting.psm1)
- [Deployment.psm1](/home/liam/project/nomma/applocker/src/Modules/Deployment.psm1)
- [Export.psm1](/home/liam/project/nomma/applocker/src/Modules/Export.psm1)
- [UiController.psm1](/home/liam/project/nomma/applocker/src/Modules/UiController.psm1)

The WPF XAML is here:

- [MainWindow.xaml](/home/liam/project/nomma/applocker/src/UI/MainWindow.xaml)

## 4. Run instructions

Run on a Windows authoring workstation with PowerShell and WPF support:

```powershell
Set-ExecutionPolicy -Scope Process Bypass
.\AppLockerPolicyDesigner.ps1
```

Demo mode:

```powershell
.\AppLockerPolicyDesigner.ps1 -DemoMode
```

Load a saved session:

```powershell
.\AppLockerPolicyDesigner.ps1 -ProjectPath .\sessions\example.json
```

Recommended runtime conditions:

- Run elevated for full discovery and validation.
- Use Windows Enterprise/Education/Server for AppLocker authoring and enterprise testing.
- Use a supported Windows authoring device with WDAC cmdlets for direct WDAC XML/CIP compilation.

## 5. Deployment instructions for Intune and AD/GPO

See:

- [DeploymentModels.md](/home/liam/project/nomma/applocker/docs/DeploymentModels.md)

Short version:

- AppLocker can be delivered through Intune or GPO to devices, with per-rule user/group SIDs controlling which users are affected.
- WDAC must be assigned to devices and is enforced machine-wide after delivery.
- If user-group differentiated control is a hard requirement on shared devices, prefer AppLocker over WDAC for that specific control plane.

## 6. Validation steps

1. Run discovery and review normalized inventory.
2. Choose `AppLocker` or `WDAC`.
3. Choose `DenyList` or `AllowList`.
4. Keep initial pilot in `AuditOnly`.
5. Use `Validate`.
6. Review notes, warnings, conflicts, and blocked-app output.
7. Export the package and pilot in Intune or a test OU/device group.

## 7. Known limitations and security notes

See:

- [SecurityNotes.md](/home/liam/project/nomma/applocker/docs/SecurityNotes.md)

Highlights:

- Discovery is best effort, not perfect.
- WDAC cannot truly enforce by user group.
- Path rules are last resort only.
- WDAC allow-list rollouts should start from a known base policy and dependency-tested pilot set.

## 8. How blocked apps are determined

Blocked apps are the inventory entries whose `CurrentState` is set to `Block`.

The final blocked-app report shows:

- Name
- Path
- Publisher
- Policy type
- Rule type
- Intended scope
- Reason for block

Determinism notes:

- AppLocker blocked results are closer to deterministic when the rule identity is clear and the targeted SID is correct.
- WDAC blocked results are strongly affected by the active base policy and runtime dependency graph.
- This tool provides the best deterministic pre-deployment answer possible from selected policy intent plus file identity, but runtime enforcement still depends on the final endpoint policy state.

## 9. How user-group targeting works for AppLocker vs WDAC

AppLocker:

- Supports `UserOrGroupSid` inside rules.
- Practical model: deploy the AppLocker XML to devices, but scope the actual rule effect to specific users/groups.
- Best enterprise use case: shared workstations, kiosk-like user segmentation, or departmental user restrictions.

WDAC:

- Does not provide equivalent per-user rule enforcement.
- Practical model: assign policies to device groups only and treat them as device-wide controls.
- If deployment is targeted to a subset of devices, that is assignment targeting, not per-user enforcement.

Reference material:

- Microsoft Learn AppLocker docs: https://learn.microsoft.com/windows/security/application-security/application-control/app-control-for-business/applocker/
- Microsoft Learn App Control for Business docs: https://learn.microsoft.com/windows/security/application-security/application-control/app-control-for-business/
