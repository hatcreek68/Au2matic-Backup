<#
.SYNOPSIS
    Repair installation by creating ProgramData directory with proper permissions
.DESCRIPTION
    This script runs with administrator privileges to create the configuration directory
    and set appropriate permissions: Admins full control, Users read-only.
#>

Add-Type -AssemblyName System.Windows.Forms

$ConfigDir = "c:\ProgramData\Au2matic Backup"

try {
    # Create directory if it doesn't exist
    if (-not (Test-Path $ConfigDir)) {
        New-Item -ItemType Directory -Path $ConfigDir -Force | Out-Null
        Write-Host "Created directory: $ConfigDir"
    }
    
    # Set permissions: Admins can modify, Users can read
    $acl = Get-Acl $ConfigDir
    # Disable inheritance
    $acl.SetAccessRuleProtection($true, $false)
    # Add admin full control
    $adminRule = New-Object System.Security.AccessControl.FileSystemAccessRule("BUILTIN\Administrators", "FullControl", "ContainerInherit,ObjectInherit", "None", "Allow")
    $acl.SetAccessRule($adminRule)
    # Add SYSTEM full control (for scheduled tasks)
    $systemRule = New-Object System.Security.AccessControl.FileSystemAccessRule("NT AUTHORITY\SYSTEM", "FullControl", "ContainerInherit,ObjectInherit", "None", "Allow")
    $acl.SetAccessRule($systemRule)
    # Add current user full control
    $currentUser = [System.Security.Principal.WindowsIdentity]::GetCurrent().Name
    $userRule = New-Object System.Security.AccessControl.FileSystemAccessRule($currentUser, "FullControl", "ContainerInherit,ObjectInherit", "None", "Allow")
    $acl.SetAccessRule($userRule)
    # Add Users read access only
    $usersRule = New-Object System.Security.AccessControl.FileSystemAccessRule("BUILTIN\Users", "ReadAndExecute", "ContainerInherit,ObjectInherit", "None", "Allow")
    $acl.SetAccessRule($usersRule)
    Set-Acl $ConfigDir $acl
    Write-Host "Set permissions: Admins=Full, SYSTEM=Full, $currentUser=Full, Users=Read"
    
    [System.Windows.Forms.MessageBox]::Show(
        "Installation repair completed successfully!`n`nConfiguration directory: $ConfigDir`n`nPermissions:`n  - Administrators: Full Control`n  - SYSTEM: Full Control`n  - $currentUser`: Full Control`n  - Users: Read Only",
        "Repair Complete",
        [System.Windows.Forms.MessageBoxButtons]::OK,
        [System.Windows.Forms.MessageBoxIcon]::Information
    )
    
    exit 0
    
} catch {
    [System.Windows.Forms.MessageBox]::Show(
        "Failed to repair installation:`n`n$_`n`nPlease contact support or manually create:`n$ConfigDir",
        "Repair Failed",
        [System.Windows.Forms.MessageBoxButtons]::OK,
        [System.Windows.Forms.MessageBoxIcon]::Error
    )
    exit 1
}
