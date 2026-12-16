#Requires -Version 5.1
Set-StrictMode -Version 3.0

$script:WebResourceTypes = @{
    '.htm' = 1; '.html' = 1; '.css' = 2; '.js' = 3; '.xml' = 4; '.png' = 5; '.jpg' = 6; '.jpeg' = 6
    '.gif' = 7; '.xap' = 8; '.xsl' = 9; '.xslt' = 9; '.ico' = 10; '.svg' = 11; '.resx' = 12
}

<#
.SYNOPSIS
    Loads crmkit.json from the root of the current git repository and fills in defaults.
#>
function Get-CrmKitConfig {
    [CmdletBinding()]
    param([string]$Root)

    if (-not $Root) {
        $Root = (& git rev-parse --show-toplevel 2>$null)
        if ($LASTEXITCODE -ne 0 -or -not $Root) { throw 'crmkit must run inside a git repository.' }
    }

    $path = Join-Path $Root 'crmkit.json'
    if (-not (Test-Path $path)) { throw "crmkit.json not found in $Root" }
    $config = Get-Content $path -Raw | ConvertFrom-Json

    $defaults = [ordered]@{
        baseBranch   = 'origin/main'
        solution     = [pscustomobject]@{}
        build        = [pscustomobject]@{}
        plugins      = @()
        webResources = [pscustomobject]@{}
        spkl         = [pscustomobject]@{}
        dev          = [pscustomobject]@{}
    }
    foreach ($key in $defaults.Keys) { Add-Default $config $key $defaults[$key] }

    Add-Default $config.solution 'packageType' 'Unmanaged'
    Add-Default $config.solution 'outputDirectory' 'out'
    Add-Default $config.build 'configuration' 'Release'
    Add-Default $config.build 'testProjects' @()
    Add-Default $config.build 'msbuildArgs' @()
    Add-Default $config.build 'testLoggers' @('trx')
    Add-Default $config.webResources 'files' @()
    Add-Default $config.webResources 'packageFolder' $null
    Add-Default $config.spkl 'exe' 'spkl.exe'
    Add-Default $config.spkl 'pluginArgs' @('plugins', '{path}', '{connection}', '/p:{profile}')
    Add-Default $config.dev 'url' $env:CRM_DEV_URL
    Add-Default $config.dev 'credentialTarget' 'CrmDev:deploy'

    $config | Add-Member -NotePropertyName root -NotePropertyValue (Resolve-Path $Root).Path -Force
    $config
}

function Test-Property($Object, [string]$Name) {
    $null -ne $Object -and $null -ne $Object.PSObject.Properties[$Name]
}

function Add-Default($Object, [string]$Name, $Value) {
    if (-not (Test-Property $Object $Name)) {
        $Object | Add-Member -NotePropertyName $Name -NotePropertyValue $Value
    }
}

<#
.SYNOPSIS
    Runs a native command and throws if it exits with a non-zero code.
#>
function Invoke-Native {
    param(
        [Parameter(Mandatory)][string]$FilePath,
        [string[]]$ArgumentList = @(),
        [string]$WorkingDirectory,
        [string]$DisplayArguments
    )

    $shown = if ($DisplayArguments) { $DisplayArguments } else { $ArgumentList -join ' ' }
    Write-Host "> $FilePath $shown" -ForegroundColor DarkGray
    if ($WorkingDirectory) { Push-Location $WorkingDirectory }
    try {
        & $FilePath @ArgumentList
        if ($LASTEXITCODE -ne 0) { throw "$FilePath exited with code $LASTEXITCODE" }
    }
    finally {
        if ($WorkingDirectory) { Pop-Location }
    }
}

function Resolve-RepoPath($Config, [string]$RelativePath) {
    Join-Path $Config.root ($RelativePath -replace '/', [IO.Path]::DirectorySeparatorChar)
}

function Get-NpmFolder($Config) {
    $folder = $Config.webResources.packageFolder
    if (-not $folder) { return $null }
    $full = Resolve-RepoPath $Config $folder
    if (Test-Path (Join-Path $full 'package.json')) { $full } else { $null }
}

function Test-NpmScript([string]$Folder, [string]$Script) {
    $package = Get-Content (Join-Path $Folder 'package.json') -Raw | ConvertFrom-Json
    (Test-Property $package 'scripts') -and (Test-Property $package.scripts $Script)
}

