#Requires -Version 5.1
<#
.SYNOPSIS
    Smoke test for the developer VM image. Fails if any required tool or policy is missing.
#>
[CmdletBinding()]
param()

$ErrorActionPreference = 'Continue'
$env:Path = [Environment]::GetEnvironmentVariable('Path', 'Machine')
$results = New-Object System.Collections.Generic.List[object]

function Test-Check {
    param([string]$Name, [scriptblock]$Check, [switch]$Optional)
    try {
        $detail = & $Check
        $ok = [bool]$detail
    }
    catch {
        $ok = $false
        $detail = $_.Exception.Message
    }
    $status = if ($ok) { 'OK' } elseif ($Optional) { 'WARN' } else { 'FAIL' }
    $results.Add([pscustomobject]@{ Check = $Name; Status = $status; Detail = "$detail" })
}

Test-Check 'git' { git --version }
Test-Check 'node' { node --version }
Test-Check 'npm' { npm --version }
Test-Check 'tsc' { tsc --version }
Test-Check 'eslint' { eslint --version }
Test-Check 'dotnet SDK 10' { dotnet --list-sdks | Where-Object { $_ -like '10.*' } }
Test-Check 'MSBuild' { (Get-Command MSBuild.exe -ErrorAction Stop).Source }
foreach ($framework in 'v4.6.2', 'v4.8') {
    Test-Check ".NET Framework $framework reference assemblies" {
        $dir = Join-Path ${env:ProgramFiles(x86)} "Reference Assemblies\Microsoft\Framework\.NETFramework\$framework"
        if (Test-Path (Join-Path $dir 'mscorlib.dll')) { $dir }
    }
}
Test-Check 'nuget.exe' { (Get-Command nuget.exe -ErrorAction Stop).Source }
Test-Check 'SolutionPackager' { (Get-Command SolutionPackager.exe -ErrorAction Stop).Source }
Test-Check 'Microsoft.Xrm.Data.PowerShell' {
    powershell.exe -NoProfile -Command "Import-Module Microsoft.Xrm.Data.PowerShell -ErrorAction Stop; (Get-Module Microsoft.Xrm.Data.PowerShell).Version.ToString()"
}
Test-Check 'spkl.onprem' { (Get-Command 'spkl*.exe' -ErrorAction Stop | Select-Object -First 1).Source }
Test-Check 'claude' { claude --version }
Test-Check 'crmkit on PATH' { (Get-Command crmkit.cmd -ErrorAction Stop).Source }
Test-Check 'crm-dev MCP server' {
    $exe = 'C:\Program Files\ClaudeCode\mcp\crm-dev\CrmDevMcp.exe'
    if (Test-Path $exe) { $exe }
}
Test-Check 'managed-mcp.json valid' {
    $mcp = Get-Content 'C:\Program Files\ClaudeCode\managed-mcp.json' -Raw | ConvertFrom-Json
    if ($mcp.mcpServers.'crm-dev'.env.CRM_DEV_URL -match '^https?://') { $mcp.mcpServers.'crm-dev'.env.CRM_DEV_URL }
}
Test-Check 'managed-settings.json valid' {
    $settings = Get-Content 'C:\Program Files\ClaudeCode\managed-settings.json' -Raw | ConvertFrom-Json
    if ($settings.allowedProviders -contains 'customEndpoint' -and $settings.env.ANTHROPIC_BASE_URL) { $settings.env.ANTHROPIC_BASE_URL }
}
Test-Check 'ClaudeCode folder not writable by Users' {
    $writable = (Get-Acl 'C:\Program Files\ClaudeCode').Access | Where-Object {
        $_.IdentityReference -match 'Users|Everyone|Authenticated Users' -and
        $_.FileSystemRights -match 'Write|Modify|FullControl' -and $_.AccessControlType -eq 'Allow'
    }
    if (-not $writable) { 'read-only for users' }
}
Test-Check 'HTTPS_PROXY (machine)' { [Environment]::GetEnvironmentVariable('HTTPS_PROXY', 'Machine') }
Test-Check 'WinHTTP proxy' { (netsh winhttp show proxy | Out-String) -match 'Proxy Server' }
Test-Check 'git system proxy' { git config --system --get http.proxy }
Test-Check 'Dev user is not admin' {
    $devUser = if ($env:DEV_USER) { $env:DEV_USER } else { 'dev' }
    $admins = Get-LocalGroupMember -Group 'Administrators' | ForEach-Object { ($_.Name -split '\\')[-1] }
    if ($admins -notcontains $devUser) { "$devUser is standard user" }
}
Test-Check 'PowerShell script block logging' {
    (Get-ItemProperty 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\PowerShell\ScriptBlockLogging' -ErrorAction Stop).EnableScriptBlockLogging -eq 1
}

$results | Format-Table -AutoSize | Out-String -Width 200 | Write-Host
$failed = @($results | Where-Object Status -eq 'FAIL')
if ($failed.Count -gt 0) { throw "$($failed.Count) check(s) failed" }
