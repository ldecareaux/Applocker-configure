Set-StrictMode -Version Latest

function Get-XamlControlMap {
    param(
        [Parameter(Mandatory)]
        [System.Windows.Window]$Window
    )

    $names = @(
        'PolicyTypeComboBox',
        'PolicyModeComboBox',
        'EnforcementModeComboBox',
        'AppLockerTargetNameTextBox',
        'AppLockerTargetSidTextBox',
        'WDACBasePolicyTextBox',
        'SearchTextBox',
        'DiscoverButton',
        'LoadDemoButton',
        'AllowSelectedButton',
        'BlockSelectedButton',
        'ResetSelectedButton',
        'AllowAllButton',
        'BlockAllButton',
        'ResetAllButton',
        'ValidateButton',
        'ExportButton',
        'SaveProjectButton',
        'LoadProjectButton',
        'RefreshBlockedButton',
        'ApplicationDataGrid',
        'BlockedDataGrid',
        'StatusTextBlock',
        'SummaryTextBlock',
        'NotesTextBox',
        'EnvironmentTextBlock'
    )

    $controls = @{}
    foreach ($name in $names) {
        $controls[$name] = $Window.FindName($name)
    }

    return $controls
}

function Show-UiMessage {
    param(
        [string]$Text,
        [string]$Caption = 'Application Control Policy Designer'
    )

    [System.Windows.MessageBox]::Show($Text, $Caption) | Out-Null
}

function Set-StatusMessage {
    param(
        [hashtable]$State,
        [string]$Message
    )

    $State.Controls.StatusTextBlock.Text = $Message
    Write-ApplicationLog -Message $Message -LogFile $State.Environment.LogFile
}

function Set-UiBusyState {
    param(
        [hashtable]$State,
        [bool]$IsBusy,
        [string]$StatusMessage
    )

    foreach ($controlName in @(
        'DiscoverButton',
        'LoadDemoButton',
        'AllowSelectedButton',
        'BlockSelectedButton',
        'ResetSelectedButton',
        'AllowAllButton',
        'BlockAllButton',
        'ResetAllButton',
        'ValidateButton',
        'ExportButton',
        'SaveProjectButton',
        'LoadProjectButton',
        'RefreshBlockedButton',
        'PolicyTypeComboBox',
        'PolicyModeComboBox',
        'EnforcementModeComboBox',
        'AppLockerTargetNameTextBox',
        'AppLockerTargetSidTextBox',
        'WDACBasePolicyTextBox',
        'SearchTextBox'
    )) {
        if ($State.Controls[$controlName]) {
            $State.Controls[$controlName].IsEnabled = -not $IsBusy
        }
    }

    if ($StatusMessage) {
        Set-StatusMessage -State $State -Message $StatusMessage
    }
}

function Sync-ProjectSettingsFromUi {
    param(
        [hashtable]$State
    )

    $project = $State.Project
    $project.Settings.PolicyType = [string]$State.Controls.PolicyTypeComboBox.SelectedItem.Content
    $project.Settings.PolicyMode = [string]$State.Controls.PolicyModeComboBox.SelectedItem.Content
    $project.Settings.EnforcementMode = [string]$State.Controls.EnforcementModeComboBox.SelectedItem.Content
    $project.Settings.AppLockerTargetName = $State.Controls.AppLockerTargetNameTextBox.Text
    $project.Settings.AppLockerTargetSid = $State.Controls.AppLockerTargetSidTextBox.Text
    $project.Settings.WDACBasePolicyPath = $State.Controls.WDACBasePolicyTextBox.Text
}

function Load-ProjectSettingsToUi {
    param(
        [hashtable]$State
    )

    foreach ($item in $State.Controls.PolicyTypeComboBox.Items) {
        if ([string]$item.Content -eq $State.Project.Settings.PolicyType) {
            $State.Controls.PolicyTypeComboBox.SelectedItem = $item
            break
        }
    }

    foreach ($item in $State.Controls.PolicyModeComboBox.Items) {
        if ([string]$item.Content -eq $State.Project.Settings.PolicyMode) {
            $State.Controls.PolicyModeComboBox.SelectedItem = $item
            break
        }
    }

    foreach ($item in $State.Controls.EnforcementModeComboBox.Items) {
        if ([string]$item.Content -eq $State.Project.Settings.EnforcementMode) {
            $State.Controls.EnforcementModeComboBox.SelectedItem = $item
            break
        }
    }

    $State.Controls.AppLockerTargetNameTextBox.Text = $State.Project.Settings.AppLockerTargetName
    $State.Controls.AppLockerTargetSidTextBox.Text = $State.Project.Settings.AppLockerTargetSid
    $State.Controls.WDACBasePolicyTextBox.Text = $State.Project.Settings.WDACBasePolicyPath
}