function Invoke-NpmScript($Config, [string]$Script) {
    $folder = Get-NpmFolder $Config
    if (-not $folder -or -not (Test-NpmScript $folder $Script)) { return }
    if (-not (Test-Path (Join-Path $folder 'node_modules'))) {
        Invoke-Native -FilePath 'npm' -ArgumentList @('ci') -WorkingDirectory $folder
    }
    Invoke-Native -FilePath 'npm' -ArgumentList @('run', $Script) -WorkingDirectory $folder
}

<#
.SYNOPSIS
    Builds the .NET solution with MSBuild and the web resources with npm.
#>
function Invoke-CrmKitBuild {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Config, [string[]]$ExtraMsBuildArgs = @())

    if ((Test-Property $Config.build 'solutionFile') -and $Config.build.solutionFile) {
        $arguments = @(
            (Resolve-RepoPath $Config $Config.build.solutionFile),
            '/restore', '/m', '/nologo', '/v:minimal',
            "/p:Configuration=$($Config.build.configuration)"
        ) + @($Config.build.msbuildArgs) + $ExtraMsBuildArgs
        Invoke-Native -FilePath 'msbuild' -ArgumentList $arguments
    }
    Invoke-NpmScript $Config 'build'
}

<#
.SYNOPSIS
    Runs the configured .NET test projects and the npm test script.
#>
function Invoke-CrmKitTest {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Config)

    $results = Join-Path (Resolve-RepoPath $Config $Config.solution.outputDirectory) 'test-results'
    $loggers = @($Config.build.testLoggers | ForEach-Object { '--logger'; $_ })
    foreach ($project in @($Config.build.testProjects)) {
        Invoke-Native -FilePath 'dotnet' -ArgumentList (@(
                'test', (Resolve-RepoPath $Config $project),
                '--configuration', $Config.build.configuration,
                '--results-directory', $results
            ) + $loggers)
    }
    Invoke-NpmScript $Config 'test'
}

<#
.SYNOPSIS
    Builds with analyzer and compiler warnings as errors, then runs the npm lint script (ESLint).
#>
function Invoke-CrmKitLint {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Config)

    if ((Test-Property $Config.build 'solutionFile') -and $Config.build.solutionFile) {
        Invoke-CrmKitBuild -Config $Config -ExtraMsBuildArgs @('/p:TreatWarningsAsErrors=true', '/p:EnforceCodeStyleInBuild=true')
    }
    Invoke-NpmScript $Config 'lint'
}

<#
.SYNOPSIS
    Packs the unpacked solution folder into a zip with SolutionPackager and returns the zip path.
#>
function Invoke-CrmKitPack {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Config,
        [ValidateSet('Unmanaged', 'Managed')][string]$PackageType = 'Unmanaged',
        [string]$OutputDirectory
    )

    foreach ($key in 'uniqueName', 'folder') {
        if (-not (Test-Property $Config.solution $key)) { throw "crmkit.json: solution.$key is required for pack" }
    }

    $outDir = if ($OutputDirectory) { $OutputDirectory } else { Resolve-RepoPath $Config $Config.solution.outputDirectory }
    New-Item -ItemType Directory -Force -Path $outDir | Out-Null
    $zip = Join-Path $outDir ("{0}_{1}.zip" -f $Config.solution.uniqueName, $PackageType.ToLowerInvariant())

    $arguments = @(
        '/action:Pack',
        "/zipfile:$zip",
        "/folder:$(Resolve-RepoPath $Config $Config.solution.folder)",
        "/packagetype:$PackageType",
        '/nologo'
    )
    if ((Test-Property $Config.solution 'mapFile') -and $Config.solution.mapFile) {
        $arguments += "/map:$(Resolve-RepoPath $Config $Config.solution.mapFile)"
    }

    Invoke-Native -FilePath 'SolutionPackager.exe' -ArgumentList $arguments
    $zip
}

<#
.SYNOPSIS
    Lists repository files that differ from the merge base with the base branch, including uncommitted and untracked files.
