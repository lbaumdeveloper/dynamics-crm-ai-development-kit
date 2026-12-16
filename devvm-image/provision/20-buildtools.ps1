. C:\Build\provision\common.ps1

$manifest = Get-Content (Join-Path $BuildRoot 'installers.json') -Raw | ConvertFrom-Json
$layoutDir = Join-Path $InstallerRoot 'vslayout'
Add-Type -AssemblyName System.IO.Compression.FileSystem
[IO.Compression.ZipFile]::ExtractToDirectory((Get-VerifiedInstaller -Name vslayout), $layoutDir)
$layoutSetup = Join-Path $layoutDir 'vs_buildtools.exe'
if (-not (Test-Path $layoutSetup)) { throw "vs_buildtools.exe not found in layout $layoutDir" }

$vsArgs = @('--noWeb', '--quiet', '--wait', '--norestart', '--nocache') +
    ($manifest.vsComponents | ForEach-Object { '--add', $_ })
Invoke-Installer -FilePath $layoutSetup -ArgumentList $vsArgs

$dotnet = Get-VerifiedInstaller -Name dotnet-sdk
Invoke-Installer -FilePath $dotnet -ArgumentList @('/install', '/quiet', '/norestart')
[Environment]::SetEnvironmentVariable('DOTNET_CLI_TELEMETRY_OPTOUT', '1', 'Machine')
[Environment]::SetEnvironmentVariable('DOTNET_NOLOGO', '1', 'Machine')

$nugetDir = Join-Path $ToolsRoot 'nuget'
New-Item -ItemType Directory -Force -Path $nugetDir | Out-Null
Copy-Item (Get-VerifiedInstaller -Name nuget) $nugetDir -Force
Add-MachinePath $nugetDir

$vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
$msbuild = & $vswhere -latest -products * -requires Microsoft.Component.MSBuild -find 'MSBuild\**\Bin\MSBuild.exe' | Select-Object -First 1
if (-not $msbuild) { throw 'MSBuild not found after Build Tools install' }
Add-MachinePath (Split-Path $msbuild)
