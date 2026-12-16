# crmkit

Build, test, pack and deploy commands for a CE on-prem solution repo. Installed in the dev VM at `C:\Tools\crm-kit` (on PATH as `crmkit`); CI uses the same module. Runs on Windows PowerShell 5.1.

Each solution repo has a `crmkit.json` at its root. See [`solution-template/crmkit.json`](../solution-template/crmkit.json).

## Commands

| Command | What it does |
|---|---|
| `crmkit build [-Configuration Debug]` | `msbuild <solutionFile> /restore`, then `npm run build` in `webResources.packageFolder` |
| `crmkit test` | `dotnet test` for each `build.testProjects`, then `npm test` |
| `crmkit lint` | Build with `TreatWarningsAsErrors` (Roslyn analyzers), then `npm run lint` |
| `crmkit pack [-PackageType Managed] [-OutputDirectory out]` | SolutionPackager pack of `solution.folder` with `solution.mapFile` |
| `crmkit changes [-Base origin/main]` | Lists what `deploy-dev` would deploy |
| `crmkit deploy-dev [-PlanOnly] [-IncludeSolution -Force]` | Deploys changed components to the dev org |
| `crmkit import -ZipFile x.zip -Url https://crm-test/Org` | Imports a solution zip and publishes (CI) |

## How deploy-dev picks components

The dev org is shared, so `deploy-dev` deploys only what differs from the merge base with `baseBranch` (committed, uncommitted and untracked files):

- **Plugin assemblies**: a changed file under any of a plugin's `paths` deploys that assembly with spkl.onprem, using `spkl.pluginArgs` (`{path}`, `{connection}`, `{profile}` are replaced). spkl registers the steps from the `CrmPluginRegistration` attributes.
- **Web resources**: each changed file is matched against `webResources.files` rules (regex `source`, `output` and `uniqueName` templates with `$1`). Matching outputs are uploaded directly through the SDK: unchanged content is skipped, new web resources are created and added to the solution, and only the touched ones are published.
- **Solution XML**: reported, not deployed. `-IncludeSolution -Force` packs and imports the whole unmanaged solution, which overwrites other developers' unexported changes in that solution.
- Deleted web resources are reported, not removed.

A plugin assembly is always deployed as a whole. If two developers change the same assembly, the last deploy wins in dev.

## Credentials

- Dev VM: Windows Credential Manager target `dev.credentialTarget` (default `CrmDev:deploy`), written by `Initialize-DevUser.ps1`.
- CI: `CRM_USERNAME` (`DOMAIN\user`) and `CRM_PASSWORD` environment variables.

The connection string (`AuthType=AD`) is passed to spkl on its command line, so it is visible to processes of the same user. It is masked in crmkit's own output.

Registering plugins on-prem needs the **System Administrator** role in the org (sandbox isolation) or membership in **Deployment Administrators** (isolation none), per [Microsoft's on-prem docs](https://learn.microsoft.com/dynamics365/customerengagement/on-premises/developer/register-deploy-plugins?view=op-9-1). The deploy account is therefore powerful in the dev org; never give it rights in test or prod.

## Tests

```powershell
Invoke-Pester ./tests     # Pester 5
```

## Not verified yet

- spkl.onprem's command line. `pluginArgs` defaults to upstream spkl syntax (`spkl plugins <path> <connection> /p:<profile>`); adjust it in `crmkit.json` if your fork differs.
- Web resource upload, solution import and `CrmServiceClient` with `AuthType=AD` from the non-domain VM. The code uses standard SDK messages but has not run against your org.
