<#
.SYNOPSIS
    Manage scheduled tasks for Au2matic Backup
.DESCRIPTION
    GUI for creating, viewing, and deleting scheduled backup tasks
    Must run as Administrator to create/delete tasks
#>

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

# Get script directory
if ($PSScriptRoot) {
    $ScriptDir = $PSScriptRoot
} elseif ($MyInvocation.MyCommand.Path) {
    $ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
} else {
    $ScriptDir = Split-Path -Parent ([System.Diagnostics.Process]::GetCurrentProcess().MainModule.FileName)
}

$ConfigDir = "c:\ProgramData\Au2matic Backup"
$ConfigPath = Join-Path $ConfigDir "backup-config.json"
$BackupScriptPath = Join-Path $ScriptDir "Run-Backup.ps1"

# Check if running as administrator
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)

if (-not $isAdmin) {
    [System.Windows.Forms.MessageBox]::Show(
        "This tool requires administrator privileges to manage scheduled tasks.`n`nPlease run as Administrator.",
        "Administrator Required",
        [System.Windows.Forms.MessageBoxButtons]::OK,
        [System.Windows.Forms.MessageBoxIcon]::Warning
    )
    exit 1
}

# Load config
$Config = $null
if (Test-Path $ConfigPath) {
    try {
        $Config = Get-Content -Path $ConfigPath -Raw | ConvertFrom-Json
    } catch {
        [System.Windows.Forms.MessageBox]::Show(
            "Failed to load configuration file:`n$ConfigPath`n`nError: $_",
            "Configuration Error",
            [System.Windows.Forms.MessageBoxButtons]::OK,
            [System.Windows.Forms.MessageBoxIcon]::Error
        )
        exit 1
    }
} else {
    [System.Windows.Forms.MessageBox]::Show(
        "Configuration file not found:`n$ConfigPath`n`nPlease run Setup first.",
        "Configuration Missing",
        [System.Windows.Forms.MessageBoxButtons]::OK,
        [System.Windows.Forms.MessageBoxIcon]::Warning
    )
    exit 1
}

# Function to get all Au2matic Backup tasks
function Get-BackupTasks {
    try {
        return Get-ScheduledTask | Where-Object { $_.Description -like "Au2matic Backup:*" }
    } catch {
        return @()
    }
}

# Function to refresh task list
function Refresh-TaskList {
    $TaskListBox.Items.Clear()
    $tasks = Get-BackupTasks
    
    if ($tasks.Count -eq 0) {
        [void]$TaskListBox.Items.Add("(No scheduled tasks found)")
        $DeleteButton.Enabled = $false
        $RunNowButton.Enabled = $false
    } else {
        foreach ($task in $tasks) {
            $status = $task.State
            $trigger = if ($task.Triggers.Count -gt 0) { 
                $t = $task.Triggers[0]
                if ($t.CimClass.CimClassName -match "Daily") { "Daily" }
                elseif ($t.CimClass.CimClassName -match "Weekly") { "Weekly" }
                elseif ($t.CimClass.CimClassName -match "Time") { "Once" }
                else { "Custom" }
            } else { "No trigger" }
            
            [void]$TaskListBox.Items.Add("$($task.TaskName) | $status | $trigger")
        }
        $DeleteButton.Enabled = $true
        $RunNowButton.Enabled = $true
    }
}

# Create main form
$Form = New-Object System.Windows.Forms.Form
$Form.Text = "Manage Backup Tasks"
$Form.StartPosition = "CenterScreen"
$Form.Size = New-Object System.Drawing.Size(650, 550)
$Form.FormBorderStyle = "FixedDialog"
$Form.MaximizeBox = $false

$yPos = 10

# Info label for unattended mode
$UnattendedLabel = New-Object System.Windows.Forms.Label
$UnattendedLabel.Text = "To run backups unattended (when logged off), edit the scheduled task and set 'Run whether user is logged on or not'."
$UnattendedLabel.Location = New-Object System.Drawing.Point(10, $yPos)
$UnattendedLabel.Size = New-Object System.Drawing.Size(620, 35)
$UnattendedLabel.Font = New-Object System.Drawing.Font("Segoe UI", 9, [System.Drawing.FontStyle]::Italic)
$UnattendedLabel.ForeColor = [System.Drawing.Color]::DarkOrange
$Form.Controls.Add($UnattendedLabel)