#>
function Get-CrmKitChangedFiles {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Config, [string]$Base)

    $baseRef = if ($Base) { $Base } else { $Config.baseBranch }
    Push-Location $Config.root
    try {
        $mergeBase = (& git merge-base HEAD $baseRef 2>$null)
        if ($LASTEXITCODE -ne 0 -or -not $mergeBase) { throw "No merge base between HEAD and '$baseRef'. Fetch it or pass -Base." }

        $changed = @(& git diff --name-only --diff-filter=ACMR $mergeBase) + @(& git ls-files --others --exclude-standard)
        $deleted = @(& git diff --name-only --diff-filter=D $mergeBase)
    }
    finally {
        Pop-Location
    }

    [pscustomobject]@{
        Base    = $baseRef
        Changed = @($changed | Where-Object { $_ } | Sort-Object -Unique)
        Deleted = @($deleted | Where-Object { $_ } | Sort-Object -Unique)
    }
}

<#
.SYNOPSIS
    Maps changed files to deployable components: plugin assemblies, web resources and solution metadata.
#>
function Get-CrmKitChangeSet {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Config,
        [string]$Base,
        [string[]]$ChangedFiles,
        [string[]]$DeletedFiles = @()
    )

    if (-not $PSBoundParameters.ContainsKey('ChangedFiles')) {
        $files = Get-CrmKitChangedFiles -Config $Config -Base $Base
        $ChangedFiles = $files.Changed
        $DeletedFiles = $files.Deleted
    }

    $plugins = New-Object System.Collections.Generic.List[object]
    $webResources = New-Object System.Collections.Generic.List[object]
    $solution = New-Object System.Collections.Generic.List[string]
    $other = New-Object System.Collections.Generic.List[string]
    $solutionFolder = if ((Test-Property $Config.solution 'folder')) { ($Config.solution.folder -replace '\\', '/').TrimEnd('/') + '/' } else { $null }

    foreach ($file in @($ChangedFiles)) {
        $path = $file -replace '\\', '/'
        $matched = $false

        foreach ($plugin in @($Config.plugins)) {
            $hit = @($plugin.paths) | Where-Object { $path.StartsWith((($_ -replace '\\', '/').TrimEnd('/') + '/'), [StringComparison]::OrdinalIgnoreCase) }
            if ($hit) {
                if (-not ($plugins | Where-Object { $_.name -eq $plugin.name })) { $plugins.Add($plugin) }
                $matched = $true
            }
        }

        $resource = Resolve-CrmKitWebResource -Config $Config -Path $path
        if ($resource) {
            if (-not ($webResources | Where-Object { $_.UniqueName -eq $resource.UniqueName })) { $webResources.Add($resource) }
            $matched = $true
        }

        if ($solutionFolder -and $path.StartsWith($solutionFolder, [StringComparison]::OrdinalIgnoreCase)) {
            $solution.Add($path)
            $matched = $true
        }

        if (-not $matched) { $other.Add($path) }
    }

    $deletedResources = @($DeletedFiles | ForEach-Object { Resolve-CrmKitWebResource -Config $Config -Path ($_ -replace '\\', '/') } | Where-Object { $_ })

    [pscustomobject]@{
        Plugins             = $plugins.ToArray()
        WebResources        = $webResources.ToArray()
        DeletedWebResources = $deletedResources
        Solution            = $solution.ToArray()
        Other               = $other.ToArray()
    }
}

<#
.SYNOPSIS
    Applies the webResources.files rules to a repository path. Returns the output file and unique name, or null.
#>
function Resolve-CrmKitWebResource {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Config, [Parameter(Mandatory)][string]$Path)

    foreach ($rule in @($Config.webResources.files)) {
        $match = [regex]::Match($Path, $rule.source, 'IgnoreCase')
        if ($match.Success) {
            return [pscustomobject]@{
                Source     = $Path
                Output     = $match.Result($rule.output)
                UniqueName = $match.Result($rule.uniqueName)
            }
        }
    }
    $null
}

function Format-CrmKitChangeSet {
    param([Parameter(ValueFromPipeline)]$ChangeSet)

    process {
        Write-Output 'Plugin assemblies:'
        if ($ChangeSet.Plugins.Count) { $ChangeSet.Plugins | ForEach-Object { "  $($_.name) (spkl profile '$($_.spklProfile)')" } } else { '  none' }
        Write-Output 'Web resources:'
        if ($ChangeSet.WebResources.Count) { $ChangeSet.WebResources | ForEach-Object { "  $($_.UniqueName) <- $($_.Output)" } } else { '  none' }
        if ($ChangeSet.DeletedWebResources.Count) {
            Write-Output 'Deleted web resources (not removed from the org automatically):'
            $ChangeSet.DeletedWebResources | ForEach-Object { "  $($_.UniqueName)" }
        }
        Write-Output 'Solution metadata (needs -IncludeSolution, imports the whole solution):'
        if ($ChangeSet.Solution.Count) { $ChangeSet.Solution | ForEach-Object { "  $_" } } else { '  none' }
        if ($ChangeSet.Other.Count) {
            Write-Output 'Other changed files (not deployed):'
            $ChangeSet.Other | ForEach-Object { "  $_" }
        }
    }
}

