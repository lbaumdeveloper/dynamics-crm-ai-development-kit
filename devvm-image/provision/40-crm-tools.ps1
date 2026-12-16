. C:\Build\provision\common.ps1

$coreToolsDir = Join-Path $ToolsRoot 'CoreTools'
Expand-NuGetPackage -Package (Get-VerifiedInstaller -Name coretools) -Destination (Join-Path $env:TEMP 'coretools')
$solutionPackager = Get-ChildItem (Join-Path $env:TEMP 'coretools') -Recurse -Filter 'SolutionPackager.exe' | Select-Object -First 1
if (-not $solutionPackager) { throw 'SolutionPackager.exe not found in CoreTools package' }
New-Item -ItemType Directory -Force -Path $coreToolsDir | Out-Null
Copy-Item -Path (Join-Path $solutionPackager.DirectoryName '*') -Destination $coreToolsDir -Recurse -Force
Remove-Item -Recurse -Force (Join-Path $env:TEMP 'coretools')
Add-MachinePath $coreToolsDir

$xrmPackage = Get-VerifiedInstaller -Name xrm-powershell
$xrmVersion = [regex]::Match((Split-Path $xrmPackage -Leaf), '\d+(\.\d+)+(?=\.nupkg$)').Value
$xrmModuleDir = Join-Path $env:ProgramFiles "WindowsPowerShell\Modules\Microsoft.Xrm.Data.PowerShell\$xrmVersion"
Expand-NuGetPackage -Package $xrmPackage -Destination $xrmModuleDir
Get-ChildItem $xrmModuleDir -Recurse -File | Unblock-File
powershell.exe -NoProfile -Command "Import-Module Microsoft.Xrm.Data.PowerShell -ErrorAction Stop; (Get-Module Microsoft.Xrm.Data.PowerShell).Version.ToString()"
if ($LASTEXITCODE -ne 0) { throw 'Microsoft.Xrm.Data.PowerShell failed to import' }

$spklDir = Join-Path $ToolsRoot 'spkl.onprem'
Expand-NuGetPackage -Package (Get-VerifiedInstaller -Name spkl-onprem) -Destination $spklDir
$spklExe = Get-ChildItem $spklDir -Recurse -Filter 'spkl*.exe' | Select-Object -First 1
if (-not $spklExe) { throw 'No spkl*.exe found in the spkl.onprem package' }
Add-MachinePath $spklExe.DirectoryName
