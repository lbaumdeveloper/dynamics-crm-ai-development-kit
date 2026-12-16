<#
.SYNOPSIS
    apiKeyHelper for Claude Code: prints the current user's LLM gateway token.
.DESCRIPTION
    The token is stored DPAPI-protected (current user) by vm\Initialize-DevUser.ps1.
#>
$ErrorActionPreference = 'Stop'
$path = Join-Path $env:LOCALAPPDATA 'ClaudeGateway\token.xml'
if (-not (Test-Path $path)) {
    [Console]::Error.WriteLine("No gateway token found. Run C:\Tools\vm\Initialize-DevUser.ps1 first.")
    exit 1
}
$credential = Import-Clixml -Path $path
[Console]::Out.Write($credential.GetNetworkCredential().Password)
