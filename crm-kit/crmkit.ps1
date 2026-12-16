#Requires -Version 5.1
<#
.SYNOPSIS
    Build, test, pack and deploy a Dynamics 365 CE solution repository described by crmkit.json.
.DESCRIPTION
    Commands:
      build        Build plugins (MSBuild) and web resources (npm run build)
      test         Run unit tests (dotnet test, npm test)
      lint         Build with analyzer warnings as errors and run ESLint
      pack         Pack the unpacked solution with SolutionPackager
      changes      Show which components differ from the base branch (read-only)
      deploy-dev   Deploy only changed plugin assemblies and web resources to the dev org
      import       Import a packed solution zip into an org (CI, or -IncludeSolution use)
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory, Position = 0)]
    [ValidateSet('build', 'test', 'lint', 'pack', 'changes', 'deploy-dev', 'import')]
    [string]$Command,

    [string]$Base,
    [string]$Configuration,
    [ValidateSet('Unmanaged', 'Managed')]
    [string]$PackageType,
    [string]$OutputDirectory,
    [string]$ZipFile,
    [string]$Url,
    [string[]]$Logger,
    [switch]$IncludeSolution,
    [switch]$PlanOnly,
    [switch]$Force
)

$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'CrmKit.psm1') -Force

$config = Get-CrmKitConfig
if ($Configuration) { $config.build.configuration = $Configuration }
if ($Logger) { $config.build.testLoggers = $Logger }

switch ($Command) {
    'build' { Invoke-CrmKitBuild -Config $config }
    'test' { Invoke-CrmKitTest -Config $config }
    'lint' { Invoke-CrmKitLint -Config $config }
    'pack' {
        $type = if ($PackageType) { $PackageType } else { $config.solution.packageType }
        Invoke-CrmKitPack -Config $config -PackageType $type -OutputDirectory $OutputDirectory | Write-Output
    }
    'changes' { Get-CrmKitChangeSet -Config $config -Base $Base | Format-CrmKitChangeSet }
    'deploy-dev' { Invoke-CrmKitDeployDev -Config $config -Base $Base -IncludeSolution:$IncludeSolution -PlanOnly:$PlanOnly -Force:$Force }
    'import' { Invoke-CrmKitImport -Config $config -ZipFile $ZipFile -Url $Url }
}
