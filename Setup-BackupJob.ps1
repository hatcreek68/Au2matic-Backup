<#
.SYNOPSIS
    Setup script for TrueNAS Robocopy Backup Job
.DESCRIPTION
    GUI setup that configures backup sources/target and optionally creates a scheduled task
    Note: Administrator privileges are only required when creating/updating scheduled tasks
.VERSION
    1.0.1.0
#>

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

# Get script directory - handle both .ps1 and .exe scenarios
if ($PSScriptRoot) {
    $ScriptDir = $PSScriptRoot
} elseif ($MyInvocation.MyCommand.Path) {
    $ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
} else {
    # Fallback for compiled exe
    $ScriptDir = Split-Path -Parent ([System.Diagnostics.Process]::GetCurrentProcess().MainModule.FileName)
}

# Function to verify directory permissions
function Test-DirectoryPermissions {
    param([string]$Path)
    
    if (-not (Test-Path $Path)) {
        return $false
    }
    
    try {
        $acl = Get-Acl $Path
        
        # Verify specific rules exist
        $hasAdminFullControl = $false
        $hasSystemFullControl = $false
        $hasUsersReadOnly = $false
        
        foreach ($rule in $acl.Access) {
            # Check Administrators
            if ($rule.IdentityReference -match "Administrators" -and 
                $rule.AccessControlType -eq "Allow" -and
                ($rule.FileSystemRights -band [System.Security.AccessControl.FileSystemRights]::FullControl)) {
                $hasAdminFullControl = $true
            }
            # Check SYSTEM
            if ($rule.IdentityReference -match "SYSTEM" -and 
                $rule.AccessControlType -eq "Allow" -and
                ($rule.FileSystemRights -band [System.Security.AccessControl.FileSystemRights]::FullControl)) {
                $hasSystemFullControl = $true
            }
            # Check Users (ReadAndExecute or Read is sufficient)
            if ($rule.IdentityReference -match "Users" -and 
                $rule.AccessControlType -eq "Allow" -and
                (($rule.FileSystemRights -band [System.Security.AccessControl.FileSystemRights]::ReadAndExecute) -or
                 ($rule.FileSystemRights -band [System.Security.AccessControl.FileSystemRights]::Read))) {
                $hasUsersReadOnly = $true
            }
        }
        
        return ($hasAdminFullControl -and $hasSystemFullControl -and $hasUsersReadOnly)
    } catch {
        return $false
    }
}

