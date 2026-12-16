# Project rules for Claude Code

Dynamics 365 Customer Engagement **on-premises v9** solution. Plugins (C#), web resources (TypeScript/JavaScript) and the unpacked solution live in this repo. Adjust the placeholders in this file to the repo, then keep it short: it is loaded into every session.

## Layout

<!-- Replace with the real paths. They must match crmkit.json. -->
- `src/Contoso.Plugins/` plugin assembly, steps registered with spkl `CrmPluginRegistration` attributes
- `src/Contoso.Common/` shared code used by plugins
- `tests/Contoso.Plugins.Tests/` FakeXrmEasy unit tests
- `webresources/src/` TypeScript sources, built to `webresources/dist/`
- `solution/src/` solution unpacked with SolutionPackager
- `crmkit.json` build, pack and deploy settings

## Commands

Run these with the PowerShell tool. Do not call msbuild, spkl or SolutionPackager directly.

| Command | What it does |
|---|---|
| `crmkit build` | MSBuild + `npm run build` |
| `crmkit test` | Unit tests (`dotnet test`, `npm test`) |
| `crmkit lint` | Build with warnings as errors, ESLint |
| `crmkit pack` | Pack the solution zip into `out/` (validates solution XML) |
| `crmkit changes` | Show what would be deployed (read-only) |
| `crmkit deploy-dev` | Deploy changed plugin assemblies and web resources to the shared dev org. Always asks the developer first. |

The `crm-dev` MCP tools read the dev org (read-only): `list_plugin_steps`, `get_plugin_trace_logs`, `get_async_operations`, `get_entity_metadata`, `get_option_set`, `query_records`. Use them instead of guessing field names, step registrations or error causes.

## Ground rules

- Work on a feature branch. Never commit to `main`, never force-push.
- Every plugin change comes with a FakeXrmEasy test that fails without the change.
- Run `crmkit test` and `crmkit lint` before saying a change is done.
- The dev org is shared by the whole team. Deploy only with `crmkit deploy-dev`, which deploys only what this branch changed. Never use `-IncludeSolution` unless the developer explicitly asks for it.
- Do not read or print credentials, tokens or `.pfx`/`.snk` files. Do not try to reach other hosts.
- Do not change `crmkit.json`, CI files or this file unless asked.

## Plugins

- Target framework: .NET Framework 4.6.2 <!-- or 4.8 if the CE server has it -->. SDK: `Microsoft.CrmSdk.CoreAssemblies` 9.0.x matching the server.
- Plugins are stateless and thread-safe: no mutable instance or static fields. Configuration comes from the step's unsecure/secure configuration.
- Get services from the `IServiceProvider`: `IPluginExecutionContext`, `IOrganizationServiceFactory` (use `context.UserId` unless the step needs SYSTEM), `ITracingService`.
- Trace what matters with `ITracingService`; it shows up in the plug-in trace log.
- Guard every entry point: check `MessageName`, `PrimaryEntityName`, `Stage` and `Depth` (avoid update loops).
- Prefer pre/post images and filtering attributes over extra `Retrieve` calls. Never register an Update step without filtering attributes.
- User-facing errors: throw `InvalidPluginExecutionException` with a clear message. Do not swallow exceptions.
- Keep sync steps fast (2-minute limit). No outbound HTTP calls from plugins.
- Step registration lives in the `CrmPluginRegistration` attributes. When you change message, stage, filtering attributes or images, update the attribute and the test.

## Web resources

- TypeScript, compiled by `npm run build`. Namespaced modules, no globals.
- Form scripts receive the execution context (`executionContext.getFormContext()`); `Xrm.Page` is deprecated.
- Data access through `Xrm.WebApi`. No direct DOM manipulation of CE forms (unsupported).
- New files need a mapping rule in `crmkit.json` (`webResources.files`) and a unique name with the publisher prefix.

## Solution XML

- Prefer changes in plugins and web resources. Edit unpacked XML only when asked, and only the components involved.
- Keep the publisher prefix. Never change existing GUIDs, schema names or option values.
- After editing XML run `crmkit pack`; SolutionPackager errors mean the XML is wrong.
- Solution changes reach the shared dev org only by a full import (`crmkit deploy-dev -IncludeSolution -Force`). Ask the developer first; it overwrites unexported changes of others.

## Pull requests

Describe: what changed, why (link the ticket), root cause for bugs (with trace log evidence), tests added, how it was verified in dev, and any risk to other components.
