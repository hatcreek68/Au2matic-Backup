<#

.SYNOPSIS
    TrueNAS Robocopy Backup Job
.DESCRIPTION
    Automated backup script that:
    - Reads configuration from backup-config.json
    - Backs up to year-named folders
    - Rotates logs at 25MB
    - Cleans up folders older than 2 years
    - Uses additive mode (no mirroring)
    - Secures backup folder with NTFS permissions
#>

# Get script directory and config
$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$ConfigPath = "c:\ProgramData\Au2matic Backup\backup-config.json"

# Function to show toast notification
function Show-ToastNotification {
    param(
        [string]$Title,
        [string]$Message
    )
    
    try {
        [Windows.UI.Notifications.ToastNotificationManager, Windows.UI.Notifications, ContentType = WindowsRuntime] | Out-Null
        [Windows.Data.Xml.Dom.XmlDocument, Windows.Data.Xml.Dom.XmlDocument, ContentType = WindowsRuntime] | Out-Null
        
        $AppId = 'Au2matic Backup'
        
        $ToastXml = @"
<toast>
    <visual>
        <binding template="ToastGeneric">
            <text>$Title</text>
            <text>$Message</text>
        </binding>
    </visual>
</toast>
"@
        
        $XmlDocument = [Windows.Data.Xml.Dom.XmlDocument]::new()
        $XmlDocument.LoadXml($ToastXml)
        
        $Toast = [Windows.UI.Notifications.ToastNotification]::new($XmlDocument)
        [Windows.UI.Notifications.ToastNotificationManager]::CreateToastNotifier($AppId).Show($Toast)
    } catch {
        # Silently fail if toast notifications not available
    }
}

# Check if config exists
if (-not (Test-Path $ConfigPath)) {
    Write-Error "Configuration file not found: $ConfigPath"
    Write-Error "Please run Setup-BackupJob.ps1 first"
    exit 1
}

# Load configuration
try {
    $Config = Get-Content -Path $ConfigPath -Raw | ConvertFrom-Json
}
catch {
    Write-Error "Failed to load configuration: $_"
    exit 1
}

# Check for stored credentials for UNC paths
$CredentialWarnings = @()
foreach ($Source in $Config.Sources) {
    if ($Source -match '^\\\\([^\\]+)') {
        $Server = $Matches[1]
        # Check if credentials are stored for this server
        $CredCheck = cmdkey /list | Select-String -Pattern $Server -Quiet
        if (-not $CredCheck) {
            $CredentialWarnings += "No stored credentials found for: \\$Server"
        }
    }
}

if ($CredentialWarnings.Count -gt 0) {
    Write-Warning "========================================"
    Write-Warning "CREDENTIAL WARNING"
    Write-Warning "========================================"
    foreach ($warning in $CredentialWarnings) {
        Write-Warning $warning
    }
    Write-Warning ""
    Write-Warning "Scheduled task may fail when logged off!"
    Write-Warning "To fix, run as the backup user:"
    Write-Warning "  cmdkey /add:SERVER /user:USERNAME /pass:PASSWORD"
    Write-Warning "========================================"
    Write-Warning ""
}

# Get current year for folder name
$CurrentYear = Get-Date -Format "yyyy"
$YearFolder = Join-Path $Config.Target $CurrentYear

# Create year folder if it doesn't exist
if (-not (Test-Path $YearFolder)) {
    Write-Host "Creating backup folder for year $CurrentYear..." -ForegroundColor Green
    New-Item -ItemType Directory -Path $YearFolder -Force | Out-Null
}