<#
.SYNOPSIS
    Builds an AD (on-premises) connection string for CrmServiceClient. Values are quoted so ';' and '=' are safe.
#>
function New-CrmKitConnectionString {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Url,
        [Parameter(Mandatory)][string]$UserName,
        [Parameter(Mandatory)][string]$Password
    )

    $domain = $null
    $user = $UserName
    if ($UserName -match '^([^\\]+)\\(.+)$') {
        $domain = $Matches[1]
        $user = $Matches[2]
    }

    $parts = @("AuthType=AD", "Url=$(Format-ConnectionValue $Url)")
    if ($domain) { $parts += "Domain=$(Format-ConnectionValue $domain)" }
    $parts += "Username=$(Format-ConnectionValue $user)"
    $parts += "Password=$(Format-ConnectionValue $Password)"
    $parts += 'RequireNewInstance=true'
    $parts -join ';'
}

function Format-ConnectionValue([string]$Value) {
    "'" + $Value.Replace("'", "''") + "'"
}

<#
.SYNOPSIS
    Reads a generic credential of the current user from Windows Credential Manager.
#>
function Get-CrmKitStoredCredential {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Target)

    if (-not ('CrmKit.CredentialReader' -as [type])) {
        Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;

namespace CrmKit
{
    /// <summary>Reads generic credentials from Windows Credential Manager.</summary>
    public static class CredentialReader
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
        private static extern bool CredRead(string target, int type, int flags, out IntPtr credential);

        [DllImport("advapi32.dll")]
        private static extern void CredFree(IntPtr buffer);

        /// <summary>Returns { userName, password } or null when the target does not exist.</summary>
        public static string[] Read(string target)
        {
            IntPtr pointer;
            if (!CredRead(target, 1, 0, out pointer)) return null;
            try
            {
                var credential = (CREDENTIAL)Marshal.PtrToStructure(pointer, typeof(CREDENTIAL));
                var password = credential.CredentialBlobSize > 0
                    ? Marshal.PtrToStringUni(credential.CredentialBlob, credential.CredentialBlobSize / 2)
                    : string.Empty;
                return new[] { credential.UserName, password };
            }
            finally
            {
                CredFree(pointer);
            }
        }
    }
}
'@
    }

    $result = [CrmKit.CredentialReader]::Read($Target)
    if (-not $result) { throw "No credential '$Target' in Windows Credential Manager. Run Initialize-DevUser.ps1 first." }
    [pscustomobject]@{ UserName = $result[0]; Password = $result[1] }
}

<#
.SYNOPSIS
    Resolves the connection string for an org: CRM_USERNAME/CRM_PASSWORD environment variables (CI) or Credential Manager (dev VM).
#>
function Get-CrmKitConnectionString {
    param([Parameter(Mandatory)][string]$Url, [string]$CredentialTarget)

    if ($env:CRM_USERNAME -and $env:CRM_PASSWORD) {
        return New-CrmKitConnectionString -Url $Url -UserName $env:CRM_USERNAME -Password $env:CRM_PASSWORD
    }
    if (-not $CredentialTarget) { throw 'Set CRM_USERNAME and CRM_PASSWORD, or configure a credential target.' }
    $credential = Get-CrmKitStoredCredential -Target $CredentialTarget
    New-CrmKitConnectionString -Url $Url -UserName $credential.UserName -Password $credential.Password
}

<#
.SYNOPSIS
    Opens a CrmServiceClient using Microsoft.Xrm.Data.PowerShell's assemblies.
#>
function Connect-CrmKitOrg {
    param([Parameter(Mandatory)][string]$ConnectionString)

    Import-Module Microsoft.Xrm.Data.PowerShell -ErrorAction Stop
    [Microsoft.Xrm.Tooling.Connector.CrmServiceClient]::MaxConnectionTimeout = [TimeSpan]::FromMinutes(30)
    $client = New-Object Microsoft.Xrm.Tooling.Connector.CrmServiceClient($ConnectionString)
    if (-not $client.IsReady) { throw "Could not connect to CE: $($client.LastCrmError)" }
    $client
}

