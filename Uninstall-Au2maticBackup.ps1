<#
.SYNOPSIS
    Uninstall script for Au2matic Backup
.DESCRIPTION
    Removes all scheduled tasks created by Au2matic Backup and optionally deletes configuration
#>

param(
    [switch]$KeepConfig,
    [switch]$KeepBackups
)

Write-Host ""
Write-Host "=== Au2matic Backup Uninstaller ===" -ForegroundColor Cyan
Write-Host ""

$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$ConfigPath = Join-Path $ScriptDir "backup-config.json"

# Check if running as administrator
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)

if (-not $isAdmin) {
    Write-Host "Administrator privileges required to remove scheduled tasks." -ForegroundColor Yellow
    Write-Host ""
    $response = Read-Host "Relaunch as Administrator? (Y/N)"
    if ($response -eq 'Y' -or $response -eq 'y') {
        Start-Process powershell -Verb RunAs -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`"" -Wait
        exit
    } else {
        Write-Host "Uninstall cancelled." -ForegroundColor Red
        exit
    }
}

# Find all tasks created by Au2matic Backup (by description)
Write-Host "Searching for scheduled tasks..." -ForegroundColor White
$AppTasks = Get-ScheduledTask | Where-Object { $_.Description -like "Au2matic Backup:*" }

# Also check config file for task names
$ConfigTasks = @()
if (Test-Path $ConfigPath) {
    try {
        $Config = Get-Content -Path $ConfigPath -Raw | ConvertFrom-Json
        if ($Config.CreatedTasks) {
            $ConfigTasks = $Config.CreatedTasks
            Write-Host "Found $($ConfigTasks.Count) task(s) in config file" -ForegroundColor Gray
        }
    } catch {
        Write-Host "Warning: Could not read config file" -ForegroundColor Yellow
    }
}

# Combine both methods (unique tasks only)
$AllTaskNames = @($AppTasks | ForEach-Object { $_.TaskName }) + $ConfigTasks | Select-Object -Unique

if ($AllTaskNames.Count -eq 0) {
    Write-Host "No scheduled tasks found." -ForegroundColor Gray
} else {
    Write-Host "Found $($AllTaskNames.Count) scheduled task(s) to remove:" -ForegroundColor Yellow
    foreach ($taskName in $AllTaskNames) {
        Write-Host "  - $taskName" -ForegroundColor White
    }
    Write-Host ""
    
    $response = Read-Host "Remove these tasks? (Y/N)"
    if ($response -eq 'Y' -or $response -eq 'y') {
        foreach ($taskName in $AllTaskNames) {
            try {
                Unregister-ScheduledTask -TaskName $taskName -Confirm:$false -ErrorAction Stop
                Write-Host "  ✓ Removed: $taskName" -ForegroundColor Green
            } catch {
                Write-Host "  ✗ Failed to remove: $taskName - $_" -ForegroundColor Red
            }
        }
    } else {
        Write-Host "Skipped task removal." -ForegroundColor Gray
    }
}

Write-Host ""

# Handle configuration file
if (Test-Path $ConfigPath) {
    if (-not $KeepConfig) {
        Write-Host "Configuration file found: $ConfigPath" -ForegroundColor White
        $response = Read-Host "Delete configuration file? (Y/N)"
        if ($response -eq 'Y' -or $response -eq 'y') {
            try {
                Remove-Item -Path $ConfigPath -Force
                Write-Host "  ✓ Configuration deleted" -ForegroundColor Green
            } catch {
                Write-Host "  ✗ Failed to delete configuration: $_" -ForegroundColor Red
            }
        } else {
            Write-Host "  Configuration kept" -ForegroundColor Gray
        }
    } else {
        Write-Host "Configuration kept (as requested)" -ForegroundColor Gray
    }
}

Write-Host ""

# Handle backup data
if (-not $KeepBackups -and $Config -and $Config.Target) {
    $TargetPath = $Config.Target
    if (Test-Path $TargetPath) {
        Write-Host "Backup data location: $TargetPath" -ForegroundColor White
        Write-Host "WARNING: This will delete all backup data!" -ForegroundColor Red
        $response = Read-Host "Delete backup data? (Y/N)"
        if ($response -eq 'Y' -or $response -eq 'y') {
            $confirm = Read-Host "Are you ABSOLUTELY sure? Type 'DELETE' to confirm"
            if ($confirm -eq 'DELETE') {
                try {
                    # Only delete year folders, keep scripts
                    $yearFolders = Get-ChildItem -Path $TargetPath -Directory | Where-Object { $_.Name -match '^\d{4}$' }
                    foreach ($folder in $yearFolders) {
                        Remove-Item -Path $folder.FullName -Recurse -Force
                        Write-Host "  ✓ Deleted: $($folder.Name)" -ForegroundColor Green
                    }
                    
                    # Delete log files
                    Get-ChildItem -Path $TargetPath -Filter "backup-log*.txt" | Remove-Item -Force
                    Write-Host "  ✓ Deleted log files" -ForegroundColor Green
                } catch {
                    Write-Host "  ✗ Failed to delete backup data: $_" -ForegroundColor Red
                }
            } else {
                Write-Host "  Backup data deletion cancelled" -ForegroundColor Gray
            }
        } else {
            Write-Host "  Backup data kept" -ForegroundColor Gray
        }
    }
}

Write-Host ""
Write-Host "=== Uninstall Complete ===" -ForegroundColor Green
Write-Host ""
Write-Host "To complete uninstall, manually delete:" -ForegroundColor White
Write-Host "  - $ScriptDir" -ForegroundColor Gray
Write-Host ""
