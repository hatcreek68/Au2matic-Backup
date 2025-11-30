# Recompile Setup-BackupJob.ps1 to .exe
# Run this script when you've made changes to Setup-BackupJob.ps1

$SourceScript = "c:\Program Files\Au2matic Backup\Setup-BackupJob.ps1"
$TempExe = "$env:TEMP\Setup-BackupJob.exe"
$TargetExe = "c:\Program Files\Au2matic Backup\Setup-BackupJob.exe"

# Extract version from source file
$VersionLine = Get-Content $SourceScript | Select-String "\.VERSION\s+([\d\.]+)"
$Version = if ($VersionLine) { $VersionLine.Matches.Groups[1].Value } else { "1.0.0.0" }

# Check if ps2exe is available
if (-not (Get-Command ps2exe -ErrorAction SilentlyContinue)) {
    Write-Host "ERROR: ps2exe not found. Install it with: Install-Module ps2exe" -ForegroundColor Red
    exit 1
}

# Compile to temp directory
Write-Host "Compiling $SourceScript (v$Version)..." -ForegroundColor Cyan
ps2exe -inputFile $SourceScript -outputFile $TempExe -noConsole -noOutput -title "Au2matic Backup Setup" -version $Version

if (-not (Test-Path $TempExe)) {
    Write-Host "ERROR: Compilation failed!" -ForegroundColor Red
    exit 1
}

Write-Host "Compilation successful!" -ForegroundColor Green

# Check if we need admin to copy
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)

if ($isAdmin) {
    # Already admin, just copy
    Write-Host "Copying to Program Files..." -ForegroundColor Cyan
    Copy-Item $TempExe $TargetExe -Force
    Write-Host "Done! New exe is at: $TargetExe" -ForegroundColor Green
} else {
    # Need to elevate
    Write-Host "Requesting admin rights to copy to Program Files..." -ForegroundColor Yellow
    $copyScript = "Copy-Item '$TempExe' '$TargetExe' -Force; Write-Host 'Copy complete!' -ForegroundColor Green; pause"
    Start-Process powershell -Verb RunAs -ArgumentList "-NoProfile -Command `"$copyScript`"" 
    
    # Verify it was copied
    if ((Get-Item $TargetExe).LastWriteTime -gt (Get-Date).AddMinutes(-1)) {
        Write-Host "Success! New exe is at: $TargetExe" -ForegroundColor Green
    } else {
        Write-Host "Copy may have failed. Check if UAC was approved." -ForegroundColor Yellow
    }
}
