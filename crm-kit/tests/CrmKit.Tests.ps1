BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..' 'CrmKit.psm1') -Force

    function New-TestRepo {
        $root = Join-Path ([IO.Path]::GetTempPath()) ("crmkit-" + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $root | Out-Null
        @'
{
  "baseBranch": "main",
  "solution": { "uniqueName": "Contoso", "folder": "solution/src" },
  "plugins": [
    { "name": "Contoso.Plugins", "paths": ["src/Contoso.Plugins", "src/Contoso.Common/"], "spklPath": "src/Contoso.Plugins", "spklProfile": "default" }
  ],
  "webResources": {
    "files": [
      { "source": "^webresources/src/(.+)\\.ts$", "output": "webresources/dist/$1.js", "uniqueName": "new_/$1.js" },
      { "source": "^webresources/static/(.+\\.(html|css|png|svg))$", "output": "webresources/static/$1", "uniqueName": "new_/$1" }
    ]
  }
}
'@ | Set-Content (Join-Path $root 'crmkit.json')
        $root
    }
}

Describe 'Get-CrmKitConfig' {
    It 'fills defaults' {
        $root = New-TestRepo
        $config = Get-CrmKitConfig -Root $root

        $config.build.configuration | Should -Be 'Release'
        $config.solution.packageType | Should -Be 'Unmanaged'
        $config.spkl.exe | Should -Be 'spkl.exe'
        $config.dev.credentialTarget | Should -Be 'CrmDev:deploy'
        @($config.build.testLoggers) | Should -Be @('trx')
    }

    It 'fails without crmkit.json' {
        { Get-CrmKitConfig -Root ([IO.Path]::GetTempPath()) } | Should -Throw '*crmkit.json not found*'
    }
}

Describe 'Get-CrmKitChangeSet' {
    BeforeAll { $config = Get-CrmKitConfig -Root (New-TestRepo) }

    It 'maps files to plugins, web resources, solution and other' {
        $changes = Get-CrmKitChangeSet -Config $config -ChangedFiles @(
            'src/Contoso.Common/Guard.cs',
            'src/Contoso.Plugins/AccountPostUpdate.cs',
            'webresources/src/forms/account.ts',
            'webresources/static/img/logo.svg',
            'solution/src/Entities/account/Entity.xml',
            'README.md'
        ) -DeletedFiles @('webresources/src/old.ts')

        @($changes.Plugins).Count | Should -Be 1
        $changes.Plugins[0].name | Should -Be 'Contoso.Plugins'
        @($changes.WebResources.UniqueName) | Should -Be @('new_/forms/account.js', 'new_/img/logo.svg')
        $changes.WebResources[0].Output | Should -Be 'webresources/dist/forms/account.js'
        @($changes.Solution) | Should -Be @('solution/src/Entities/account/Entity.xml')
        @($changes.Other) | Should -Be @('README.md')
        $changes.DeletedWebResources[0].UniqueName | Should -Be 'new_/old.js'
    }

    It 'does not match a plugin path that is only a name prefix' {
        $changes = Get-CrmKitChangeSet -Config $config -ChangedFiles @('src/Contoso.PluginsLegacy/X.cs')
        @($changes.Plugins).Count | Should -Be 0
    }

    It 'accepts backslash paths' {
        $changes = Get-CrmKitChangeSet -Config $config -ChangedFiles @('webresources\src\a.ts')
        $changes.WebResources[0].UniqueName | Should -Be 'new_/a.js'
    }
}

Describe 'Get-CrmKitChangedFiles' {
    It 'includes committed, uncommitted and untracked changes since the merge base' {
        $root = New-TestRepo
        Push-Location $root
        try {
            git init -q -b main
            git config user.email 'test@example.invalid'
            git config user.name 'test'
            New-Item -ItemType Directory -Path 'src/Contoso.Plugins' -Force | Out-Null
            'a' | Set-Content 'src/Contoso.Plugins/A.cs'
            'b' | Set-Content 'src/Contoso.Plugins/B.cs'
            git add -A; git commit -q -m init
            git checkout -q -b feature
            'a2' | Set-Content 'src/Contoso.Plugins/A.cs'
            git commit -q -am change
            'b2' | Set-Content 'src/Contoso.Plugins/B.cs'
            'c' | Set-Content 'src/Contoso.Plugins/C.cs'
        }
        finally { Pop-Location }

        $files = Get-CrmKitChangedFiles -Config (Get-CrmKitConfig -Root $root)
        $files.Changed | Should -Be @('src/Contoso.Plugins/A.cs', 'src/Contoso.Plugins/B.cs', 'src/Contoso.Plugins/C.cs')
    }
}

Describe 'New-CrmKitConnectionString' {
    It 'splits DOMAIN\user and quotes values' {
        $value = New-CrmKitConnectionString -Url 'https://crm.corp.local/Dev' -UserName 'CORP\svc-deploy' -Password "p;a'ss"
        $value | Should -Be "AuthType=AD;Url='https://crm.corp.local/Dev';Domain='CORP';Username='svc-deploy';Password='p;a''ss';RequireNewInstance=true"
    }

    It 'omits Domain for UPN names' {
        New-CrmKitConnectionString -Url 'https://x' -UserName 'svc@corp.local' -Password 'p' | Should -Not -Match 'Domain='
    }
}

Describe 'Invoke-CrmKitDeployDev guard' {
    It 'refuses -IncludeSolution without -Force' {
        $config = Get-CrmKitConfig -Root (New-TestRepo)
        Mock -ModuleName CrmKit Get-CrmKitChangeSet {
            [pscustomobject]@{ Plugins = @(); WebResources = @(); DeletedWebResources = @(); Solution = @('solution/src/x.xml'); Other = @() }
        }
        { Invoke-CrmKitDeployDev -Config $config -IncludeSolution 6>$null } | Should -Throw '*overwrites unexported changes*'
    }
}
