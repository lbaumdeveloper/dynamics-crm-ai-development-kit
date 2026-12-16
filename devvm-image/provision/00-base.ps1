. C:\Build\provision\common.ps1

$devUser = if ($env:DEV_USER) { $env:DEV_USER } else { 'dev' }

New-Item -ItemType Directory -Force -Path $ToolsRoot, 'C:\src' | Out-Null
Set-AdminOnlyWriteAcl -Path $ToolsRoot

if (-not (Get-LocalUser -Name $devUser -ErrorAction SilentlyContinue)) {
    Add-Type -AssemblyName System.Web
    $password = ConvertTo-SecureString ([Web.Security.Membership]::GeneratePassword(32, 6)) -AsPlainText -Force
    New-LocalUser -Name $devUser -Password $password -PasswordNeverExpires -Description 'Developer and AI agent account (standard user)' | Out-Null
    Add-LocalGroupMember -Group 'Users' -Member $devUser
}

$acl = Get-Acl 'C:\src'
$acl.AddAccessRule((New-Object Security.AccessControl.FileSystemAccessRule($devUser, 'Modify', 'ContainerInherit,ObjectInherit', 'None', 'Allow')))
Set-Acl -Path 'C:\src' -AclObject $acl

$cloudContent = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\CloudContent'
New-Item -Path $cloudContent -Force | Out-Null
Set-ItemProperty -Path $cloudContent -Name DisableWindowsConsumerFeatures -Value 1 -Type DWord

Set-ItemProperty -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\FileSystem' -Name LongPathsEnabled -Value 1 -Type DWord