function Get-FilteredApplications {
    param(
        [hashtable]$State
    )

    $search = $State.Controls.SearchTextBox.Text
    if (-not $search) {
        return @($State.Project.Applications)
    }

    $needle = $search.ToLowerInvariant()
    return @(
        $State.Project.Applications | Where-Object {
            ($_.Name -and $_.Name.ToLowerInvariant().Contains($needle)) -or
            ($_.Publisher -and $_.Publisher.ToLowerInvariant().Contains($needle)) -or
            ($_.Path -and $_.Path.ToLowerInvariant().Contains($needle)) -or
            ($_.FileType -and $_.FileType.ToLowerInvariant().Contains($needle))
        }
    )
}

function Refresh-ApplicationViews {
    param(
        [hashtable]$State
    )

    $filtered = Get-FilteredApplications -State $State
    $State.Controls.ApplicationDataGrid.ItemsSource = $null
    $State.Controls.ApplicationDataGrid.ItemsSource = $filtered

    $blocked = @($State.Project.Applications | Where-Object { $_.CurrentState -eq 'Block' } | Sort-Object Name, Path)
    $State.Controls.BlockedDataGrid.ItemsSource = $null
    $State.Controls.BlockedDataGrid.ItemsSource = $blocked

    $allowedCount = @($State.Project.Applications | Where-Object { $_.CurrentState -eq 'Allow' }).Count
    $blockedCount = $blocked.Count
    $State.Controls.SummaryTextBlock.Text = 'Total: {0}  Allow: {1}  Block: {2}  NotConfigured: {3}' -f `
        $State.Project.Applications.Count,
        $allowedCount,
        $blockedCount,
        @($State.Project.Applications | Where-Object { $_.CurrentState -eq 'NotConfigured' }).Count

    $environment = Get-EnvironmentFacts
    $State.Controls.EnvironmentTextBlock.Text = 'OS: {0} | AppLocker: {1} | WDAC: {2} | Elevated: {3}' -f `
        $environment.OsCaption,
        $environment.AppLockerSupported,
        $environment.WDACSupported,
        $environment.IsAdministrator
}

function Append-Notes {
    param(
        [hashtable]$State,
        [string[]]$Lines
    )

    $existing = $State.Controls.NotesTextBox.Text
    $newText = ($Lines -join [Environment]::NewLine)
    $notesText = $newText
    if ($existing) {
        $notesText = $existing + [Environment]::NewLine + [Environment]::NewLine + $newText
    }

    $State.Controls.NotesTextBox.Text = $notesText
}

function Invoke-DiscoveryFromUi {
    param(
        [hashtable]$State,
        [switch]$DemoMode
    )

    if ($State.ContainsKey('DiscoveryWorker') -and $State.DiscoveryWorker -and $State.DiscoveryWorker.IsBusy) {
        Set-StatusMessage -State $State -Message 'Discovery is already running.'
        return
    }

    $statusMessage = 'Running live discovery in the background...'
    if ($DemoMode) {
        $statusMessage = 'Loading demo inventory in the background...'
    }

    Set-UiBusyState -State $State -IsBusy $true -StatusMessage $statusMessage

    $worker = New-Object System.ComponentModel.BackgroundWorker
    $payload = [pscustomobject]@{
        DemoMode = [bool]$DemoMode
        LogFile = $State.Environment.LogFile
        ModuleRoot = Join-Path $State.RootPath 'src/Modules'
    }

    $worker.add_DoWork({
        param($sender, $eventArgs)

        $arguments = $eventArgs.Argument
        Import-Module (Join-Path $arguments.ModuleRoot 'Common.psm1') -Force -DisableNameChecking
        Import-Module (Join-Path $arguments.ModuleRoot 'Discovery.psm1') -Force -DisableNameChecking
        $eventArgs.Result = Get-ApplicationInventory -DemoMode:([bool]$arguments.DemoMode) -LogFile $arguments.LogFile
    })

    $worker.add_RunWorkerCompleted({
        param($sender, $eventArgs)

        try {
            if ($eventArgs.Error) {
                Append-Notes -State $state -Lines @('Discovery failed:', ('- ' + $eventArgs.Error.Exception.Message))
                Set-StatusMessage -State $state -Message 'Discovery failed.'
                return
            }

            $result = $eventArgs.Result
            Update-ProjectApplications -Project $state.Project -Applications $result.Applications -Summary $result.Summary | Out-Null
            Append-Notes -State $state -Lines $result.Summary.Notes
            Refresh-ApplicationViews -State $state
            Set-StatusMessage -State $state -Message ('Loaded {0} applications.' -f $result.Applications.Count)
        }
        finally {
            Set-UiBusyState -State $state -IsBusy $false -StatusMessage $state.Controls.StatusTextBlock.Text
            $state.DiscoveryWorker = $null
        }
    })

    $State.DiscoveryWorker = $worker
    $worker.RunWorkerAsync($payload)
}