<#
.SYNOPSIS
    Creates or updates the given web resources, skips unchanged content, adds new ones to the solution and publishes them.
#>
function Publish-CrmKitWebResources {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Config,
        [Parameter(Mandatory)]$Client,
        [Parameter(Mandatory)][object[]]$WebResources
    )

    $solutionName = if ((Test-Property $Config.webResources 'solutionUniqueName')) { $Config.webResources.solutionUniqueName } else { $Config.solution.uniqueName }
    $published = New-Object System.Collections.Generic.List[guid]

    foreach ($resource in $WebResources) {
        $file = Resolve-RepoPath $Config $resource.Output
        if (-not (Test-Path $file)) { throw "Build output not found for $($resource.UniqueName): $file" }
        $content = [Convert]::ToBase64String([IO.File]::ReadAllBytes($file))

        $query = New-Object Microsoft.Xrm.Sdk.Query.QueryExpression('webresource')
        $query.ColumnSet = New-Object Microsoft.Xrm.Sdk.Query.ColumnSet('webresourceid', 'content')
        $query.Criteria.AddCondition('name', [Microsoft.Xrm.Sdk.Query.ConditionOperator]::Equal, [object[]]@($resource.UniqueName))
        $existing = $Client.RetrieveMultiple($query).Entities | Select-Object -First 1

        if ($existing) {
            if ($existing.Contains('content') -and $existing['content'] -eq $content) {
                Write-Host "  unchanged  $($resource.UniqueName)"
                continue
            }
            $update = New-Object Microsoft.Xrm.Sdk.Entity('webresource', $existing.Id)
            $update['content'] = $content
            $Client.Update($update)
            $published.Add($existing.Id)
            Write-Host "  updated    $($resource.UniqueName)"
        }
        else {
            $extension = [IO.Path]::GetExtension($resource.UniqueName).ToLowerInvariant()
            if (-not $script:WebResourceTypes.ContainsKey($extension)) { throw "Unknown web resource type for $($resource.UniqueName)" }
            if (-not $solutionName) { throw 'crmkit.json: solution.uniqueName is required to create new web resources' }

            $create = New-Object Microsoft.Xrm.Sdk.Entity('webresource')
            $create['name'] = $resource.UniqueName
            $create['displayname'] = $resource.UniqueName
            $create['content'] = $content
            $create['webresourcetype'] = New-Object Microsoft.Xrm.Sdk.OptionSetValue($script:WebResourceTypes[$extension])
            $id = $Client.Create($create)

            $add = New-Object Microsoft.Crm.Sdk.Messages.AddSolutionComponentRequest
            $add.ComponentType = 61
            $add.ComponentId = $id
            $add.SolutionUniqueName = $solutionName
            [void]$Client.Execute($add)
            $published.Add($id)
            Write-Host "  created    $($resource.UniqueName) (added to $solutionName)"
        }
    }

    if ($published.Count -gt 0) {
        $ids = ($published | ForEach-Object { "<webresource>{$_}</webresource>" }) -join ''
        $publish = New-Object Microsoft.Crm.Sdk.Messages.PublishXmlRequest
        $publish.ParameterXml = "<importexportxml><webresources>$ids</webresources></importexportxml>"
        [void]$Client.Execute($publish)
        Write-Host "  published  $($published.Count) web resource(s)"
    }
}

<#
.SYNOPSIS
    Deploys plugin assemblies with spkl.onprem using the configured argument template.
#>
function Publish-CrmKitPlugin {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Config, [Parameter(Mandatory)]$Plugin, [Parameter(Mandatory)][string]$ConnectionString)

    $path = Resolve-RepoPath $Config $Plugin.spklPath
    $arguments = @($Config.spkl.pluginArgs | ForEach-Object {
            $_.Replace('{path}', $path).Replace('{connection}', $ConnectionString).Replace('{profile}', $Plugin.spklProfile)
        })
    $display = ($Config.spkl.pluginArgs | ForEach-Object {
            $_.Replace('{path}', $path).Replace('{connection}', '***').Replace('{profile}', $Plugin.spklProfile)
        }) -join ' '
    Invoke-Native -FilePath $Config.spkl.exe -ArgumentList $arguments -DisplayArguments $display
}