$yPos += 40

# Existing tasks section
$TasksLabel = New-Object System.Windows.Forms.Label
$TasksLabel.Text = "Existing Scheduled Tasks:"
$TasksLabel.Location = New-Object System.Drawing.Point(10, $yPos)
$TasksLabel.Size = New-Object System.Drawing.Size(620, 20)
$TasksLabel.Font = New-Object System.Drawing.Font("Segoe UI", 10, [System.Drawing.FontStyle]::Bold)
$Form.Controls.Add($TasksLabel)

$yPos += 25

$TaskListBox = New-Object System.Windows.Forms.ListBox
$TaskListBox.Location = New-Object System.Drawing.Point(10, $yPos)
$TaskListBox.Size = New-Object System.Drawing.Size(620, 120)
$TaskListBox.Font = New-Object System.Drawing.Font("Consolas", 9)
$Form.Controls.Add($TaskListBox)

$yPos += 125

# Task action buttons
$DeleteButton = New-Object System.Windows.Forms.Button
$DeleteButton.Location = New-Object System.Drawing.Point(10, $yPos)
$DeleteButton.Size = New-Object System.Drawing.Size(120, 30)
$DeleteButton.Text = "Delete Selected"
$DeleteButton.Font = New-Object System.Drawing.Font("Segoe UI", 9)
$DeleteButton.ForeColor = [System.Drawing.Color]::DarkRed
$Form.Controls.Add($DeleteButton)

$RunNowButton = New-Object System.Windows.Forms.Button
$RunNowButton.Location = New-Object System.Drawing.Point(135, $yPos)
$RunNowButton.Size = New-Object System.Drawing.Size(120, 30)
$RunNowButton.Text = "Run Now"
$RunNowButton.Font = New-Object System.Drawing.Font("Segoe UI", 9)
$Form.Controls.Add($RunNowButton)

$RefreshButton = New-Object System.Windows.Forms.Button
$RefreshButton.Location = New-Object System.Drawing.Point(260, $yPos)
$RefreshButton.Size = New-Object System.Drawing.Size(100, 30)
$RefreshButton.Text = "Refresh"
$RefreshButton.Font = New-Object System.Drawing.Font("Segoe UI", 9)
$Form.Controls.Add($RefreshButton)

$yPos += 45

# Create new task section
$NewTaskLabel = New-Object System.Windows.Forms.Label
$NewTaskLabel.Text = "Create New Scheduled Task:"
$NewTaskLabel.Location = New-Object System.Drawing.Point(10, $yPos)
$NewTaskLabel.Size = New-Object System.Drawing.Size(620, 20)
$NewTaskLabel.Font = New-Object System.Drawing.Font("Segoe UI", 10, [System.Drawing.FontStyle]::Bold)
$Form.Controls.Add($NewTaskLabel)

$yPos += 25

# Task name
$NameLabel = New-Object System.Windows.Forms.Label
$NameLabel.Text = "Task Name:"
$NameLabel.Location = New-Object System.Drawing.Point(10, $yPos)
$NameLabel.Size = New-Object System.Drawing.Size(100, 20)
$Form.Controls.Add($NameLabel)

$NameTextBox = New-Object System.Windows.Forms.TextBox
$NameTextBox.Location = New-Object System.Drawing.Point(110, $yPos)
$NameTextBox.Size = New-Object System.Drawing.Size(520, 25)
$NameTextBox.Font = New-Object System.Drawing.Font("Segoe UI", 9)
$NameTextBox.Text = "Au2matic-Backup-" + (Get-Date -Format "yyyyMMdd-HHmmss")
$Form.Controls.Add($NameTextBox)

$yPos += 35

# Schedule type
$ScheduleLabel = New-Object System.Windows.Forms.Label
$ScheduleLabel.Text = "Schedule:"
$ScheduleLabel.Location = New-Object System.Drawing.Point(10, $yPos)
$ScheduleLabel.Size = New-Object System.Drawing.Size(100, 20)
$Form.Controls.Add($ScheduleLabel)

$ScheduleCombo = New-Object System.Windows.Forms.ComboBox
$ScheduleCombo.Location = New-Object System.Drawing.Point(110, $yPos)
$ScheduleCombo.Size = New-Object System.Drawing.Size(150, 25)
$ScheduleCombo.DropDownStyle = "DropDownList"
[void]$ScheduleCombo.Items.Add("Daily")
[void]$ScheduleCombo.Items.Add("Weekly")
[void]$ScheduleCombo.Items.Add("Once")
$ScheduleCombo.SelectedIndex = 0
$Form.Controls.Add($ScheduleCombo)

