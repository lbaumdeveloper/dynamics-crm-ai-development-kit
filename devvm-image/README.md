# Developer VM golden image (Dynamics 365 CE on-prem)

Reproducible build of the Windows 11 Enterprise Hyper-V VM described in the step 1 design doc.
One VM per developer; the AI agent runs inside it as a standard user.

## What the image contains

| Component | Version (pinned) | Source at build time |
|---|---|---|
| Git for Windows | 2.56.1.2 | `installers/` (offline, SHA256-pinned) |
| VS 2022 Build Tools: .NET desktop build tools, .NET Framework 4.6.2 + 4.8 targeting packs, NuGet build tasks | 17.x (layout date) | `installers/vslayout.zip` |
| .NET SDK | 10.0.405 | `installers/` |
| nuget.exe | latest at download, hash-pinned | `installers/` |
| Node.js | 26.15.0 | `installers/` |
| TypeScript, ESLint (global) | 5.9.3, 10.17.0 | internal npm mirror |
| SolutionPackager (Microsoft.CrmSdk.CoreTools) | 9.1.0.217 | `installers/` → `C:\Tools\CoreTools` |
| Microsoft.Xrm.Data.PowerShell | 2.8.21 | `installers/` → Windows PowerShell module path |
| spkl.onprem | set in installers.json | GitLab NuGet feed → `installers/` → `C:\Tools\spkl.onprem` |
| Claude Code | 2.1.345 (stable channel today) | internal npm mirror → `C:\Program Files\ClaudeCode\bin` |
| Codex CLI (optional, off) | 0.177.4 | internal npm mirror |
| crmkit (build/test/pack/deploy scripts) | this repo, `crm-kit/` | `C:\Tools\crm-kit`, `crmkit` on PATH |
| crm-dev MCP server (read-only dev org tools) | this repo, `crm-dev-mcp/` | built with `dotnet publish` from the NuGet mirror → `C:\Program Files\ClaudeCode\mcp\crm-dev` |

Plugins can target .NET Framework 4.6.2 or 4.8; both targeting packs are installed and checked by `vm/Test-DevImage.ps1`. A 4.8 plugin only runs if the CE server itself has .NET Framework 4.8 installed (not verified for your server).

