. C:\Build\provision\common.ps1

foreach ($name in 'GATEWAY_URL', 'PROXY_URL', 'NO_PROXY_LIST', 'NPM_REGISTRY', 'NUGET_SOURCE') {
    if (-not (Get-Item "env:$name" -ErrorAction SilentlyContinue).Value) { throw "Environment variable $name is required" }
}

$claudeRoot = 'C:\Program Files\ClaudeCode'
Copy-Item (Join-Path $BuildRoot 'config\Get-GatewayToken.ps1') $claudeRoot -Force
$settings = Get-Content (Join-Path $BuildRoot 'config\managed-settings.template.json') -Raw
$settings = $settings.Replace('{{GATEWAY_URL}}', $env:GATEWAY_URL)
$settings = $settings.Replace('{{PROXY_URL}}', $env:PROXY_URL)
$settings = $settings.Replace('{{NO_PROXY}}', $env:NO_PROXY_LIST)
$settings | ConvertFrom-Json | Out-Null
[IO.File]::WriteAllText((Join-Path $claudeRoot 'managed-settings.json'), $settings, (New-Object Text.UTF8Encoding($false)))
Set-AdminOnlyWriteAcl -Path $claudeRoot

[Environment]::SetEnvironmentVariable('HTTPS_PROXY', $env:PROXY_URL, 'Machine')
[Environment]::SetEnvironmentVariable('HTTP_PROXY', $env:PROXY_URL, 'Machine')
[Environment]::SetEnvironmentVariable('NO_PROXY', $env:NO_PROXY_LIST, 'Machine')

$proxyUri = [Uri]$env:PROXY_URL
$bypass = (($env:NO_PROXY_LIST -split ',') | ForEach-Object { $_.Trim() } | Where-Object { $_ }) -join ';'
netsh winhttp set proxy proxy-server="$($proxyUri.Host):$($proxyUri.Port)" bypass-list="$bypass<local>"
if ($LASTEXITCODE -ne 0) { throw 'netsh winhttp set proxy failed' }

git config --system http.proxy $env:PROXY_URL
git config --system core.longpaths true
git config --system credential.helper manager

$npmrc = Join-Path $env:ProgramFiles 'nodejs\node_modules\npm\npmrc'
$builtin = if (Test-Path $npmrc) { Get-Content $npmrc | Where-Object { $_ -notmatch '^(registry|proxy|https-proxy|fund|audit|update-notifier)=' } } else { @() }
$builtin + @(
    "registry=$($env:NPM_REGISTRY)",
    "proxy=$($env:PROXY_URL)",
    "https-proxy=$($env:PROXY_URL)",
    'fund=false',
    'audit=false',
    'update-notifier=false'
) | Set-Content -Path $npmrc -Encoding ASCII

$nugetConfig = @"
<?xml version="1.0" encoding="utf-8"?>
<configuration>
  <packageSources>
    <clear />
    <add key="internal" value="$($env:NUGET_SOURCE)" />
  </packageSources>
  <config>
    <add key="http_proxy" value="$($env:PROXY_URL)" />
  </config>
</configuration>
"@
$defaultNuGetDir = 'C:\Users\Default\AppData\Roaming\NuGet'
New-Item -ItemType Directory -Force -Path $defaultNuGetDir | Out-Null
Set-Content -Path (Join-Path $defaultNuGetDir 'NuGet.Config') -Value $nugetConfig -Encoding UTF8

$psPolicy = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\PowerShell'
New-Item -Path "$psPolicy\ScriptBlockLogging" -Force | Out-Null
Set-ItemProperty -Path "$psPolicy\ScriptBlockLogging" -Name EnableScriptBlockLogging -Value 1 -Type DWord
New-Item -Path "$psPolicy\Transcription" -Force | Out-Null
Set-ItemProperty -Path "$psPolicy\Transcription" -Name EnableTranscripting -Value 1 -Type DWord
Set-ItemProperty -Path "$psPolicy\Transcription" -Name EnableInvocationHeader -Value 1 -Type DWord
Set-ItemProperty -Path "$psPolicy\Transcription" -Name OutputDirectory -Value 'C:\ProgramData\PSTranscripts' -Type String

$transcripts = 'C:\ProgramData\PSTranscripts'
New-Item -ItemType Directory -Force -Path $transcripts | Out-Null
$acl = New-Object Security.AccessControl.DirectorySecurity
$acl.SetAccessRuleProtection($true, $false)
$acl.AddAccessRule((New-Object Security.AccessControl.FileSystemAccessRule('BUILTIN\Administrators', 'FullControl', 'ContainerInherit,ObjectInherit', 'None', 'Allow')))
$acl.AddAccessRule((New-Object Security.AccessControl.FileSystemAccessRule('NT AUTHORITY\SYSTEM', 'FullControl', 'ContainerInherit,ObjectInherit', 'None', 'Allow')))
$acl.AddAccessRule((New-Object Security.AccessControl.FileSystemAccessRule('BUILTIN\Users', 'Write,ReadAttributes,Synchronize', 'None', 'None', 'Allow')))
$acl.AddAccessRule((New-Object Security.AccessControl.FileSystemAccessRule('CREATOR OWNER', 'Write,ReadAttributes,Synchronize', 'ContainerInherit,ObjectInherit', 'InheritOnly', 'Allow')))
Set-Acl -Path $transcripts -AclObject $acl

$vmTools = Join-Path $ToolsRoot 'vm'
New-Item -ItemType Directory -Force -Path $vmTools | Out-Null
Copy-Item (Join-Path $BuildRoot 'vm\*') $vmTools -Recurse -Force
