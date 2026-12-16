. C:\Build\provision\common.ps1

if (-not $env:INSTALLER_BASE_URL) { throw 'INSTALLER_BASE_URL is required' }

New-Item -ItemType Directory -Force -Path $InstallerRoot | Out-Null
$lock = Get-Content (Join-Path $BuildRoot 'installers.lock.json') -Raw | ConvertFrom-Json
$client = New-Object Net.WebClient
foreach ($file in $lock.PSObject.Properties.Name) {
    $target = Join-Path $InstallerRoot $file
    Write-Host "Fetching $file"
    $client.DownloadFile("$($env:INSTALLER_BASE_URL)/$file", $target)
}