FakeXrmEasy is not installed globally. Test projects reference it from the NuGet mirror and run with `dotnet test` (SDK-style net462 projects) or VSTest from the Build Tools.
Licensing: FakeXrmEasy 1.x (`FakeXrmEasy.9`) is MIT; 2.x and later need a commercial license or RPL 1.5 ([FAQ](https://dynamicsvalue.github.io/fake-xrm-easy-docs/licensing/faq)).

## Policy baked into the image

- `C:\Program Files\ClaudeCode\managed-settings.json` from `config/managed-settings.template.json`: gateway pinned with `allowedProviders: ["customEndpoint"]`, gateway token via `apiKeyHelper`, updates off (`DISABLE_UPDATES`), bypass mode disabled, only managed permission rules, hooks and MCP servers, WebFetch/WebSearch denied.
- `C:\Program Files\ClaudeCode\managed-mcp.json` from `config/managed-mcp.template.json`: only the `crm-dev` server loads (exclusive control), with `CRM_DEV_URL` from the build variables.
- Permission rules: `crmkit build|test|lint|pack|changes` and all `crm-dev` MCP tools run without asking; `crmkit deploy-dev` and `crmkit import` always ask.
- `C:\Program Files\ClaudeCode`, `C:\Tools` and the global npm folder: Users read/execute only.
- Proxy set for machine env (`HTTPS_PROXY`, `HTTP_PROXY`, `NO_PROXY`), WinHTTP, git, npm and NuGet. This is convenience; the firewall in front of the VM is the control.
- NuGet and npm point only at the internal mirror.
- PowerShell script block logging and transcription on (`C:\ProgramData\PSTranscripts`). Forwarding off the VM (WEF) is not part of this package.
- Local accounts: `vmadmin` (admin, for maintenance) and `dev` (standard user for the developer and agent). WinRM is removed on first boot of each VM.

## Build

Prerequisites on the build host: Windows with Hyper-V, Packer 1.11+, a Windows 11 Enterprise ISO and key, a clone of this whole repository (the build copies `crm-kit/` and `crm-dev-mcp/`), and a build switch that reaches the npm and NuGet mirrors. The NuGet mirror must proxy nuget.org for the MCP server's packages (`ModelContextProtocol`, `Microsoft.Extensions.Hosting`). Packer serves `installers/` over HTTP from the host, so allow inbound TCP 8000-9000 from the build switch.

1. On a machine with internet access:
   ```powershell
   .\build\Get-Installers.ps1
   ```
   This downloads everything in `build/installers.json`, builds the VS offline layout and writes `build/installers.lock.json`. Commit the lock file. Later runs fail on any hash change.
2. Copy `installers/` to the build host. Copy `packer/devvm.pkrvars.hcl.example` to `devvm.pkrvars.hcl` and fill it in.
3. From an elevated PowerShell on the Hyper-V host:
   ```powershell
   cd packer
   packer init .
   $env:PKR_VAR_admin_password = '<letters and digits only>'
   packer build -var-file devvm.pkrvars.hcl .
   ```
   The build installs everything, runs `vm/Test-DevImage.ps1`, then generalizes with Sysprep. Output: `packer/output/Virtual Hard Disks/devvm-golden.vhdx`.

### spkl.onprem

Comes from your GitLab NuGet feed. In `build/installers.json`, fill in `nugetFeed` (GitLab project or group feed ending in `/packages/nuget/index.json`), `version`, and the matching `file` name. If the feed is private, set `NUGET_FEED_USER` and `NUGET_FEED_TOKEN` (a GitLab deploy token with `read_package_registry`) before running `Get-Installers.ps1`. The package must contain `spkl*.exe`; it is installed to `C:\Tools\spkl.onprem` and put on PATH.

If projects also restore packages from the GitLab feed, add the GitLab host to the egress proxy allowlist (it is needed anyway for git clone and push) and add the feed as a second source in `70-policy.ps1`.

## Create a developer VM

On the Hyper-V host (elevated):

```powershell
.\host\New-DevVm.ps1 -VmName DEVVM-01 -TemplateVhdx 'D:\Golden\devvm-golden.vhdx' `
    -SwitchName 'DevVM-Isolated' -VlanId 210 -BuildAdminPassword (Read-Host -AsSecureString)
```

It creates a Gen 2 VM with Secure Boot and vTPM, turns off the Guest Service Interface, rotates both passwords (printed once), disables PowerShell Direct inside the guest, and takes a `clean` checkpoint. Enhanced Session Mode is a host-wide setting; the script only warns if it is on.

## Developer first login

Sign in as `dev`, then:

```powershell
C:\Tools\vm\Initialize-DevUser.ps1 -GitUserName 'Name' -GitUserEmail 'name@company' -RepoUrl 'https://git.corp.local/crm/solution.git'
```

It asks for the gateway token (stored DPAPI-protected for `dev`), the CE dev-org deploy account (Credential Manager `CrmDev:deploy`, used by `crmkit deploy-dev`) and the read-only account (`CrmDev:read`, used by the crm-dev MCP server). Git credentials are stored by Git Credential Manager on first clone.

## Verified vs. not verified

Verified against vendor pages on 2026-12-15: Claude Code managed settings path and keys, `allowedProviders` (needs Claude Code 2.1.285+), `DISABLE_UPDATES`, proxy variables, npm package layout of Claude Code 2.1.345, permission rule syntax, VS Build Tools component IDs incl. `Microsoft.Net.Component.4.6.2.TargetingPack`, the 4.8 targeting pack ID `Microsoft.Net.Component.4.8.TargetingPack`, Packer Hyper-V builder options (`enable_tpm`, `cd_content`, `http_directory`), Node 26 LTS, .NET SDK 10.0.405, Git 2.56.1.2, CoreTools 9.1.0.217, Microsoft.Xrm.Data.PowerShell 2.8.21.

Not verified (test on the first build):
- An actual Packer build. Template passes `packer validate -syntax-only` and all scripts parse, but nothing has run on Windows yet.
- The `<spacebar>` boot command timing for the Gen 2 "press any key" prompt.
- Whether your gateway accepts the `apiKeyHelper` value as sent (`Authorization`/`x-api-key`).
- `Guest Service Interface` name on a non-English host (`-GuestServiceInterfaceName`).
- Codex managed policy (`requirements.toml`) location on Windows; Codex is off by default.
- NTLM to the dev org from the non-domain-joined VM (open item from step 1).
