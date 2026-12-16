. C:\Build\provision\common.ps1

$installer = Get-VerifiedInstaller -Name git
Invoke-Installer -FilePath $installer -ArgumentList @(
    '/VERYSILENT', '/NORESTART', '/NOCANCEL', '/SP-', '/SUPPRESSMSGBOXES',
    '/COMPONENTS="gitlfs,assoc,assoc_sh"',
    '/o:PathOption=Cmd',
    '/o:CRLFOption=CRLFCommitAsIs'
)

$env:Path = [Environment]::GetEnvironmentVariable('Path', 'Machine')
git --version