# Function to run repair script with UAC
function Invoke-PermissionRepair {
    $result = [System.Windows.Forms.MessageBox]::Show(
        "Configuration directory permissions are incorrect or missing.`n`n$ConfigDir`n`nRequired permissions:`n  - Administrators: Full Control`n  - SYSTEM: Full Control`n  - Users: Read Only`n`nClick OK to run installation repair with administrator privileges.",
        "Permission Repair Required",
        [System.Windows.Forms.MessageBoxButtons]::OKCancel,
        [System.Windows.Forms.MessageBoxIcon]::Warning
    )
    
    if ($result -eq [System.Windows.Forms.DialogResult]::OK) {
        try {
            $RepairScript = Join-Path $ScriptDir "Installation-Repair.ps1"
            if (-not (Test-Path $RepairScript)) {
                [System.Windows.Forms.MessageBox]::Show(
                    "Repair script not found: $RepairScript`n`nPlease reinstall the application.",
                    "Error",
                    [System.Windows.Forms.MessageBoxButtons]::OK,
                    [System.Windows.Forms.MessageBoxIcon]::Error
                )
                return $false
            }
            
            # Launch repair script as administrator and wait for it
            $process = Start-Process powershell -Verb RunAs -ArgumentList "-NoProfile", "-ExecutionPolicy Bypass", "-File", "`"$RepairScript`"" -PassThru -Wait
            
            # Check if repair was successful
            if ($process.ExitCode -eq 0) {
                return $true
            } else {
                [System.Windows.Forms.MessageBox]::Show(
                    "Repair was cancelled or failed.",
                    "Repair Failed",
                    [System.Windows.Forms.MessageBoxButtons]::OK,
                    [System.Windows.Forms.MessageBoxIcon]::Warning
                )
                return $false
            }
        } catch {
            [System.Windows.Forms.MessageBox]::Show(
                "Failed to launch repair: $_",
                "Error",
                [System.Windows.Forms.MessageBoxButtons]::OK,
                [System.Windows.Forms.MessageBoxIcon]::Error
            )
            return $false
        }
    } else {
        return $false
    }
}

# Config should be in ProgramData, not Program Files
$ConfigDir = "c:\ProgramData\Au2matic Backup"

# Verify permissions are correct, run repair if needed
if (-not (Test-DirectoryPermissions -Path $ConfigDir)) {
    if (-not (Invoke-PermissionRepair)) {
        [System.Windows.Forms.MessageBox]::Show(
            "Cannot continue without proper directory permissions.`n`nSetup will now exit.",
            "Setup Cancelled",
            [System.Windows.Forms.MessageBoxButtons]::OK,
            [System.Windows.Forms.MessageBoxIcon]::Warning
        )
        exit 1
    }
    
    # Verify again after repair
    if (-not (Test-DirectoryPermissions -Path $ConfigDir)) {
        [System.Windows.Forms.MessageBox]::Show(
            "Permissions still incorrect after repair.`n`nPlease run Setup as Administrator or contact support.",
            "Permission Error",
            [System.Windows.Forms.MessageBoxButtons]::OK,
            [System.Windows.Forms.MessageBoxIcon]::Error
        )
        exit 1
    }
}
$ConfigPath = Join-Path $ConfigDir "backup-config.json"
$BackupScriptPath = Join-Path $ScriptDir "Run-Backup.ps1"

# Function to convert mapped drive to UNC path
function Convert-ToUNCPath {
    param([string]$Path)
    
    # Clean input path first (remove null bytes and trim)
    $Path = $Path.TrimEnd([char]0).Trim()
    
    if ($Path -match '^([A-Z]):\\') {
        $DriveLetter = $matches[1] + ':'
        try {
            $Drive = Get-PSDrive -Name $matches[1] -ErrorAction Stop
            if ($Drive.DisplayRoot) {
                # This is a mapped network drive - clean the UNC path
                $UNCPath = $Drive.DisplayRoot.TrimEnd([char]0).Trim().TrimEnd('\\')
                $Remainder = $Path.Substring(3).TrimEnd([char]0).Trim() # Remove "X:\" and clean
                if ($Remainder) {
                    return $UNCPath + '\\' + $Remainder
                } else {
                    return $UNCPath
                }
            }
        } catch {
            # Not a mapped drive or error accessing it
        }
    }
    return $Path
}

# Load existing config if available
$ExistingConfig = $null
if (Test-Path $ConfigPath) {
    try {
        $ExistingConfig = Get-Content -Path $ConfigPath -Raw | ConvertFrom-Json
    } catch {
        # Ignore errors loading config
    }
}

# Create main form
$Form = New-Object System.Windows.Forms.Form
$Form.Text = "Au2matic Backup  |  Handling the `"2`" in your 3-2-1 Backup Plan"
$Form.StartPosition = "CenterScreen"
$Form.FormBorderStyle = "FixedDialog"
$Form.MaximizeBox = $false



# Layout variables - vertical positions
$yPos = 10
$spacing = 10
$labelHeight = 20
$textboxHeight = 25
$buttonHeight = 30

# Source directories list
$SourceLabel = New-Object System.Windows.Forms.Label
$SourceLabel.Text = "Backup Sources"
$SourceLabel.Location = New-Object System.Drawing.Point(10, $yPos)
$SourceLabel.Size = New-Object System.Drawing.Size(580, $labelHeight)
$SourceLabel.Font = New-Object System.Drawing.Font("Segoe UI", 10, [System.Drawing.FontStyle]::Bold)
$Form.Controls.Add($SourceLabel)

$yPos += $labelHeight + 5

$SourceListBox = New-Object System.Windows.Forms.ListBox
$SourceListBox.Location = New-Object System.Drawing.Point(10, $yPos)
$SourceListBox.Size = New-Object System.Drawing.Size(560, 120)
$SourceListBox.Font = New-Object System.Drawing.Font("Consolas", 9)
$SourceListBox.ScrollAlwaysVisible = $true
$Form.Controls.Add($SourceListBox)

$yPos += 120 + $spacing

# Load existing sources
if ($ExistingConfig -and $ExistingConfig.Sources) {
    foreach ($src in $ExistingConfig.Sources) {
        [void]$SourceListBox.Items.Add($src)
    }
}

# Browse button (primary action)
$BrowseSourceButton = New-Object System.Windows.Forms.Button
$BrowseSourceButton.Location = New-Object System.Drawing.Point(10, $yPos)
$BrowseSourceButton.Size = New-Object System.Drawing.Size(130, $buttonHeight)
$BrowseSourceButton.Text = "Add Source"
$BrowseSourceButton.Font = New-Object System.Drawing.Font("Segoe UI", 9, [System.Drawing.FontStyle]::Bold)
$BrowseSourceButton.BackColor = [System.Drawing.Color]::LightGreen
$Form.Controls.Add($BrowseSourceButton)

# Remove source button
$RemoveSourceButton = New-Object System.Windows.Forms.Button
$RemoveSourceButton.Location = New-Object System.Drawing.Point(145, $yPos)
$RemoveSourceButton.Size = New-Object System.Drawing.Size(120, $buttonHeight)
$RemoveSourceButton.Text = "Remove Selected"
$RemoveSourceButton.Font = New-Object System.Drawing.Font("Segoe UI", 9)
$Form.Controls.Add($RemoveSourceButton)

# Clear all sources button
$ClearAllSourcesButton = New-Object System.Windows.Forms.Button
$ClearAllSourcesButton.Location = New-Object System.Drawing.Point(270, $yPos)
$ClearAllSourcesButton.Size = New-Object System.Drawing.Size(100, $buttonHeight)
$ClearAllSourcesButton.Text = "Clear All"
$ClearAllSourcesButton.Font = New-Object System.Drawing.Font("Segoe UI", 9)
$ClearAllSourcesButton.ForeColor = [System.Drawing.Color]::DarkRed
$Form.Controls.Add($ClearAllSourcesButton)

$yPos += $buttonHeight + 20

# Target directory
$TargetLabel = New-Object System.Windows.Forms.Label
$TargetLabel.Text = "Backup Target (where to save backups):"
$TargetLabel.Location = New-Object System.Drawing.Point(10, $yPos)
$TargetLabel.Size = New-Object System.Drawing.Size(580, $labelHeight)
$TargetLabel.Font = New-Object System.Drawing.Font("Segoe UI", 10, [System.Drawing.FontStyle]::Bold)
$Form.Controls.Add($TargetLabel)

$yPos += $labelHeight + 5

$TargetTextBox = New-Object System.Windows.Forms.TextBox
$TargetTextBox.Location = New-Object System.Drawing.Point(10, $yPos)
$TargetTextBox.Size = New-Object System.Drawing.Size(450, $textboxHeight)
$TargetTextBox.Font = New-Object System.Drawing.Font("Consolas", 9)
$TargetTextBox.Text = if ($ExistingConfig -and $ExistingConfig.Target) { $ExistingConfig.Target } else { $ScriptDir }
$Form.Controls.Add($TargetTextBox)

$BrowseTargetButton = New-Object System.Windows.Forms.Button
$BrowseTargetButton.Location = New-Object System.Drawing.Point(465, $yPos)
$BrowseTargetButton.Size = New-Object System.Drawing.Size(105, 27)
$BrowseTargetButton.Text = "Browse..."
$BrowseTargetButton.Font = New-Object System.Drawing.Font("Segoe UI", 9)
$Form.Controls.Add($BrowseTargetButton)

$yPos += $textboxHeight + 20

# Settings group
$SettingsLabel = New-Object System.Windows.Forms.Label
$SettingsLabel.Text = "Settings:"
$SettingsLabel.Location = New-Object System.Drawing.Point(10, $yPos)
$SettingsLabel.Size = New-Object System.Drawing.Size(580, $labelHeight)
$SettingsLabel.Font = New-Object System.Drawing.Font("Segoe UI", 10, [System.Drawing.FontStyle]::Bold)
$Form.Controls.Add($SettingsLabel)

$yPos += $labelHeight + 5

# Log size
$LogSizeLabel = New-Object System.Windows.Forms.Label
$LogSizeLabel.Text = "Max Log Size (MB):"
$LogSizeLabel.Location = New-Object System.Drawing.Point(10, $yPos)
$LogSizeLabel.Size = New-Object System.Drawing.Size(150, 20)
$Form.Controls.Add($LogSizeLabel)

$LogSizeTextBox = New-Object System.Windows.Forms.TextBox
$LogSizeTextBox.Location = New-Object System.Drawing.Point(160, $yPos)
$LogSizeTextBox.Size = New-Object System.Drawing.Size(60, $textboxHeight)
$LogSizeTextBox.Text = if ($ExistingConfig -and $ExistingConfig.MaxLogSizeMB) { $ExistingConfig.MaxLogSizeMB } else { "25" }
$Form.Controls.Add($LogSizeTextBox)

# Retention years
$RetentionLabel = New-Object System.Windows.Forms.Label
$RetentionLabel.Text = "Retention (Years):"
$RetentionLabel.Location = New-Object System.Drawing.Point(250, $yPos)
$RetentionLabel.Size = New-Object System.Drawing.Size(120, 20)
$Form.Controls.Add($RetentionLabel)

$RetentionTextBox = New-Object System.Windows.Forms.TextBox
$RetentionTextBox.Location = New-Object System.Drawing.Point(370, $yPos)
$RetentionTextBox.Size = New-Object System.Drawing.Size(60, $textboxHeight)
$RetentionTextBox.Text = if ($ExistingConfig -and $ExistingConfig.RetentionYears) { $ExistingConfig.RetentionYears } else { "2" }
$Form.Controls.Add($RetentionTextBox)

$yPos += $textboxHeight + 20

# Status label
$StatusLabel = New-Object System.Windows.Forms.Label
$StatusLabel.Location = New-Object System.Drawing.Point(10, $yPos)
$StatusLabel.Size = New-Object System.Drawing.Size(560, 30)
$StatusLabel.Font = New-Object System.Drawing.Font("Segoe UI", 9)
$StatusLabel.ForeColor = [System.Drawing.Color]::DarkBlue
$StatusLabel.Text = ""
$Form.Controls.Add($StatusLabel)

$yPos += 30 + 10

# Manage Tasks button (bottom left)
$ManageTasksButton = New-Object System.Windows.Forms.Button
$ManageTasksButton.Location = New-Object System.Drawing.Point(10, $yPos)
$ManageTasksButton.Size = New-Object System.Drawing.Size(120, 35)
$ManageTasksButton.Text = "Manage Tasks..."
$ManageTasksButton.Font = New-Object System.Drawing.Font("Segoe UI", 9)
$Form.Controls.Add($ManageTasksButton)

# Save button
$SaveButton = New-Object System.Windows.Forms.Button
$SaveButton.Location = New-Object System.Drawing.Point(360, $yPos)
$SaveButton.Size = New-Object System.Drawing.Size(100, 35)
$SaveButton.Text = "Save"
$SaveButton.Font = New-Object System.Drawing.Font("Segoe UI", 10, [System.Drawing.FontStyle]::Bold)
$SaveButton.BackColor = [System.Drawing.Color]::LightGreen
$Form.Controls.Add($SaveButton)

# Close button (was Cancel)
$CloseButton = New-Object System.Windows.Forms.Button
$CloseButton.Location = New-Object System.Drawing.Point(470, $yPos)
$CloseButton.Size = New-Object System.Drawing.Size(100, 35)
$CloseButton.Text = "Close"
$CloseButton.Font = New-Object System.Drawing.Font("Segoe UI", 10)
$Form.Controls.Add($CloseButton)

# Calculate final form height
$Form.Size = New-Object System.Drawing.Size(610, ($yPos + 85))

# Event handlers
$ManageTasksButton.Add_Click({
    # Launch separate task management script as admin
    try {
        $TaskScriptPath = Join-Path $ScriptDir "Manage-Tasks.ps1"
        if (Test-Path $TaskScriptPath) {
            Start-Process powershell -Verb RunAs -ArgumentList "-NoProfile", "-ExecutionPolicy Bypass", "-WindowStyle Hidden", "-File", "`"$TaskScriptPath`""
        } else {
            [System.Windows.Forms.MessageBox]::Show("Task management script not found: $TaskScriptPath", "Error", 0, [System.Windows.Forms.MessageBoxIcon]::Error)
        }
    } catch {
        [System.Windows.Forms.MessageBox]::Show("Failed to launch Task Manager: $_", "Error", 0, [System.Windows.Forms.MessageBoxIcon]::Error)
    }
})

$RemoveSourceButton.Add_Click({
    if ($SourceListBox.SelectedIndex -ge 0) {
        $removed = $SourceListBox.SelectedItem
        $SourceListBox.Items.RemoveAt($SourceListBox.SelectedIndex)
        $StatusLabel.Text = "Removed: $removed"
        $StatusLabel.ForeColor = [System.Drawing.Color]::Orange
    } else {
        $StatusLabel.Text = "Please select a source to remove"
        $StatusLabel.ForeColor = [System.Drawing.Color]::Red
    }
})

$ClearAllSourcesButton.Add_Click({
    if ($SourceListBox.Items.Count -eq 0) {
        $StatusLabel.Text = "No sources to clear"
        $StatusLabel.ForeColor = [System.Drawing.Color]::Gray
        return
    }
    
    $result = [System.Windows.Forms.MessageBox]::Show(
        "Remove all $($SourceListBox.Items.Count) source(s) and save config?`n`nThis will update backup-config.json immediately.",
        "Clear All Sources",
        [System.Windows.Forms.MessageBoxButtons]::YesNo,
        [System.Windows.Forms.MessageBoxIcon]::Warning
    )
    
    if ($result -eq [System.Windows.Forms.DialogResult]::Yes) {
        $count = $SourceListBox.Items.Count
        $SourceListBox.Items.Clear()
        
        # Update config file immediately
        if (Test-Path $ConfigPath) {
            $Config = Get-Content -Path $ConfigPath -Raw | ConvertFrom-Json
            $Config.Sources = @()
            $Config.LastModified = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
            $Config | ConvertTo-Json | Set-Content -Path $ConfigPath -Encoding UTF8
            
            $StatusLabel.Text = "Cleared all $count source(s) and saved config"
            $StatusLabel.ForeColor = [System.Drawing.Color]::Green
        } else {
            $StatusLabel.Text = "Cleared $count source(s) from list"
            $StatusLabel.ForeColor = [System.Drawing.Color]::Orange
        }
    }
})

$BrowseSourceButton.Add_Click({
    # Use FolderBrowserDialog which shows mapped drives even when elevated
    $FolderBrowser = New-Object System.Windows.Forms.FolderBrowserDialog
    $FolderBrowser.Description = "Select folder to backup (mapped drives will be converted to UNC)"
    $FolderBrowser.RootFolder = [System.Environment+SpecialFolder]::MyComputer
    $FolderBrowser.ShowNewFolderButton = $false
    
    $result = $FolderBrowser.ShowDialog()
    
    if ($result -eq [System.Windows.Forms.DialogResult]::OK) {
        $originalPath = $FolderBrowser.SelectedPath.Trim().TrimEnd([char]0)
        $path = Convert-ToUNCPath -Path $originalPath
        
        # Trim trailing backslash and null characters
        $path = $path.TrimEnd('\\').TrimEnd([char]0)
        
        # Show conversion message if path was converted
        if ($originalPath -ne $path) {
            $StatusLabel.Text = "Converted $originalPath -> $path"
            $StatusLabel.ForeColor = [System.Drawing.Color]::Blue
        }
        
        if ($SourceListBox.Items -notcontains $path) {
            [void]$SourceListBox.Items.Add($path)
            $StatusLabel.Text = "Added: $path" + $(if ($originalPath -ne $path) { " (converted from $originalPath)" } else { "" })
            $StatusLabel.ForeColor = [System.Drawing.Color]::Green
        } else {
            $StatusLabel.Text = "Source already in list: $path"
            $StatusLabel.ForeColor = [System.Drawing.Color]::Orange
        }
    }
})

$BrowseTargetButton.Add_Click({
    # Use FolderBrowserDialog which shows mapped drives even when elevated
    $FolderBrowser = New-Object System.Windows.Forms.FolderBrowserDialog
    $FolderBrowser.Description = "Select backup target folder (local drive recommended)"
    $FolderBrowser.RootFolder = [System.Environment+SpecialFolder]::MyComputer
    $FolderBrowser.ShowNewFolderButton = $true
    
    $result = $FolderBrowser.ShowDialog()
    
    if ($result -eq [System.Windows.Forms.DialogResult]::OK) {
        $originalPath = $FolderBrowser.SelectedPath.Trim().TrimEnd([char]0)
        $path = Convert-ToUNCPath -Path $originalPath
        
        # Show conversion message if path was converted
        if ($originalPath -ne $path) {
            $StatusLabel.Text = "Target converted: $originalPath -> $path"
            $StatusLabel.ForeColor = [System.Drawing.Color]::Blue
        }
        
        $TargetTextBox.Text = $path
    }
})

$SaveButton.Add_Click({
    # Validate inputs
    if ($SourceListBox.Items.Count -eq 0) {
        [System.Windows.Forms.MessageBox]::Show("Please add at least one source directory!", "Validation Error", 0, [System.Windows.Forms.MessageBoxIcon]::Warning)
        return
    }
    
    if ([string]::IsNullOrWhiteSpace($TargetTextBox.Text)) {
        [System.Windows.Forms.MessageBox]::Show("Please specify a target directory!", "Validation Error", 0, [System.Windows.Forms.MessageBoxIcon]::Warning)
        return
    }
    
    # Validate log size (1-25 MB)
    $logSize = 0
    if (-not [int]::TryParse($LogSizeTextBox.Text, [ref]$logSize) -or $logSize -lt 1 -or $logSize -gt 25) {
        [System.Windows.Forms.MessageBox]::Show("Max Log Size must be between 1 and 25 MB!", "Validation Error", 0, [System.Windows.Forms.MessageBoxIcon]::Warning)
        return
    }
    
    # Validate retention years (1-10)
    $retention = 0
    if (-not [int]::TryParse($RetentionTextBox.Text, [ref]$retention) -or $retention -lt 1 -or $retention -gt 10) {
        [System.Windows.Forms.MessageBox]::Show("Retention must be between 1 and 10 years!", "Validation Error", 0, [System.Windows.Forms.MessageBoxIcon]::Warning)
        return
    }
    
    # Create target if it doesn't exist
    $Target = $TargetTextBox.Text
    if (-not (Test-Path $Target)) {
        try {
            New-Item -ItemType Directory -Path $Target -Force | Out-Null
        } catch {
            [System.Windows.Forms.MessageBox]::Show("Failed to create target directory: $_", "Error", 0, [System.Windows.Forms.MessageBoxIcon]::Error)
            return
        }
    }
    
    # Build sources array and check for same drive
    $Sources = @()
    $TargetDrive = if ($Target -match '^([A-Z]):|^\\\\\\\\\\[^\\\\\\\\]+\\\\\\\\[^\\\\\\\\]+') { $matches[0] } else { $null }
    
    foreach ($item in $SourceListBox.Items) {
        $sourcePath = $item.ToString()
        $Sources += $sourcePath
        
        # Check if source and target are on the same drive
        $SourceDrive = if ($sourcePath -match '^([A-Z]):|^\\\\\\\\\\[^\\\\\\\\]+\\\\\\\\[^\\\\\\\\]+') { $matches[0] } else { $null }
        
        if ($SourceDrive -and $TargetDrive -and ($SourceDrive -eq $TargetDrive)) {
            [System.Windows.Forms.MessageBox]::Show("Source and target cannot be on the same drive!`n`nSource: $sourcePath`nTarget: $Target`n`nBoth are on: $SourceDrive", "Same Drive Error", 0, [System.Windows.Forms.MessageBoxIcon]::Error)
            return
        }
    }
    
    # Create config
    $Config = @{
        Sources = $Sources
        Target = $Target
        MaxLogSizeMB = [int]$LogSizeTextBox.Text
        RetentionYears = [int]$RetentionTextBox.Text
        CreatedTasks = if ($ExistingConfig -and $ExistingConfig.CreatedTasks) { $ExistingConfig.CreatedTasks } else { @() }
        Created = if ($ExistingConfig -and $ExistingConfig.Created) { $ExistingConfig.Created } else { (Get-Date -Format "yyyy-MM-dd HH:mm:ss") }
        LastModified = (Get-Date -Format "yyyy-MM-dd HH:mm:ss")
    }
    
    # Save configuration
    try {
        $Config | ConvertTo-Json | Set-Content -Path $ConfigPath -Encoding UTF8
    } catch {
        # Check if it's a permission issue
        $result = [System.Windows.Forms.MessageBox]::Show(
            "Failed to save configuration file:`n$ConfigPath`n`nError: $_`n`nThis may be a permissions issue. Click OK to run installation repair with administrator privileges, or Cancel to abort.",
            "Permission Error",
            [System.Windows.Forms.MessageBoxButtons]::OKCancel,
            [System.Windows.Forms.MessageBoxIcon]::Warning
        )
        
        if ($result -eq [System.Windows.Forms.DialogResult]::OK) {
            try {
                $RepairScript = Join-Path $ScriptDir "Installation-Repair.ps1"
                if (-not (Test-Path $RepairScript)) {
                    [System.Windows.Forms.MessageBox]::Show(
                        "Repair script not found: $RepairScript`n`nPlease reinstall the application.",
                        "Error",
                        [System.Windows.Forms.MessageBoxButtons]::OK,
                        [System.Windows.Forms.MessageBoxIcon]::Error
                    )
                    return
                }
                
                # Launch repair script as administrator and wait for it
                $process = Start-Process powershell -Verb RunAs -ArgumentList "-NoProfile", "-ExecutionPolicy Bypass", "-File", "`"$RepairScript`"" -PassThru -Wait
                
                # Check if repair was successful, then retry save
                if ($process.ExitCode -eq 0) {
                    try {
                        $Config | ConvertTo-Json | Set-Content -Path $ConfigPath -Encoding UTF8
                        [System.Windows.Forms.MessageBox]::Show("Configuration saved successfully after repair!", "Success", 0, [System.Windows.Forms.MessageBoxIcon]::Information)
                    } catch {
                        [System.Windows.Forms.MessageBox]::Show("Still unable to save configuration after repair: $_", "Error", 0, [System.Windows.Forms.MessageBoxIcon]::Error)
                        return
                    }
                } else {
                    [System.Windows.Forms.MessageBox]::Show("Repair was cancelled or failed. Configuration not saved.", "Cancelled", 0, [System.Windows.Forms.MessageBoxIcon]::Warning)
                    return
                }
            } catch {
                [System.Windows.Forms.MessageBox]::Show("Failed to launch repair: $_", "Error", 0, [System.Windows.Forms.MessageBoxIcon]::Error)
                return
            }
        } else {
            return
        }
    }
    
    # Check for network credentials for UNC paths
    $uncServers = @()
    foreach ($src in $Sources) {
        if ($src -match '^\\\\([^\\]+)\\') {
            $server = $matches[1]
            if ($uncServers -notcontains $server) {
                $uncServers += $server
            }
        }
    }
    
    $credentialStatus = ""
    if ($uncServers.Count -gt 0) {
        $missingCreds = @()
        foreach ($server in $uncServers) {
            $credCheck = cmdkey /list | Select-String $server
            if (-not $credCheck) {
                $missingCreds += $server
            }
        }
        
        if ($missingCreds.Count -gt 0) {
            $credentialStatus = "`n`n⚠️ WARNING: Missing network credentials for:`n  " + ($missingCreds -join "`n  ") + "`n`nAdd with: cmdkey /add:SERVER /user:USERNAME /pass:PASSWORD"
        } else {
            $credentialStatus = "`n`n✓ Network credentials found for all servers"
        }
    }
    
    # Show success message
    $msg = "Configuration saved successfully!`n`nSources: $($Sources.Count)`nTarget: $Target`n`nUse 'Manage Tasks' to create scheduled tasks.$credentialStatus"
    [System.Windows.Forms.MessageBox]::Show($msg, "Success", 0, [System.Windows.Forms.MessageBoxIcon]::Information)
    
    $StatusLabel.Text = "Configuration saved successfully!"
    $StatusLabel.ForeColor = [System.Drawing.Color]::Green
})

$CloseButton.Add_Click({
    $Form.DialogResult = [System.Windows.Forms.DialogResult]::OK
    $Form.Close()
})

# Show form
$Form.Add_Shown({$Form.Activate()})
[void]$Form.ShowDialog()
