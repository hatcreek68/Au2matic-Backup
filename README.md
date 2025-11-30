# Au2matic Backup

This tool provides the critical "2" in a 3-2-1 backup strategy, by automatically creating a 2nd local copy of your data.  The tool is a GUI wrapper for robocopy, but adds convenient features like file browsing to select source and target directories, logic to create a scheduled task, and a basic retention policy. The tool sets target directory permsissions so only the backup user and PC admins can view the copied data. 

## 3-2-1 Backup Strategy

- **3 copies** of your data (original + 2 backups)
- **2 different media types** (eg. NAS + copy on PC with 2nd HDD or external drive)
- **1 offsite copy** (for disaster recovery)

This tool handles the **"2 different media"** requirement by copying from one device (such as a NAS) to a local disk, providing protection against failure, corruption, or accidental deletion of the primary data.

---

## Manual Installation

1. **Create the Program Folder**
   - Manually create a folder:  
     `C:\Program Files\Au2matic Backup`

2. **Copy Scripts**
   - Copy all `.ps1` files and the `README.md` into this folder.

3. **Compile the Setup Script**
   - Run the following in PowerShell (as Administrator):
     ```powershell
     .\Compile-PS1-to-Exe.ps1
     ```
   - This will generate `Setup-BackupJob.exe` in the same folder.

4. **(Optional) Add Shortcut to Start Menu**
   - Right-click `Setup-BackupJob.exe` → **Create shortcut**
   - Move the shortcut to:
     ```
     C:\ProgramData\Microsoft\Windows\Start Menu\Programs
     ```
   - The shortcut will now appear in the Start Menu under "Programs".

**Tip:**  
You can rename the shortcut for easier identification (eg. Au2matic Backup)

---

## Features

