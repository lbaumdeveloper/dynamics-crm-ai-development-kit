. C:\Build\provision\common.ps1

foreach ($name in 'CRM_DEV_URL', 'NUGET_SOURCE') {
    if (-not (Get-Item "env:$name" -ErrorAction SilentlyContinue).Value) { throw "Environment variable $name is required" }
}

$kitDir = Join-Path $ToolsRoot 'crm-kit'
New-Item -ItemType Directory -Force -Path $kitDir | Out-Null
Copy-Item (Join-Path $BuildRoot 'crm-kit\*') $kitDir -Recurse -Force
Remove-Item (Join-Path $kitDir 'tests') -Recurse -Force -ErrorAction SilentlyContinue
Get-ChildItem $kitDir -Recurse -File | Unblock-File
Add-MachinePath (Join-Path $kitDir 'bin')

if ($env:BUILD_PROXY_URL) {
    $env:HTTPS_PROXY = $env:BUILD_PROXY_URL
    $env:HTTP_PROXY = $env:BUILD_PROXY_URL
}
$env:DOTNET_CLI_TELEMETRY_OPTOUT = '1'
$env:DOTNET_NOLOGO = '1'

$mcpSource = Join-Path $BuildRoot 'crm-dev-mcp'
Get-ChildItem $mcpSource -Recurse -Directory -Include bin, obj | Remove-Item -Recurse -Force

$mcpDir = 'C:\Program Files\ClaudeCode\mcp\crm-dev'
New-Item -ItemType Directory -Force -Path $mcpDir | Out-Null
& dotnet publish (Join-Path $mcpSource 'src\CrmDevMcp\CrmDevMcp.csproj') `
    --configuration Release --runtime win-x64 --self-contained false `
    --source $env:NUGET_SOURCE --output $mcpDir
if ($LASTEXITCODE -ne 0) { throw 'dotnet publish of the crm-dev MCP server failed' }

$apiVersion = if ($env:CRM_DEV_API_VERSION) { $env:CRM_DEV_API_VERSION } else { 'v9.0' }
$mcp = Get-Content (Join-Path $BuildRoot 'config\managed-mcp.template.json') -Raw
$mcp = $mcp.Replace('{{CRM_DEV_URL}}', $env:CRM_DEV_URL).Replace('{{CRM_DEV_API_VERSION}}', $apiVersion)
$mcp | ConvertFrom-Json | Out-Null
[IO.File]::WriteAllText('C:\Program Files\ClaudeCode\managed-mcp.json', $mcp, (New-Object Text.UTF8Encoding($false)))

[Environment]::SetEnvironmentVariable('CRM_DEV_URL', $env:CRM_DEV_URL, 'Machine')
