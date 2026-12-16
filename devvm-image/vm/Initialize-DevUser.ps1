#Requires -Version 5.1
<#
.SYNOPSIS
    One-time setup of the developer account inside the VM. Run as the standard user, not as admin.
.DESCRIPTION
    Stores the per-developer LLM gateway token (DPAPI, current user), stores the CE dev-org deploy
    account and the read-only query account in Windows Credential Manager, sets the git identity and
    optionally clones the repo.
    Secrets are typed in by the developer; nothing is passed on the command line.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$GitUserName,
    [Parameter(Mandatory)][string]$GitUserEmail,
    [string]$RepoUrl,
    [string]$DeployCredentialTarget = 'CrmDev:deploy',
    [string]$ReadCredentialTarget = 'CrmDev:read',
    [switch]$SkipDeployCredential,
    [switch]$SkipReadCredential
)

$ErrorActionPreference = 'Stop'

if (([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    throw 'Run this script as the developer (standard) user, not elevated.'
}

Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
using System.Text;

/// <summary>Writes generic credentials to the current user's Windows Credential Manager.</summary>
public static class CredentialStore
{
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    private struct CREDENTIAL
    {
        public int Flags;
        public int Type;
        public string TargetName;
        public string Comment;
        public System.Runtime.InteropServices.ComTypes.FILETIME LastWritten;
        public int CredentialBlobSize;
        public IntPtr CredentialBlob;
        public int Persist;
        public int AttributeCount;
        public IntPtr Attributes;
        public string TargetAlias;
        public string UserName;
    }

    [DllImport("advapi32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern bool CredWrite(ref CREDENTIAL credential, int flags);

    /// <summary>Stores a generic credential with local-machine persistence.</summary>
    public static void Write(string target, string userName, string password)
    {
        byte[] blob = Encoding.Unicode.GetBytes(password);
        IntPtr blobPtr = Marshal.AllocHGlobal(blob.Length);
        try
        {
            Marshal.Copy(blob, 0, blobPtr, blob.Length);
            var credential = new CREDENTIAL
            {
                Type = 1,
                TargetName = target,
                UserName = userName,
                CredentialBlob = blobPtr,
                CredentialBlobSize = blob.Length,
                Persist = 2
            };
            if (!CredWrite(ref credential, 0))
            {
                throw new System.ComponentModel.Win32Exception(Marshal.GetLastWin32Error());
            }
        }
        finally
        {
            Marshal.FreeHGlobal(blobPtr);
        }
    }
}
'@

$tokenDir = Join-Path $env:LOCALAPPDATA 'ClaudeGateway'
New-Item -ItemType Directory -Force -Path $tokenDir | Out-Null
$token = Read-Host -AsSecureString -Prompt 'LLM gateway token'
New-Object Management.Automation.PSCredential('gateway', $token) | Export-Clixml -Path (Join-Path $tokenDir 'token.xml')
Write-Host 'Gateway token stored.'

if (-not $SkipDeployCredential) {
    $deploy = Get-Credential -Message 'CE dev org deploy account (DOMAIN\user)'
    [CredentialStore]::Write($DeployCredentialTarget, $deploy.UserName, $deploy.GetNetworkCredential().Password)
    Write-Host "Deploy account stored in Credential Manager as '$DeployCredentialTarget'."
}

if (-not $SkipReadCredential) {
    $read = Get-Credential -Message 'CE dev org read-only account for the crm-dev MCP tools (DOMAIN\user)'
    [CredentialStore]::Write($ReadCredentialTarget, $read.UserName, $read.GetNetworkCredential().Password)
    Write-Host "Read-only account stored in Credential Manager as '$ReadCredentialTarget'."
}

git config --global user.name $GitUserName
git config --global user.email $GitUserEmail

if ($RepoUrl) {
    Push-Location C:\src
    try { git clone $RepoUrl } finally { Pop-Location }
}

claude --version