<#
.SYNOPSIS
    Imports a solution zip and publishes all customizations.
#>
function Import-CrmKitSolution {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Client, [Parameter(Mandatory)][string]$ZipFile)

    $request = New-Object Microsoft.Crm.Sdk.Messages.ImportSolutionRequest
    $request.CustomizationFile = [IO.File]::ReadAllBytes((Resolve-Path $ZipFile).Path)
    $request.PublishWorkflows = $true
    $request.OverwriteUnmanagedCustomizations = $true
    $request.ImportJobId = [guid]::NewGuid()

    Write-Host "Importing $ZipFile (import job $($request.ImportJobId))"
    [void]$Client.Execute($request)
    [void]$Client.Execute((New-Object Microsoft.Crm.Sdk.Messages.PublishAllXmlRequest))
    Write-Host 'Import and publish finished.'
}

<#
.SYNOPSIS
    Deploys only the components changed on this branch to the shared dev org.
#>
function Invoke-CrmKitDeployDev {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Config,
        [string]$Base,
        [switch]$IncludeSolution,
        [switch]$PlanOnly,
        [switch]$Force
    )

    $changes = Get-CrmKitChangeSet -Config $Config -Base $Base
    $changes | Format-CrmKitChangeSet | Write-Host

    $hasCode = $changes.Plugins.Count -gt 0 -or $changes.WebResources.Count -gt 0
    if ($PlanOnly) { return }
    if (-not $hasCode -and -not ($IncludeSolution -and $changes.Solution.Count -gt 0)) {
        Write-Host 'Nothing to deploy.'
        return
    }
    if ($IncludeSolution -and -not $Force) {
        throw '-IncludeSolution imports the whole solution into the shared dev org and overwrites unexported changes of other developers in it. Add -Force after agreeing with the team.'
    }
    if (-not $Config.dev.url) { throw 'Set dev.url in crmkit.json or CRM_DEV_URL.' }

    Invoke-CrmKitBuild -Config $Config
    $connectionString = Get-CrmKitConnectionString -Url $Config.dev.url -CredentialTarget $Config.dev.credentialTarget

    foreach ($plugin in $changes.Plugins) {
        Write-Host "Deploying plugin assembly $($plugin.name)"
        Publish-CrmKitPlugin -Config $Config -Plugin $plugin -ConnectionString $connectionString
    }

    if ($changes.WebResources.Count -gt 0 -or $IncludeSolution) {
        $client = Connect-CrmKitOrg -ConnectionString $connectionString
        try {
            if ($changes.WebResources.Count -gt 0) {
                Write-Host 'Deploying web resources'
                Publish-CrmKitWebResources -Config $Config -Client $client -WebResources $changes.WebResources
            }
            if ($IncludeSolution) {
                $zip = Invoke-CrmKitPack -Config $Config -PackageType Unmanaged
                Import-CrmKitSolution -Client $client -ZipFile $zip
            }
        }
        finally {
            $client.Dispose()
        }
    }
}

<#
.SYNOPSIS
    Imports a packed solution into the org at -Url (or dev.url). Used by CI for the test org.
#>
function Invoke-CrmKitImport {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Config, [Parameter(Mandatory)][string]$ZipFile, [string]$Url)

    $target = if ($Url) { $Url } else { $Config.dev.url }
    if (-not $target) { throw 'Pass -Url or set dev.url.' }
    $credentialTarget = if ($Url) { $null } else { $Config.dev.credentialTarget }

    $client = Connect-CrmKitOrg -ConnectionString (Get-CrmKitConnectionString -Url $target -CredentialTarget $credentialTarget)
    try {
        Import-CrmKitSolution -Client $client -ZipFile $ZipFile
    }
    finally {
        $client.Dispose()
    }
}

Export-ModuleMember -Function Get-CrmKitConfig, Invoke-CrmKitBuild, Invoke-CrmKitTest, Invoke-CrmKitLint, Invoke-CrmKitPack,
    Get-CrmKitChangedFiles, Get-CrmKitChangeSet, Resolve-CrmKitWebResource, Format-CrmKitChangeSet, New-CrmKitConnectionString,
    Get-CrmKitStoredCredential, Get-CrmKitConnectionString, Connect-CrmKitOrg, Publish-CrmKitWebResources, Publish-CrmKitPlugin,
    Import-CrmKitSolution, Invoke-CrmKitDeployDev, Invoke-CrmKitImport