# Time
$TimeLabel = New-Object System.Windows.Forms.Label
$TimeLabel.Text = "At:"
$TimeLabel.Location = New-Object System.Drawing.Point(280, $yPos)
$TimeLabel.Size = New-Object System.Drawing.Size(30, 20)
$Form.Controls.Add($TimeLabel)

$TimePicker = New-Object System.Windows.Forms.DateTimePicker
$TimePicker.Location = New-Object System.Drawing.Point(310, $yPos)
$TimePicker.Size = New-Object System.Drawing.Size(100, 25)
$TimePicker.Format = [System.Windows.Forms.DateTimePickerFormat]::Time
$TimePicker.ShowUpDown = $true
$TimePicker.Value = (Get-Date).Date.AddHours(2)
$Form.Controls.Add($TimePicker)

$yPos += 35

# User account

$UserLabel = New-Object System.Windows.Forms.Label
$UserLabel.Text = "Run as: Current User (network access supported)"
$UserLabel.Location = New-Object System.Drawing.Point(10, $yPos)
$UserLabel.Size = New-Object System.Drawing.Size(400, 20)
$UserLabel.Font = New-Object System.Drawing.Font("Segoe UI", 9, [System.Drawing.FontStyle]::Bold)
$Form.Controls.Add($UserLabel)

$yPos += 30

# Create button
$CreateButton = New-Object System.Windows.Forms.Button
$CreateButton.Location = New-Object System.Drawing.Point(10, $yPos)
$CreateButton.Size = New-Object System.Drawing.Size(150, 35)
$CreateButton.Text = "Create Task"
$CreateButton.Font = New-Object System.Drawing.Font("Segoe UI", 10, [System.Drawing.FontStyle]::Bold)
$CreateButton.BackColor = [System.Drawing.Color]::LightGreen
$Form.Controls.Add($CreateButton)

$yPos += 45

# Status label
$StatusLabel = New-Object System.Windows.Forms.Label
$StatusLabel.Location = New-Object System.Drawing.Point(10, $yPos)
$StatusLabel.Size = New-Object System.Drawing.Size(620, 40)
$StatusLabel.Font = New-Object System.Drawing.Font("Segoe UI", 9)
$StatusLabel.ForeColor = [System.Drawing.Color]::DarkBlue
$StatusLabel.Text = ""
$Form.Controls.Add($StatusLabel)

$yPos += 50

# Close button
$CloseButton = New-Object System.Windows.Forms.Button
$CloseButton.Location = New-Object System.Drawing.Point(530, $yPos)
$CloseButton.Size = New-Object System.Drawing.Size(100, 30)
$CloseButton.Text = "Close"
$CloseButton.Font = New-Object System.Drawing.Font("Segoe UI", 9)
$Form.Controls.Add($CloseButton)

# Event handlers
$RefreshButton.Add_Click({
    Refresh-TaskList
    $StatusLabel.Text = "Task list refreshed"
    $StatusLabel.ForeColor = [System.Drawing.Color]::Green
})

$DeleteButton.Add_Click({
    if ($TaskListBox.SelectedIndex -lt 0 -or $TaskListBox.SelectedItem -eq "(No scheduled tasks found)") {
        $StatusLabel.Text = "Please select a task to delete"
        $StatusLabel.ForeColor = [System.Drawing.Color]::Red
        return
    }
    
    $selected = $TaskListBox.SelectedItem.ToString()
    $taskName = $selected.Split('|')[0].Trim()
    
    $result = [System.Windows.Forms.MessageBox]::Show(
        "Delete task: $taskName ?",
        "Confirm Delete",
        [System.Windows.Forms.MessageBoxButtons]::YesNo,
        [System.Windows.Forms.MessageBoxIcon]::Warning
    )
    
    if ($result -eq [System.Windows.Forms.DialogResult]::Yes) {
        try {
            Unregister-ScheduledTask -TaskName $taskName -Confirm:$false -ErrorAction Stop
            
            # Remove from config
            if ($Config.CreatedTasks -contains $taskName) {
                $Config.CreatedTasks = @($Config.CreatedTasks | Where-Object { $_ -ne $taskName })
                $Config.LastModified = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
                $Config | ConvertTo-Json | Set-Content -Path $ConfigPath -Encoding UTF8
            }
            
            Refresh-TaskList
            $StatusLabel.Text = "Task deleted: $taskName"
            $StatusLabel.ForeColor = [System.Drawing.Color]::Green
        } catch {
            $StatusLabel.Text = "Failed to delete task: $_"
            $StatusLabel.ForeColor = [System.Drawing.Color]::Red
        }
    }
})

