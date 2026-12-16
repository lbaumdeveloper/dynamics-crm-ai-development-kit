$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$env:Path = [Environment]::GetEnvironmentVariable('Path', 'Machine')

$script:BuildRoot = 'C:\Build'
$script:InstallerRoot = Join-Path $BuildRoot 'installers'
$script:ToolsRoot = 'C:\Tools'

<#
.SYNOPSIS
    Resolves an installer by its name in installers.json and verifies its SHA256 against installers.lock.json.
#>
function Get-VerifiedInstaller {
    param([Parameter(Mandatory)][string]$Name)

    $FileName = if ($Name -eq 'vslayout') { 'vslayout.zip' } else {
        $manifest = Get-Content (Join-Path $BuildRoot 'installers.json') -Raw | ConvertFrom-Json
        $entry = $manifest.files | Where-Object name -eq $Name
        if (-not $entry) { throw "No installer named '$Name' in installers.json" }
        $entry.file
    }

    $path = Join-Path $InstallerRoot $FileName
    if (-not (Test-Path $path)) { throw "Installer not found: $path" }

    $lock = Get-Content (Join-Path $BuildRoot 'installers.lock.json') -Raw | ConvertFrom-Json
    $expected = $lock.$FileName
    if (-not $expected) { throw "No pinned hash for $FileName in installers.lock.json" }

    $actual = (Get-FileHash $path -Algorithm SHA256).Hash
    if ($actual -ne $expected) { throw "SHA256 mismatch for ${FileName}: expected $expected, got $actual" }
    $path
}

<#
.SYNOPSIS
    Runs a process, waits for it, and fails on exit codes other than the allowed ones.
#>
function Invoke-Installer {
    param(
        [Parameter(Mandatory)][string]$FilePath,
        [string[]]$ArgumentList = @(),
        [int[]]$AllowedExitCodes = @(0, 3010)
    )

    Write-Host "Running $FilePath $($ArgumentList -join ' ')"
    $p = Start-Process -FilePath $FilePath -ArgumentList $ArgumentList -Wait -PassThru -NoNewWindow
    if ($AllowedExitCodes -notcontains $p.ExitCode) {
        throw "$FilePath failed with exit code $($p.ExitCode)"
    }
}

<#
.SYNOPSIS
    Appends a directory to the machine PATH if it is not already present.
#>
function Add-MachinePath {
    param([Parameter(Mandatory)][string]$Directory)

    $current = [Environment]::GetEnvironmentVariable('Path', 'Machine')
    if (($current -split ';') -notcontains $Directory) {
        [Environment]::SetEnvironmentVariable('Path', "$current;$Directory", 'Machine')
    }
    $env:Path = [Environment]::GetEnvironmentVariable('Path', 'Machine')
}

<#
.SYNOPSIS
    Extracts a .nupkg (zip) into a directory, dropping NuGet packaging metadata.
#>
function Expand-NuGetPackage {
    param(
        [Parameter(Mandatory)][string]$Package,
        [Parameter(Mandatory)][string]$Destination
    )

    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $temp = Join-Path $env:TEMP ([IO.Path]::GetRandomFileName())
    [IO.Compression.ZipFile]::ExtractToDirectory($Package, $temp)
    Remove-Item -Recurse -Force -ErrorAction SilentlyContinue -LiteralPath `
        (Join-Path $temp '_rels'), (Join-Path $temp 'package'), (Join-Path $temp '[Content_Types].xml')
    Get-ChildItem $temp -Filter '*.nuspec' | Remove-Item -Force

    New-Item -ItemType Directory -Force -Path $Destination | Out-Null
    Copy-Item -Path (Join-Path $temp '*') -Destination $Destination -Recurse -Force
    Remove-Item -Recurse -Force $temp
}

<#
.SYNOPSIS
    Restricts a directory to read and execute for standard users; only Administrators and SYSTEM can write.
#>
function Set-AdminOnlyWriteAcl {
    param([Parameter(Mandatory)][string]$Path)

    $acl = New-Object Security.AccessControl.DirectorySecurity
    $acl.SetAccessRuleProtection($true, $false)
    $inherit = 'ContainerInherit,ObjectInherit'
    foreach ($rule in @(
            @('BUILTIN\Administrators', 'FullControl'),
            @('NT AUTHORITY\SYSTEM', 'FullControl'),
            @('BUILTIN\Users', 'ReadAndExecute'))) {
        $acl.AddAccessRule((New-Object Security.AccessControl.FileSystemAccessRule($rule[0], $rule[1], $inherit, 'None', 'Allow')))
    }
    Set-Acl -Path $Path -AclObject $acl
}
