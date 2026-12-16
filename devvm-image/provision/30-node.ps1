. C:\Build\provision\common.ps1

$msi = Get-VerifiedInstaller -Name node
Invoke-Installer -FilePath 'msiexec.exe' -ArgumentList @('/i', "`"$msi`"", '/qn', '/norestart')
$env:Path = [Environment]::GetEnvironmentVariable('Path', 'Machine')

$npmGlobal = 'C:\Program Files\nodejs-global'
New-Item -ItemType Directory -Force -Path $npmGlobal | Out-Null

$npmArgs = @('install', '--global', '--prefix', $npmGlobal, '--registry', $env:NPM_REGISTRY, '--no-fund', '--no-audit')
if ($env:BUILD_PROXY_URL) { $npmArgs += @('--proxy', $env:BUILD_PROXY_URL, '--https-proxy', $env:BUILD_PROXY_URL) }

& npm @npmArgs "typescript@$($env:TYPESCRIPT_VERSION)" "eslint@$($env:ESLINT_VERSION)"
if ($LASTEXITCODE -ne 0) { throw 'npm install of typescript/eslint failed' }

Set-AdminOnlyWriteAcl -Path $npmGlobal
Add-MachinePath $npmGlobal