function Get-SelectedApplicationIds {
    param(
        [hashtable]$State
    )

    $ids = New-Object System.Collections.Generic.List[string]
    foreach ($item in $State.Controls.ApplicationDataGrid.SelectedItems) {
        if ($item.Id) {
            $ids.Add([string]$item.Id)
        }
    }

    return @($ids)
}

function Save-ProjectInteractive {
    param(
        [hashtable]$State
    )

    Sync-ProjectSettingsFromUi -State $State
    $dialog = New-Object Microsoft.Win32.SaveFileDialog
    $dialog.Filter = 'JSON Project (*.json)|*.json'
    $dialog.InitialDirectory = $State.Environment.SessionsPath
    $dialog.FileName = '{0}.json' -f $State.Project.ProjectName

    if ($dialog.ShowDialog()) {
        Save-JsonFile -InputObject $State.Project -Path $dialog.FileName
        Set-StatusMessage -State $State -Message "Saved project to $($dialog.FileName)"
    }
}

function Load-ProjectInteractive {
    param(
        [hashtable]$State
    )

    $dialog = New-Object Microsoft.Win32.OpenFileDialog
    $dialog.Filter = 'JSON Project (*.json)|*.json'
    $dialog.InitialDirectory = $State.Environment.SessionsPath

    if ($dialog.ShowDialog()) {
        $State.Project = Read-JsonFile -Path $dialog.FileName
        Load-ProjectSettingsToUi -State $State
        Refresh-ApplicationViews -State $State
        Set-StatusMessage -State $State -Message "Loaded project from $($dialog.FileName)"
    }
}

function Validate-FromUi {
    param(
        [hashtable]$State
    )

    Sync-ProjectSettingsFromUi -State $State
    Set-StatusMessage -State $State -Message 'Validating project...'
    $build = Invoke-PolicyBuild -Project $State.Project -WorkingDirectory $State.Environment.CachePath -LogFile $State.Environment.LogFile
    $validation = Invoke-ProjectValidation -Project $State.Project -Build $build
    $State.Project.LastValidation = $validation
    $State.Project.LastBuild = $build

    $noteLines = @(
        'Validation results:',
        ($validation | ForEach-Object { '- [{0}] {1}' -f $_.Severity, $_.Message })
    )
    Append-Notes -State $State -Lines $noteLines
    Set-StatusMessage -State $State -Message ('Validation completed with {0} items.' -f $validation.Count)
}