# Secure the target folder with NTFS permissions (admin only)
# This runs every time to ensure permissions stay correct
try {
    $TargetRoot = $Config.Target
    if (Test-Path $TargetRoot) {
        Write-Host "Verifying backup folder security..." -ForegroundColor Cyan
        
        # Get current user or SYSTEM
        $CurrentUser = [System.Security.Principal.WindowsIdentity]::GetCurrent().Name
        
        # Check if running as SYSTEM (scheduled task)
        $isSystem = $CurrentUser -eq "NT AUTHORITY\SYSTEM"
        
        # Get the ACL
        $acl = Get-Acl $TargetRoot
        
        # Disable inheritance if not already disabled
        if ($acl.AreAccessRulesProtected -eq $false) {
            Write-Host "  Removing inherited permissions..." -ForegroundColor Yellow
            $acl.SetAccessRuleProtection($true, $false)
        }
        
        # Build list of required users
        $RequiredAccess = @(
            "NT AUTHORITY\SYSTEM",
            "BUILTIN\Administrators"
        )
        
        # Add the backup user (if not running as SYSTEM, use current user)
        if ($Config.BackupUser) {
            $RequiredAccess += $Config.BackupUser
        } elseif (-not $isSystem) {
            $RequiredAccess += $CurrentUser
            # Save this user to config for future runs
            $Config | Add-Member -NotePropertyName BackupUser -NotePropertyValue $CurrentUser -Force
            $Config | ConvertTo-Json | Set-Content -Path $ConfigPath -Encoding UTF8
        }
        
        # Remove any access rules that aren't in our required list
        $ExistingRules = @($acl.Access)
        foreach ($rule in $ExistingRules) {
            if ($rule.IdentityReference.Value -notin $RequiredAccess) {
                Write-Host "  Removing unauthorized access: $($rule.IdentityReference.Value)" -ForegroundColor Yellow
                $acl.RemoveAccessRule($rule) | Out-Null
            }
        }
        
        # Ensure all required users have full control
        foreach ($identity in $RequiredAccess) {
            $existingRule = $acl.Access | Where-Object { 
                $_.IdentityReference.Value -eq $identity -and 
                $_.FileSystemRights -eq "FullControl" -and
                $_.InheritanceFlags -eq "ContainerInherit, ObjectInherit"
            }
            
            if (-not $existingRule) {
                Write-Host "  Granting full control to: $identity" -ForegroundColor Green
                $rule = New-Object System.Security.AccessControl.FileSystemAccessRule(
                    $identity, "FullControl", 
                    "ContainerInherit,ObjectInherit", "None", "Allow"
                )
                $acl.AddAccessRule($rule)
            }
        }
        
        # Apply the ACL
        Set-Acl -Path $TargetRoot -AclObject $acl
        Write-Host "  Backup folder security verified" -ForegroundColor Green
    }
} catch {
    Write-Warning "Failed to secure backup folder: $_"
    Write-Warning "Continuing with backup, but folder may not be properly secured."
}

# Setup log file path in ProgramData (not Program Files)
$LogDir = "c:\ProgramData\Au2matic Backup"
$LogFile = Join-Path $LogDir "backup-log.txt"

# Check log file size and truncate if needed
if (Test-Path $LogFile) {
    $LogSize = (Get-Item $LogFile).Length / 1MB
    if ($LogSize -gt $Config.MaxLogSizeMB) {
        Write-Host "Log file exceeded $($Config.MaxLogSizeMB)MB, truncating..." -ForegroundColor Yellow
        # Keep only the last 20% of the file
        $Content = Get-Content $LogFile -Tail 10000
        Set-Content -Path $LogFile -Value $Content -Force
    }
}

# Log start
$StartTime = Get-Date
$SourcesList = ($Config.Sources -join ", ")
$LogHeader = @"

========================================
Backup Started: $($StartTime.ToString("yyyy-MM-dd HH:mm:ss"))
Sources: $SourcesList
Target: $YearFolder
========================================

"@
Add-Content -Path $LogFile -Value $LogHeader

Write-Host "Starting backup..." -ForegroundColor Cyan
Write-Host "Sources: $($Config.Sources.Count) location(s)" -ForegroundColor White
Write-Host "Target:  $YearFolder" -ForegroundColor White
Write-Host "Log:     $LogFile" -ForegroundColor White
Write-Host ""

# Check disk space before starting
Write-Host "Checking disk space..." -ForegroundColor Cyan

# Get target drive
$TargetDrive = $null
if ($Config.Target -match '^([A-Z]):') {
    $TargetDrive = $matches[1] + ':'
} elseif ($Config.Target -match '^\\\\\\\\([^\\\\]+)\\\\([^\\\\]+)') {
    # UNC path - can't easily check remote space, skip check
    Write-Host "  Target is UNC path, skipping space check" -ForegroundColor Gray
}