- **Year-Based Organization**: Backups saved to folders named by current year (e.g., `2025/`)
- **Smart Log Management**: Rotates logs, default limit: 25MB
- **Automatic Cleanup**: Configure timeframe (in years) for data retention
- **Archive Style Backup**: Preserves all files (no mirror mode, won't duplicate accidental deletes)
- **Multiple Sources**: Configure multiple sources
- **Scheduled Task**: Optionally configure automated daily execution (Requires Admin)
- **UNC Path Support**: UNC required (vs. mapped drive letters) to allow unattended runs

## Quick Start

### 1. Initial Setup

Run the GUI setup:

```powershell
.\Setup-BackupJob.ps1
```

You'll configure:
- **Sources**: UNC paths to your TrueNAS shares (e.g., `\\truenas\photos`, `\\truenas\documents`)
- **Target**: Local disk where backups are saved (default: same directory as scripts)
- **Schedule**: Optional daily automated backup task
- **Retention**: How many years to keep old backups (default: 2 years)

**Important**: Use UNC paths (\\\\server\\share), not mapped drives, so backups work when logged off.

### 2. Run Backup Manually

To run a backup immediately, open **Windows PowerShell** and execute:

```powershell
.\Run-Backup.ps1
```

This will use your current configuration and log output to the current year's folder.  
Check `backup-log.txt` for results and any warnings.

## File Structure

d:\TrueNAS backup\
├── Setup-BackupJob.ps1      # GUI setup (Au2matic Backup)
├── Run-Backup.ps1            # Main backup script (runs daily)
├── backup-config.json        # Configuration file (auto-generated)
├── backup-log.txt            # Current log file
├── backup-log-*.txt          # Archived logs (when rotated)
├── 2025\                     # Year folder (auto-created)
│   ├── truenas_photos\       # Backup of \\truenas\photos
│   ├── truenas_documents\    # Backup of \\truenas\documents
│   └── synology_media\       # Backup of \\synology\media
├── 2024\                     # Previous year
└── README.md                 # This file
```

Each source gets its own subfolder under the year directory, organized and isolated.

## Configuration

The `backup-config.json` file contains:

```json
{
  "Sources": [
    "\\\\truenas\\photos",
    "\\\\truenas\\documents",
    "\\\\synology\\media"
  ],
  "Target": "d:\\TrueNAS backup",
  "MaxLogSizeMB": 25,
  "RetentionYears": 2,
  "Created": "2025-11-29 12:00:00",
  "LastModified": "2025-11-29 14:00:00"
}
```

You can edit this file directly or use the GUI setup to modify settings.

## Why This Tool?

### The 3-2-1 Problem
Most home users rely solely on their NAS for data storage. While NAS setups can include snapshots and RAID storage, if the NAS fails, or data is lost from user error or system failure, your only copy of memorable photographs or critcal documents. This tool is intended to create the "second local copy" on a different device or media.


## Robocopy Parameters

The backup uses these safe, additive parameters:

- `/E` - Copy all subdirectories (including empty ones)
- `/COPYALL` - Copy all file information (timestamps, attributes, security)
- `/R:3` - Retry 3 times on failures
- `/W:10` - Wait 10 seconds between retries
- `/MT:8` - Use 8 threads for faster copying
- `/XJ` - Exclude junction points (avoid loops)
- `/XD` - Exclude system folders ($RECYCLE.BIN, etc.)

**No `/MIR` flag** - This ensures additive backup that preserves files even if deleted from source.

## Log Management

- Logs are stored in the current year's folder
- When a log exceeds 25MB, it's automatically archived with a timestamp
- Example: `backup-log-20251129-143022.txt`
- Log size can be adjusted in `backup-config.json`

## Retention Policy

- Backups are organized by year (folder name = year)
- Folders older than 2 years are automatically deleted
- Retention period can be adjusted in `backup-config.json`
- Cleanup runs after each backup

## Security & Access Control

### Automatic Folder Security

**The backup script automatically secures the target folder** every time it runs by enforcing NTFS permissions:

- ✅ **Backup user** (you) - Full control
- ✅ **SYSTEM account** - Full control (needed for scheduled tasks)
- ✅ **Administrators group** - Full control (for emergency access)
- ❌ **All other users** - Automatically removed if added

This ensures only authorized personnel can view the backed-up data. Permissions are verified and corrected on every backup run, preventing unauthorized access even if someone manually adds themselves.

### BitLocker Encryption (Recommended)

For additional security, encrypt the backup drive with BitLocker:

1. Right-click the backup drive → **Turn on BitLocker**
2. Choose password or smart card authentication
3. Save the recovery key securely (e.g., print or save to USB)
4. Complete the encryption process

**Benefits:**
- Protects data if drive is physically stolen
- Defense-in-depth combined with NTFS permissions
- Enterprise-grade AES encryption

### Running When Logged Off

For the scheduled task to access TrueNAS shares when logged off, you must **store network credentials**.

#### Check Current Credentials

```powershell
# View stored credentials
cmdkey /list
```

Look for entries matching your TrueNAS server name.

#### Store Credentials

Run this **as the user who will run the backup** (before creating scheduled task):

```powershell
# For each TrueNAS server, store credentials
cmdkey /add:TRUENAS /user:admin /pass:YourPassword

# Examples:
cmdkey /add:truenas.local /user:admin /pass:MyTrueNASPass
cmdkey /add:192.168.1.100 /user:backup_user /pass:SecurePass123
```

Replace:
- `TRUENAS` - Server name or IP from your UNC paths
- `admin` - Username with read access to shares
- `YourPassword` - The actual password

#### Verify Credentials

The backup script will **warn you** if credentials are missing:

```
CREDENTIAL WARNING
======================================
No stored credentials found for: \\truenas
No stored credentials found for: \\synology

Scheduled task may fail when logged off!
To fix, run as the backup user:
  cmdkey /add:SERVER /user:USERNAME /pass:PASSWORD
======================================
```

## Troubleshooting

### "Configuration file not found"
Run `Setup-BackupJob.ps1` first to create the configuration.

### "Access denied" errors
Ensure you're running as Administrator for full file access.

### Credential warnings when running backup
The script will warn if network credentials are missing:
```
No stored credentials found for: \\truenas
```
Fix by storing credentials (see "Running When Logged Off" section above).

### Scheduled task not running
1. Open Task Scheduler (`taskschd.msc`)
2. Find "TrueNAS-Backup" task
3. Check "Run with highest privileges" is enabled
4. Verify the account has access to source/target paths

### Log file too large
The script automatically rotates logs at 25MB. Archived logs can be manually deleted if needed.

## Manual Scheduled Task Setup

If you prefer manual setup:

1. Open **Task Scheduler** (`taskschd.msc`)
2. Create Basic Task:
   - Name: `TrueNAS-Backup`
   - Trigger: Daily at your preferred time
   - Action: Start a program
   - Program: `powershell.exe`
   - Arguments: `-NoProfile -ExecutionPolicy Bypass -File "d:\TrueNAS backup\Run-Backup.ps1"`
3. Edit task properties:
   - ☑ Run whether user is logged on or not
   - ☑ Run with highest privileges
   - Configure for: Windows 10/Server 2016 or later

## Support

For issues or questions:
1. Check the log file in the current year's folder
2. Verify source path is accessible
3. Ensure sufficient disk space on target
4. Run `.\Run-Backup.ps1` manually to see real-time output

**Note:**  
This tool is designed for **Windows 11** (and Windows 10/Server 2016 or later).  
It does **not** support Linux or macOS.