function Export-FromUi {
    param(
        [hashtable]$State
    )

    Sync-ProjectSettingsFromUi -State $State
    $blockedCount = @($State.Project.Applications | Where-Object { $_.CurrentState -eq 'Block' }).Count
    if ($blockedCount -gt 10) {
        $response = [System.Windows.MessageBox]::Show(
            "This project currently blocks $blockedCount items. Export deny-heavy policies only after pilot validation. Continue?",
            'Policy warning',
            [System.Windows.MessageBoxButton]::YesNo,
            [System.Windows.MessageBoxImage]::Warning
        )

        if ($response -ne [System.Windows.MessageBoxResult]::Yes) {
            return
        }
    }

    Set-StatusMessage -State $State -Message 'Building and exporting policy package...'
    $build = Invoke-PolicyBuild -Project $State.Project -WorkingDirectory $State.Environment.CachePath -LogFile $State.Environment.LogFile
    $validation = Invoke-ProjectValidation -Project $State.Project -Build $build
    $State.Project.LastValidation = $validation
    $State.Project.LastBuild = $build

    $errors = @($validation | Where-Object { $_.Severity -eq 'Error' })
    if ($errors.Count -gt 0) {
        Append-Notes -State $State -Lines @('Export blocked due to validation errors:', ($errors | ForEach-Object { '- ' + $_.Message }))
        Set-StatusMessage -State $State -Message 'Export halted due to validation errors.'
        return
    }

    $export = Export-PolicyPackage `
        -Project $State.Project `
        -Build $build `
        -ValidationResults $validation `
        -OutputRoot $State.Environment.ExportsPath `
        -LogFile $State.Environment.LogFile

    Append-Notes -State $State -Lines @(
        'Export complete.',
        ('Package: {0}' -f $export.PackageDirectory),
        ('Blocked apps: {0}' -f @($build.BlockedApps).Count)
    )

    Set-StatusMessage -State $State -Message ('Exported package to {0}' -f $export.PackageDirectory)
    Refresh-ApplicationViews -State $State
    Show-UiMessage -Text ('Exported package to:{0}{1}' -f [Environment]::NewLine, $export.PackageDirectory)
}

function Start-PolicyDesignerApplication {
    param(
        [Parameter(Mandatory)]
        [string]$RootPath,

        [Parameter(Mandatory)]
        [pscustomobject]$Environment,

        [switch]$DemoMode,

        [string]$ProjectPath
    )

    if (-not (Test-IsWindowsPlatform)) {
        throw 'The WPF GUI requires Windows.'
    }

    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Xaml
    $xamlPath = Join-Path $RootPath 'src/UI/MainWindow.xaml'
    [xml]$xaml = Get-Content -LiteralPath $xamlPath -Raw -Encoding UTF8
    $reader = New-Object System.Xml.XmlNodeReader($xaml)
    $window = [Windows.Markup.XamlReader]::Load($reader)

    $state = @{
        RootPath = $RootPath
        Environment = $Environment
        Project = New-PolicyProject -ProjectName 'ApplicationControlProject'
        Window = $window
        Controls = Get-XamlControlMap -Window $window
    }

    if ($ProjectPath) {
        $state.Project = Read-JsonFile -Path $ProjectPath
    }

    Load-ProjectSettingsToUi -State $state
    Refresh-ApplicationViews -State $state
    Append-Notes -State $state -Lines @(
        'Discovery boundaries:',
        '- Installed apps, discovered executables, Start Menu targets, packaged apps, and common scripts/installers are included where possible.',
        '- The tool cannot guarantee enumeration of every transient binary, unpacked payload, mapped network executable, or user-created portable tool on the PC.',
        '- WDAC enforcement is machine-wide. AppLocker supports rule-level user/group targeting.'
    )

    $state.Controls.SearchTextBox.Add_TextChanged({
        Refresh-ApplicationViews -State $state
    })

    $state.Controls.DiscoverButton.Add_Click({
        Invoke-DiscoveryFromUi -State $state
    })

    $state.Controls.LoadDemoButton.Add_Click({
        Invoke-DiscoveryFromUi -State $state -DemoMode
    })

    $state.Controls.AllowSelectedButton.Add_Click({
        $ids = Get-SelectedApplicationIds -State $state
        if ($ids.Count -eq 0) { return }
        Set-ApplicationAction -Project $state.Project -ApplicationIds $ids -Action 'Allow' | Out-Null
        Refresh-ApplicationViews -State $state
    })

    $state.Controls.BlockSelectedButton.Add_Click({
        $ids = Get-SelectedApplicationIds -State $state
        if ($ids.Count -eq 0) { return }
        Set-ApplicationAction -Project $state.Project -ApplicationIds $ids -Action 'Block' | Out-Null
        Refresh-ApplicationViews -State $state
    })

    $state.Controls.ResetSelectedButton.Add_Click({
        $ids = Get-SelectedApplicationIds -State $state
        if ($ids.Count -eq 0) { return }
        Set-ApplicationAction -Project $state.Project -ApplicationIds $ids -Action 'NotConfigured' | Out-Null
        Refresh-ApplicationViews -State $state
    })

    $state.Controls.AllowAllButton.Add_Click({
        Set-AllApplicationActions -Project $state.Project -Action 'Allow' | Out-Null
        Refresh-ApplicationViews -State $state
    })

    $state.Controls.BlockAllButton.Add_Click({
        Set-AllApplicationActions -Project $state.Project -Action 'Block' | Out-Null
        Refresh-ApplicationViews -State $state
    })

    $state.Controls.ResetAllButton.Add_Click({
        Set-AllApplicationActions -Project $state.Project -Action 'NotConfigured' | Out-Null
        Refresh-ApplicationViews -State $state
    })

    $state.Controls.RefreshBlockedButton.Add_Click({
        Refresh-ApplicationViews -State $state
    })

    $state.Controls.ValidateButton.Add_Click({
        Validate-FromUi -State $state
    })

    $state.Controls.ExportButton.Add_Click({
        Export-FromUi -State $state
    })

    $state.Controls.SaveProjectButton.Add_Click({
        Save-ProjectInteractive -State $state
    })

    $state.Controls.LoadProjectButton.Add_Click({
        Load-ProjectInteractive -State $state
    })

    if ($DemoMode -and -not $ProjectPath) {
        Invoke-DiscoveryFromUi -State $state -DemoMode
    }

    Set-StatusMessage -State $state -Message 'Ready.'
    $window.ShowDialog() | Out-Null
}

Export-ModuleMember -Function *-*
