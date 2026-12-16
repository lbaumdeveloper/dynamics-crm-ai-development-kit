# Solution repo template

Copy these files into the root of a CE solution repository:

| File | Purpose |
|---|---|
| `CLAUDE.md` | Project rules the agent loads in every session. Replace the placeholders (paths, framework, prefix). |
| `.claude/skills/fix-bug/` | Bug-fix loop: trace log, failing FakeXrmEasy test, fix, deploy to dev, verify, PR |
| `.claude/skills/review-change/` | Review checklist for plugins, web resources and solution XML |
| `.claude/skills/implement-feature/` | Test-first feature workflow |
| `crmkit.json` | Paths and deploy settings for `crmkit` |
| `.gitlab-ci.yml` | CI/CD gate: lint, unit tests, pack on every merge request; manual deploy to the test org from `main` |

Then:

1. Edit `crmkit.json`: solution unique name, unpacked folder, map file, `.sln`, test projects, plugin paths and spkl profile, web resource rules, dev org URL.
2. Add `out/` and `webresources/dist/` to `.gitignore`.
3. Run `crmkit changes` and `crmkit build` once in the dev VM.
4. For JUnit test reports in GitLab, add the `JunitXml.TestLogger` package to each test project.
5. Set up the runner and variables as described in [the setup guide](../docs/SETUP.md#9-cicd-gate-gitlab).

Permissions for `crmkit` and the `crm-dev` MCP tools come from the managed settings in the VM image, not from `.claude/settings.json`, because the image sets `allowManagedPermissionRulesOnly`.

## Analyzers

`crmkit lint` builds with warnings as errors. For SDK-style plugin projects, enable the .NET analyzers in a `Directory.Build.props`:

```xml
<Project>
  <PropertyGroup>
    <EnableNETAnalyzers>true</EnableNETAnalyzers>
    <AnalysisLevel>latest-recommended</AnalysisLevel>
  </PropertyGroup>
</Project>
```

Legacy (non SDK-style) projects need the `Microsoft.CodeAnalysis.NetAnalyzers` package instead.
