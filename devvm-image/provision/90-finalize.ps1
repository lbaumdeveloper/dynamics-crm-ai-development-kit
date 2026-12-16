. C:\Build\provision\common.ps1

$setupScripts = 'C:\Windows\Setup\Scripts'
New-Item -ItemType Directory -Force -Path $setupScripts | Out-Null
@'
@echo off
powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "Get-ChildItem WSMan:\localhost\Listener | Remove-Item -Recurse -Force; Set-Service WinRM -StartupType Disabled; Stop-Service WinRM -Force; Get-NetFirewallRule -Name 'Packer-WinRM' -ErrorAction SilentlyContinue | Remove-NetFirewallRule"
del /q /f C:\Windows\Panther\unattend.xml 2>nul
'@ | Set-Content -Path (Join-Path $setupScripts 'SetupComplete.cmd') -Encoding ASCII

Copy-Item (Join-Path $BuildRoot 'config\sysprep-unattend.xml') 'C:\Windows\System32\Sysprep\unattend.xml' -Force

Remove-Item -Recurse -Force $InstallerRoot
Get-ChildItem $env:TEMP -ErrorAction SilentlyContinue | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
Get-ChildItem 'C:\Windows\Temp' -ErrorAction SilentlyContinue | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
Dism.exe /Online /Cleanup-Image /StartComponentCleanup /ResetBase | Out-Null