$RunNowButton.Add_Click({
    if ($TaskListBox.SelectedIndex -lt 0 -or $TaskListBox.SelectedItem -eq "(No scheduled tasks found)") {
        $StatusLabel.Text = "Please select a task to run"
        $StatusLabel.ForeColor = [System.Drawing.Color]::Red
        return
    }
    
    $selected = $TaskListBox.SelectedItem.ToString()
    $taskName = $selected.Split('|')[0].Trim()
    
    try {
        Start-ScheduledTask -TaskName $taskName -ErrorAction Stop
        $StatusLabel.Text = "Task started: $taskName"
        $StatusLabel.ForeColor = [System.Drawing.Color]::Green
    } catch {
        $StatusLabel.Text = "Failed to run task: $_"
        $StatusLabel.ForeColor = [System.Drawing.Color]::Red
    }
})

$CreateButton.Add_Click({
    $taskName = $NameTextBox.Text.Trim()
    
    if ([string]::IsNullOrWhiteSpace($taskName)) {
        $StatusLabel.Text = "Please enter a task name"
        $StatusLabel.ForeColor = [System.Drawing.Color]::Red
        return
    }
    
    # Check if task already exists
    try {
        $existing = Get-ScheduledTask -TaskName $taskName -ErrorAction SilentlyContinue
        if ($existing) {
            $StatusLabel.Text = "Task already exists: $taskName"
            $StatusLabel.ForeColor = [System.Drawing.Color]::Red
            return
        }
    } catch {}
    
    try {
        # Create action
        $action = New-ScheduledTaskAction -Execute "powershell.exe" -Argument "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$BackupScriptPath`""
        
        # Create trigger based on schedule type
        $scheduleType = $ScheduleCombo.SelectedItem
        $time = $TimePicker.Value
        
        if ($scheduleType -eq "Daily") {
            $trigger = New-ScheduledTaskTrigger -Daily -At $time
        } elseif ($scheduleType -eq "Weekly") {
            $trigger = New-ScheduledTaskTrigger -Weekly -DaysOfWeek Monday -At $time
        } else {
            $trigger = New-ScheduledTaskTrigger -Once -At $time
        }
        
        # Always create principal as current user
        $principal = New-ScheduledTaskPrincipal -UserId $env:USERNAME -LogonType Interactive -RunLevel Highest
        
        # Create settings
        $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable
        
        # Build description with config info
        $description = "Au2matic Backup: $($Config.Sources.Count) source(s) -> $($Config.Target)"
        
        # Register task
        Register-ScheduledTask -TaskName $taskName -Action $action -Trigger $trigger -Principal $principal -Settings $settings -Description $description -ErrorAction Stop
        
        # Add to config
        if (-not $Config.CreatedTasks) {
            $Config.CreatedTasks = @()
        }
        if ($Config.CreatedTasks -notcontains $taskName) {
            $Config.CreatedTasks = [array]$Config.CreatedTasks + $taskName
            $Config.LastModified = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
            $Config | ConvertTo-Json | Set-Content -Path $ConfigPath -Encoding UTF8
        }
        
        Refresh-TaskList
        $StatusLabel.Text = "Task created successfully: $taskName"
        $StatusLabel.ForeColor = [System.Drawing.Color]::Green
        
        # Generate new default name for next task
        $NameTextBox.Text = "Au2matic-Backup-" + (Get-Date -Format "yyyyMMdd-HHmmss")
        
    } catch {
        $StatusLabel.Text = "Failed to create task: $_"
        $StatusLabel.ForeColor = [System.Drawing.Color]::Red
    }
})

$CloseButton.Add_Click({
    $Form.Close()
})

# Initial refresh
Refresh-TaskList

# Show form
$Form.Add_Shown({$Form.Activate()})
[void]$Form.ShowDialog()