if ($TargetDrive) {
    try {
        # Get available space on target drive
        $TargetVolume = Get-Volume -DriveLetter $TargetDrive.TrimEnd(':') -ErrorAction Stop
        $AvailableSpaceGB = [math]::Round($TargetVolume.SizeRemaining / 1GB, 2)
        
        # Calculate total size of all sources
        $TotalSourceSizeGB = 0
        foreach ($Source in $Config.Sources) {
            if (Test-Path -LiteralPath $Source) {
                $SourceSize = (Get-ChildItem -LiteralPath $Source -Recurse -File -ErrorAction SilentlyContinue | Measure-Object -Property Length -Sum).Sum
                $TotalSourceSizeGB += [math]::Round($SourceSize / 1GB, 2)
            }
        }
        
        Write-Host "  Available space: $AvailableSpaceGB GB" -ForegroundColor White
        Write-Host "  Estimated needed: $TotalSourceSizeGB GB" -ForegroundColor White
        
        # Require at least 10GB buffer space
        $RequiredSpace = $TotalSourceSizeGB + 10
        
        if ($AvailableSpaceGB -lt $RequiredSpace) {
            $ErrorMsg = @"
BACKUP ABORTED - INSUFFICIENT DISK SPACE

Target Drive: $TargetDrive
Available Space: $AvailableSpaceGB GB
Estimated Required: $RequiredSpace GB (includes 10GB buffer)
Shortfall: $([math]::Round($RequiredSpace - $AvailableSpaceGB, 2)) GB

Please free up disk space on the target drive and try again.
"@
            Write-Host ""
            Write-Host $ErrorMsg -ForegroundColor Red
            Add-Content -Path $LogFile -Value "`n$ErrorMsg"
            
            # Show toast notification for insufficient space
            Show-ToastNotification -Title "Backup Aborted" -Message "Insufficient disk space. Need $RequiredSpace GB, only $AvailableSpaceGB GB available."
            
            # Show popup if running interactively
            if ([Environment]::UserInteractive) {
                Add-Type -AssemblyName System.Windows.Forms
                [System.Windows.Forms.MessageBox]::Show($ErrorMsg, "Backup Aborted - Insufficient Disk Space", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Error)
            }
            
            exit 1
        }
        
        Write-Host "  Disk space check passed" -ForegroundColor Green
    } catch {
        Write-Host "  Warning: Could not check disk space: $_" -ForegroundColor Yellow
    }
}

# Show toast notification that backup is starting
Show-ToastNotification -Title "Backup Started" -Message "Backing up $($Config.Sources.Count) source(s) to $($Config.Target)"

Write-Host ""

