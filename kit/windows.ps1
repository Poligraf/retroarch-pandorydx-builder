# RetroArch builder for the Pandory DX on Windows: the building is done in WSL (Windows' own Linux), which this sets up if needed.
# Started by "Build RetroArch (Windows).bat".
$ErrorActionPreference = 'Stop'
$Kit = Split-Path -Parent $PSScriptRoot
$Distro = 'Ubuntu-24.04'

Write-Host "== RetroArch builder for the Pandory DX (Windows, through WSL) =="
Write-Host ""

if (-not (Get-Command wsl.exe -ErrorAction SilentlyContinue)) {
    Write-Host "This needs WSL (Windows Subsystem for Linux): Windows 10 version 2004 or newer, or Windows 11."
    exit 1
}
$names = @()
try {
    $names = (& wsl.exe -l -q 2>$null) | ForEach-Object { ($_ -replace "`0", "").Trim() } | Where-Object { $_ }
} catch { $names = @() }
# any Ubuntu will do (the compiler in the kit is old and runs on any Linux)
$found = $null
foreach ($name in @($Distro) + ($names | Where-Object { $_ -like 'Ubuntu*' -and $_ -ne $Distro })) {
    if ($names -contains $name) { $found = $name; break }
}
if (-not $found) {
    Write-Host "The builder runs in WSL's $Distro, which is not installed yet."
    Write-Host "Installing it takes a few minutes and a download of about 500 MB. Windows will ask for administrator"
    Write-Host "rights, and may ask to restart. When Ubuntu opens for the first time it asks you to choose a user name and"
    Write-Host "a password (any; remember the password: the builder asks for it to install its tools)."
    $answer = Read-Host "Install $Distro now? [Y/n]"
    if ($answer -match '^[Nn]') { Write-Host "Nothing built."; exit 1 }
    Start-Process -FilePath wsl.exe -ArgumentList @('--install', '-d', $Distro) -Verb RunAs -Wait
    Write-Host ""
    Write-Host "When Ubuntu is set up (and Windows restarted, if it asked), run this again."
    exit 0
}
$Distro = $found

# (no backslash at the end: Windows PowerShell would pass "D:\" with its closing quote lost)
$wslKit = (& wsl.exe -d $Distro -e wslpath -a $Kit.TrimEnd('\')).Trim()
& wsl.exe -d $Distro -e bash "$wslKit/builder/windows-run.sh" "$wslKit"
$status = $LASTEXITCODE

$out = Join-Path $Kit 'output'
if (Test-Path -LiteralPath (Join-Path $out 'pandory')) {
    Write-Host ""
    Write-Host "Your files are in $out : copy the folders 'pandory' and 'roms_pandory' to the root of the Pandory's USB stick or SD card."
    Start-Process explorer.exe -ArgumentList "`"$out`""
}
exit $status
