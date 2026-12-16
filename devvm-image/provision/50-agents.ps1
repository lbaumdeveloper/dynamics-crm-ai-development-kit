. C:\Build\provision\common.ps1

<#
.SYNOPSIS
    Installs a pinned npm package machine-wide into an admin-only prefix and puts it on the machine PATH.
#>
function Install-NpmAgent {
    param(
        [Parameter(Mandatory)][string]$Package,
        [Parameter(Mandatory)][string]$Prefix
    )

    New-Item -ItemType Directory -Force -Path $Prefix | Out-Null
    $npmArgs = @('install', '--global', '--prefix', $Prefix, '--registry', $env:NPM_REGISTRY, '--no-fund', '--no-audit', '--include=optional')
    if ($env:BUILD_PROXY_URL) { $npmArgs += @('--proxy', $env:BUILD_PROXY_URL, '--https-proxy', $env:BUILD_PROXY_URL) }

    & npm @npmArgs $Package
    if ($LASTEXITCODE -ne 0) { throw "npm install of $Package failed" }

    Set-AdminOnlyWriteAcl -Path $Prefix
    Add-MachinePath $Prefix
}

$claudeRoot = 'C:\Program Files\ClaudeCode'
New-Item -ItemType Directory -Force -Path $claudeRoot | Out-Null
Install-NpmAgent -Package "@anthropic-ai/claude-code@$($env:CLAUDE_CODE_VERSION)" -Prefix (Join-Path $claudeRoot 'bin')
Set-AdminOnlyWriteAcl -Path $claudeRoot

$installed = & (Get-Command claude -CommandType Application, ExternalScript | Select-Object -First 1).Source --version
if ($installed -notmatch [regex]::Escape($env:CLAUDE_CODE_VERSION)) {
    throw "Expected Claude Code $($env:CLAUDE_CODE_VERSION), got '$installed'"
}

if ($env:INSTALL_CODEX -eq 'true') {
    Install-NpmAgent -Package "@openai/codex@$($env:CODEX_VERSION)" -Prefix 'C:\Program Files\Codex\bin'
    Write-Warning 'Codex installed without managed policy. Add requirements.toml before giving it to developers.'
}
