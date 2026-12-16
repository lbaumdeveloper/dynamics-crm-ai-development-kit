#Requires -Version 5.1
#Requires -RunAsAdministrator
#Requires -Modules Hyper-V
<#
.SYNOPSIS
    Creates one developer VM from the golden VHDX on a Hyper-V host.
.DESCRIPTION
    Copies the golden disk, creates a Generation 2 VM with Secure Boot and vTPM on the isolated switch,
    turns off the Guest Service Interface, rotates the admin and developer passwords inside the guest
    via PowerShell Direct, and takes a 'clean' checkpoint. Prints the new passwords once.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidateLength(1, 15)][string]$VmName,
    [Parameter(Mandatory)][string]$TemplateVhdx,
    [Parameter(Mandatory)][string]$SwitchName,
    [Parameter(Mandatory)][securestring]$BuildAdminPassword,
    [string]$VmRoot = 'D:\Hyper-V\DevVMs',
    [int]$VlanId,
    [int]$MemoryGB = 16,
    [int]$ProcessorCount = 4,
    [string]$AdminUser = 'vmadmin',
    [string]$DevUser = 'dev',
    [string]$GuestServiceInterfaceName = 'Guest Service Interface',
    [switch]$KeepPowerShellDirect
)

$ErrorActionPreference = 'Stop'

<#
.SYNOPSIS
    Returns a random alphanumeric password.
#>
function New-RandomPassword {
    param([int]$Length = 24)
    $chars = 'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789'.ToCharArray()
    $bytes = New-Object byte[] $Length
    [Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($bytes)
    -join ($bytes | ForEach-Object { $chars[$_ % $chars.Length] })
}

<#
.SYNOPSIS
    Waits until PowerShell Direct accepts the given credential.
#>
function Wait-PowerShellDirect {
    param([string]$Name, [pscredential]$Credential, [int]$TimeoutMinutes = 20)
    $deadline = (Get-Date).AddMinutes($TimeoutMinutes)
    while ((Get-Date) -lt $deadline) {
        try {
            Invoke-Command -VMName $Name -Credential $Credential -ScriptBlock { $true } -ErrorAction Stop | Out-Null
            return
        }
        catch { Start-Sleep -Seconds 15 }
    }
    throw "PowerShell Direct to $Name not available after $TimeoutMinutes minutes"
}

if (Get-VM -Name $VmName -ErrorAction SilentlyContinue) { throw "VM $VmName already exists" }

$vmDir = Join-Path $VmRoot $VmName
New-Item -ItemType Directory -Force -Path $vmDir | Out-Null
$vhdx = Join-Path $vmDir "$VmName.vhdx"
Copy-Item -Path $TemplateVhdx -Destination $vhdx

$vm = New-VM -Name $VmName -Generation 2 -Path $VmRoot -VHDPath $vhdx -MemoryStartupBytes ($MemoryGB * 1GB) -SwitchName $SwitchName
Set-VMProcessor -VM $vm -Count $ProcessorCount
Set-VMMemory -VM $vm -DynamicMemoryEnabled $false
Set-VM -VM $vm -AutomaticCheckpointsEnabled $false -AutomaticStopAction ShutDown
Set-VMFirmware -VM $vm -EnableSecureBoot On -SecureBootTemplate MicrosoftWindows
Set-VMKeyProtector -VM $vm -NewLocalKeyProtector
Enable-VMTPM -VM $vm
if ($VlanId) { Set-VMNetworkAdapterVlan -VM $vm -Access -VlanId $VlanId }

$gsi = Get-VMIntegrationService -VM $vm | Where-Object Name -eq $GuestServiceInterfaceName
if (-not $gsi) { throw "Integration service '$GuestServiceInterfaceName' not found. Pass the localized name via -GuestServiceInterfaceName." }
Disable-VMIntegrationService -VM $vm -Name $GuestServiceInterfaceName

if ((Get-VMHost).EnableEnhancedSessionMode) {
    Write-Warning 'Enhanced Session Mode is enabled on this host. It allows clipboard and drive redirection; disable it with Set-VMHost -EnableEnhancedSessionMode $false.'
}

Start-VM -VM $vm
$buildCredential = New-Object Management.Automation.PSCredential($AdminUser, $BuildAdminPassword)
Wait-PowerShellDirect -Name $VmName -Credential $buildCredential

$adminPassword = New-RandomPassword
$devPassword = New-RandomPassword
Invoke-Command -VMName $VmName -Credential $buildCredential -ArgumentList $VmName, $AdminUser, $adminPassword, $DevUser, $devPassword, $KeepPowerShellDirect.IsPresent -ScriptBlock {
    param($name, $adminUser, $adminPassword, $devUser, $devPassword, $keepPsDirect)
    $ErrorActionPreference = 'Stop'
    Set-LocalUser -Name $adminUser -Password (ConvertTo-SecureString $adminPassword -AsPlainText -Force)
    Set-LocalUser -Name $devUser -Password (ConvertTo-SecureString $devPassword -AsPlainText -Force)
    if (-not $keepPsDirect) { Set-Service -Name vmicvmsession -StartupType Disabled }
    Rename-Computer -NewName $name -Force
}

Restart-VM -VM $vm -Force -Wait -For Heartbeat
Checkpoint-VM -VM $vm -SnapshotName 'clean'

[pscustomobject]@{
    VmName        = $VmName
    AdminUser     = $AdminUser
    AdminPassword = $adminPassword
    DevUser       = $DevUser
    DevPassword   = $devPassword
}
Write-Warning 'Store both passwords in your password vault now. They are not saved anywhere else.'