# Backup each source
$AllSuccess = $true
$SourceNumber = 0
foreach ($Source in $Config.Sources) {
    $SourceNumber++
    Write-Host "[$SourceNumber/$($Config.Sources.Count)] Backing up: $Source" -ForegroundColor Cyan
    
    # Validate source exists
    if (-not (Test-Path -LiteralPath $Source)) {
        Write-Host "  WARNING: Source does not exist, skipping!" -ForegroundColor Yellow
        $WarningLog = "WARNING: Source '$Source' does not exist, skipped at $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')"
        Add-Content -Path $LogFile -Value $WarningLog
        continue
    }
    
    # Create subdirectory in year folder for this source
    # Use last part of the path as folder name (e.g., \\server\share\folder -> folder)
    $PathParts = $Source.TrimEnd('\\').Split('\')
    $FolderName = $PathParts[-1]
    
    # If it's just \\server\share, combine them
    if ($PathParts.Count -le 3) {
        $FolderName = $PathParts[-2] + '_' + $PathParts[-1]
    }
    
    $SourceBackupFolder = Join-Path $YearFolder $FolderName
    
    if (-not (Test-Path $SourceBackupFolder)) {
        New-Item -ItemType Directory -Path $SourceBackupFolder -Force | Out-Null
    }
    
    # Robocopy parameters
    # /E - Copy subdirectories, including empty ones
    # /COPY:DAT - Copy Data, Attributes, and Timestamps (not security/auditing info which requires admin)
    # /DCOPY:DAT - Copy directory timestamps and attributes
    # /R:3 - Retry 3 times on failed copies
    # /W:10 - Wait 10 seconds between retries
    # /MT:8 - Multi-threaded (8 threads)
    # /NP - No progress percentage in log
    # /LOG+ - Append to log file
    # /TEE - Output to console and log file
    # /XJ - Exclude junction points
    # /XD - Exclude directories (system folders)
    $RobocopyArgs = @(
        $Source,
        $SourceBackupFolder,
        "/E",
        "/COPY:DAT",
        "/DCOPY:DAT",
        "/R:3",
        "/W:10",
        "/MT:8",
        "/NP",
        "/LOG+:$LogFile",
        "/TEE",
        "/XJ",
        "/XD", "`$RECYCLE.BIN", "System Volume Information"
    )
    
    # Run robocopy
    & robocopy $RobocopyArgs
    
    # Robocopy exit codes: 0-7 are success, 8+ are errors
    $ExitCode = $LASTEXITCODE
    $Success = $ExitCode -lt 8
    
    if ($Success) {
        Write-Host "  Completed successfully (Exit Code: $ExitCode)" -ForegroundColor Green
    } else {
        Write-Host "  Completed with errors (Exit Code: $ExitCode)" -ForegroundColor Red
        $AllSuccess = $false
    }
    Write-Host ""
}

# Final success status
$Success = $AllSuccess

# Log end
$EndTime = Get-Date
$Duration = $EndTime - $StartTime
$LogFooter = @"

========================================
Backup Finished: $($EndTime.ToString("yyyy-MM-dd HH:mm:ss"))
Duration: $($Duration.ToString("hh\:mm\:ss"))
Exit Code: $ExitCode $(if ($Success) { "(Success)" } else { "(Error)" })
========================================

"@
Add-Content -Path $LogFile -Value $LogFooter

Write-Host ""
if ($Success) {
    Write-Host "Backup completed successfully!" -ForegroundColor Green
    Show-ToastNotification -Title "Backup Complete" -Message "All $($Config.Sources.Count) source(s) backed up successfully in $($Duration.ToString("hh\:mm\:ss"))"
} else {
    Write-Host "Backup completed with errors (Exit Code: $ExitCode)" -ForegroundColor Red
    Show-ToastNotification -Title "Backup Complete (With Errors)" -Message "Backup finished with errors. Exit Code: $ExitCode. Check log for details."
}
Write-Host "Duration: $($Duration.ToString("hh\:mm\:ss"))" -ForegroundColor White

# Cleanup old backup folders (older than retention period)
Write-Host ""
Write-Host "Checking for old backup folders to cleanup..." -ForegroundColor Cyan

$RetentionDate = (Get-Date).AddYears(-$Config.RetentionYears)
$OldFolders = Get-ChildItem -Path $Config.Target -Directory | Where-Object {
    # Check if folder name is a year (4 digits)
    $_.Name -match '^\d{4}$' -and [int]$_.Name -lt $RetentionDate.Year
}

if ($OldFolders) {
    foreach ($Folder in $OldFolders) {
        Write-Host "Deleting old backup folder: $($Folder.Name) (older than $($Config.RetentionYears) years)" -ForegroundColor Yellow
        try {
            Remove-Item -Path $Folder.FullName -Recurse -Force -ErrorAction Stop
            $CleanupLog = "Deleted old backup folder: $($Folder.Name) on $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')"
            Add-Content -Path $LogFile -Value $CleanupLog
            Write-Host "  Deleted successfully" -ForegroundColor Green
        }
        catch {
            Write-Host "  Error deleting folder: $_" -ForegroundColor Red
            $ErrorLog = "Error deleting old backup folder $($Folder.Name): $_"
            Add-Content -Path $LogFile -Value $ErrorLog
        }
    }
} else {
    Write-Host "No old backup folders to cleanup." -ForegroundColor Gray
}

Write-Host ""
Write-Host "Backup job complete. Check log for details: $LogFile" -ForegroundColor Green

# Exit with appropriate code
exit $(if ($Success) { 0 } else { $ExitCode })
