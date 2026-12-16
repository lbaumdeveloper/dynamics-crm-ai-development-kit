#Requires -Version 5.1
<#
.SYNOPSIS
    Downloads all offline installers listed in installers.json and pins their SHA256 hashes.
.DESCRIPTION
    Run once on a machine with internet access. Creates ..\installers\ with the files,
    an offline Visual Studio Build Tools layout and installers.lock.json.
    If a lock file exists, every file is verified against it and a mismatch stops the script.
    Use -UpdateLock after intentionally changing versions in installers.json.
    Entries with nugetFeed are downloaded from a NuGet v3 feed (e.g. GitLab). If the feed needs auth,
    set NUGET_FEED_USER and NUGET_FEED_TOKEN (GitLab: deploy token with read_package_registry).
#>
[CmdletBinding()]
param(
    [string]$OutputPath = (Join-Path $PSScriptRoot '..\installers'),
    [switch]$UpdateLock
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$manifest = Get-Content (Join-Path $PSScriptRoot 'installers.json') -Raw | ConvertFrom-Json
$lockPath = Join-Path $PSScriptRoot 'installers.lock.json'
$lock = @{}
if ((Test-Path $lockPath) -and -not $UpdateLock) {
    (Get-Content $lockPath -Raw | ConvertFrom-Json).PSObject.Properties | ForEach-Object { $lock[$_.Name] = $_.Value }
}

New-Item -ItemType Directory -Force -Path $OutputPath | Out-Null

<#
.SYNOPSIS
    Downloads one package version from a NuGet v3 feed via its PackageBaseAddress resource.
#>
function Save-NuGetFeedPackage {
    param([Parameter(Mandatory)]$Item, [Parameter(Mandatory)][string]$Target)

    if ("$($Item.nugetFeed)$($Item.version)" -match 'REPLACE_') { throw "Fill in nugetFeed and version for '$($Item.name)' in installers.json" }
    $headers = @{}
    if ($env:NUGET_FEED_TOKEN) {
        $pair = "$($env:NUGET_FEED_USER):$($env:NUGET_FEED_TOKEN)"
        $headers.Authorization = 'Basic ' + [Convert]::ToBase64String([Text.Encoding]::ASCII.GetBytes($pair))
    }
    $index = Invoke-RestMethod -Uri $Item.nugetFeed -Headers $headers -UseBasicParsing
    $base = ($index.resources | Where-Object { $_.'@type' -like 'PackageBaseAddress/3.0.0*' } | Select-Object -First 1).'@id'
    if (-not $base) { throw "Feed $($Item.nugetFeed) has no PackageBaseAddress resource" }
    $id = $Item.packageId.ToLowerInvariant()
    $version = $Item.version.ToLowerInvariant()
    $url = "$($base.TrimEnd('/'))/$id/$version/$id.$version.nupkg"
    Write-Host "Downloading $($Item.name) from $url"
    Invoke-WebRequest -Uri $url -Headers $headers -OutFile $Target -UseBasicParsing
}

$newLock = [ordered]@{}
foreach ($item in $manifest.files) {
    $target = Join-Path $OutputPath $item.file
    if (-not (Test-Path $target)) {
        if ($item.nugetFeed) {
            Save-NuGetFeedPackage -Item $item -Target $target
        }
        else {
            Write-Host "Downloading $($item.name) from $($item.url)"
            Invoke-WebRequest -Uri $item.url -OutFile $target -UseBasicParsing
        }
    }
    $hash = (Get-FileHash $target -Algorithm SHA256).Hash
    if ($lock.ContainsKey($item.file) -and $lock[$item.file] -ne $hash) {
        throw "SHA256 mismatch for $($item.file): expected $($lock[$item.file]), got $hash"
    }
    $newLock[$item.file] = $hash
}

$layout = Join-Path $OutputPath 'vslayout'
if (-not (Test-Path (Join-Path $layout 'vs_setup.exe'))) {
    $bootstrapper = Join-Path $OutputPath 'vs_buildtools.exe'
    $vsArgs = @('--layout', $layout, '--lang', 'en-US', '--passive', '--wait') +
        ($manifest.vsComponents | ForEach-Object { '--add', $_ })
    Write-Host 'Creating Visual Studio Build Tools offline layout'
    $p = Start-Process -FilePath $bootstrapper -ArgumentList $vsArgs -Wait -PassThru
    if ($p.ExitCode -ne 0) { throw "VS layout creation failed with exit code $($p.ExitCode)" }
}

$layoutZip = Join-Path $OutputPath 'vslayout.zip'
if (-not (Test-Path $layoutZip)) {
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    [IO.Compression.ZipFile]::CreateFromDirectory($layout, $layoutZip)
}
$layoutHash = (Get-FileHash $layoutZip -Algorithm SHA256).Hash
if ($lock.ContainsKey('vslayout.zip') -and $lock['vslayout.zip'] -ne $layoutHash) {
    Write-Warning 'vslayout.zip differs from the lock. VS layouts are not byte-reproducible; rerun with -UpdateLock after review.'
    throw 'vslayout.zip hash mismatch'
}
$newLock['vslayout.zip'] = $layoutHash

$newLock | ConvertTo-Json | Set-Content -Path $lockPath -Encoding UTF8
Write-Host "Done. Hashes pinned in $lockPath. Commit that file."
