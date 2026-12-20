$ErrorActionPreference = "Stop"

function Install-Workspace {
  $setup = Start-Process -FilePath "$PSScriptRoot\AgroNovaSetup.exe" -ArgumentList "/S" -PassThru -Wait
  if ($setup.ExitCode -ne 0) { throw "Installer exited with $($setup.ExitCode)" }
}
Install-Workspace
Install-Workspace

$shell = New-Object -ComObject WScript.Shell
$links = @(
  (Join-Path ([Environment]::GetFolderPath('Programs')) 'AgroNova.lnk'),
  (Join-Path ([Environment]::GetFolderPath('DesktopDirectory')) 'AgroNova.lnk')
)
foreach ($path in $links) {
  if (!(Test-Path $path)) { throw "Missing shortcut: $path" }
  $link = $shell.CreateShortcut($path)
  if (!(Test-Path $link.TargetPath) -or (Split-Path $link.TargetPath -Leaf) -notin @('msedge.exe', 'chrome.exe')) { throw "Missing browser" }
  if ($link.Arguments -ne '--app=https://agro-sys-v2.vercel.app/') { throw "Incorrect app address" }
  if (!(Test-Path ($link.IconLocation -replace ',\s*\d+$',''))) { throw "Missing app icon" }
}
# Open the installed shortcut itself. A real app-mode window must load the
# hosted page on the Windows runner before this installer may be published.
Start-Process -FilePath $links[0]
$deadline = (Get-Date).AddSeconds(60)
$loaded = $false
while ((Get-Date) -lt $deadline) {
  $windows = Get-Process -Name msedge, chrome -ErrorAction SilentlyContinue
  if ($windows | Where-Object { $_.MainWindowTitle -like '*AgroNova*' }) {
    $loaded = $true
    break
  }
  Start-Sleep -Milliseconds 500
}
if (!$loaded) { throw "The installed shortcut did not open an AgroNova window" }

$uninstall = Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\AgroNova.Workspace'
$program = $uninstall.UninstallString.Trim('"')
if (!(Test-Path $program)) { throw "Missing uninstaller" }
Start-Process -FilePath $program -ArgumentList "/S" -Wait
foreach ($path in $links) {
  if (Test-Path $path) { throw "Shortcut remained after uninstall: $path" }
}
