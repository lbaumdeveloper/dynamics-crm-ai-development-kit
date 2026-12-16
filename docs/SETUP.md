# Setup guide

End-to-end setup of the sandboxed AI development environment for Dynamics 365 CE on-premises v9, in the order you need it. Details live in the component READMEs; this guide links to them instead of repeating them.

```
Hyper-V host
 └─ Developer VM (one per developer, Windows 11, not domain-joined)
     ├─ Claude Code (managed settings, gateway only)
     ├─ crmkit            build / test / pack / deploy-dev
     └─ crm-dev MCP       read-only dev org queries
          │
   isolated VLAN ── firewall ──┬─ egress proxy (FQDN allowlist) ── LLM gateway, Git, package mirrors
                               └─ CE dev org (direct, HTTPS only)
```

## 1. Decide and prepare

| Item | What you need |
|---|---|
| Hyper-V host | Windows Server or Windows Enterprise with Hyper-V; about 4 vCPU, 8 GB RAM, 130 GB disk per developer VM |
| Windows licensing | Windows 11 Enterprise for the VMs (KMS/GVLK or MAK) |
| LLM gateway | Endpoint that Claude Code reaches via `ANTHROPIC_BASE_URL`; per-developer tokens |
| Package mirrors | npm mirror and NuGet v3 mirror reachable from the VLAN (they proxy npmjs.org and nuget.org) |
| Git server | Your GitLab instance (repos and the spkl.onprem NuGet feed) |
| CE accounts | Per developer: one deploy account. Shared: one read-only account. See step 3 |

## 2. Network

1. Create an isolated vSwitch or VLAN for developer VMs.
2. Firewall in front of the VLAN, default deny outbound. Allow only:
   - the egress proxy (e.g. TCP 3128)
   - the CE dev org server, TCP 443, direct
   - DNS to your resolver
3. Egress proxy allowlist (FQDN):
   - LLM gateway host
   - Git server host (GitLab, also serves the spkl.onprem feed)
   - npm and NuGet mirror hosts
   Nothing else. No test or prod CE hosts.
4. A separate build switch for the image build that reaches the mirrors (and the internet only if `build_proxy_url` needs it).

The firewall is the control; the proxy settings inside the VM are convenience.

## 3. Prepare the CE dev org

1. Turn on plug-in trace logging: Settings > Administration > System Settings > Customization > *Enable logging to plug-in trace log* = **All** (or **Exception**). Without it `get_plugin_trace_logs` returns nothing.
2. Create one **deploy account per developer** (AD user). Registering plugins on-prem needs the **System Administrator** role in the dev org for sandbox-isolated plugins, or membership in **Deployment Administrators** for isolation *none* ([Microsoft docs](https://learn.microsoft.com/dynamics365/customerengagement/on-premises/developer/register-deploy-plugins?view=op-9-1)). Prefer sandbox isolation so nobody needs Deployment Administrators. Give these accounts no rights in test or prod.
3. Create one **read-only account** for the MCP server with a role that has read privileges only: customization entities (plugin steps, images, types, assemblies, entity metadata), Plug-in Trace Log, System Job, and the business entities `query_records` may read.

The agent runs as the same Windows user that holds these credentials, so it could read them. What limits the damage is that they only work against the dev org and that the VM can't reach anything else.

## 4. Build the golden image

Follow [devvm-image/README.md](../devvm-image/README.md#build). New variables since step 3: `crm_dev_url` (and optionally `crm_dev_api_version`, default `v9.0`) in `devvm.pkrvars.hcl`. Run the build from a full clone of this repository; it copies `crm-kit/` and `crm-dev-mcp/` into the VM.

## 5. Create developer VMs

Follow [Create a developer VM](../devvm-image/README.md#create-a-developer-vm). Attach each VM to the isolated VLAN from step 2.

## 6. Developer first login

Follow [Developer first login](../devvm-image/README.md#developer-first-login). `Initialize-DevUser.ps1` stores the gateway token, the deploy account (`CrmDev:deploy`) and the read-only account (`CrmDev:read`).

Check the result inside the VM:

```powershell
C:\Tools\vm\Test-DevImage.ps1        # as vmadmin
claude mcp list                      # as dev: shows only crm-dev, connected
```

## 7. Prepare the solution repository

Copy the files from [solution-template/](../solution-template/README.md) into the solution repo, fill in `crmkit.json` and the placeholders in `CLAUDE.md`, commit, then in the VM:

```powershell
crmkit changes
crmkit build
crmkit test
```

## 8. Daily workflow

- Start Claude Code in the repo (`claude`), on a feature branch.
- Bugs: ask it to use the `fix-bug` skill. It reads the trace log and step registrations through the crm-dev tools, writes a failing FakeXrmEasy test, fixes, runs `crmkit test` and `crmkit lint`, then asks you before `crmkit deploy-dev`.
- Features: `implement-feature` skill. Reviews: `review-change` skill.
- Push the branch and open a merge request. Test and prod are reached only through the pipeline.

## 9. CI/CD gate (GitLab)

The pipeline is [solution-template/.gitlab-ci.yml](../solution-template/.gitlab-ci.yml):

| Stage | Job | Runs on | What it does |
|---|---|---|---|
| verify | `lint` | MRs, `main` | `crmkit lint`: build with analyzer warnings as errors, ESLint |
| verify | `test` | MRs, `main` | `crmkit test`, JUnit report in the MR |
| package | `package` | MRs, `main` | Build and pack the solution zip (artifact) |
| deploy | `deploy_test` | `main` only, manual | Import the zip into the test org and publish |

### Runner

1. Create a Windows VM from the golden image (it has every build tool and crmkit) on a separate network segment, not the developer VLAN. It needs GitLab, the package mirrors and the test org, nothing else. Don't give it a gateway token, so Claude Code on it can't run.
2. Install GitLab Runner as a service with the **shell** executor and register two runners on it (or on two VMs):
   - tags `windows`, `crm`: runs lint, test and package for every branch
   - tags `windows`, `crm`, `deploy`, marked **protected**: runs `deploy_test`, only for protected branches
   Only the deploy runner needs a network path to the test org.

### Variables

In the solution project, Settings > CI/CD > Variables, environment scope `test`, protected and masked: `CRM_TEST_URL`, `CRM_USERNAME` (`DOMAIN\user`), `CRM_PASSWORD`. Use a test-org deploy account that is not any developer's account. Protected variables are only exposed on protected branches, so MR pipelines never see them.

### The human gate

- Protect `main`: no direct pushes, merge only through an MR. Require at least one approval (MR approval rules).
- `deploy_test` is a manual job on `main`. GitLab only lets users who may merge to `main` run it.
- On GitLab Premium or Ultimate you can also make `test` a protected environment with [deployment approvals](https://docs.gitlab.com/ci/environments/deployment_approvals/), so a named approver must sign off each deploy. Required MR approvals and protected environments are paid-tier features; on Free the gate is the protected branch plus the manual job.

### Not included: Power Apps solution checker

The checker can analyze on-prem solutions, but only as a Microsoft cloud service: it needs a Microsoft Entra tenant and app registration and uploads the solution to Azure ([Microsoft docs](https://learn.microsoft.com/power-platform/alm/checker-api/overview)). That conflicts with the no-internet setup, so the pipeline relies on Roslyn analyzers, ESLint and unit tests instead. If you accept the upload, it can be added as a separate job on a runner with access to the checker endpoint.

## Not verified yet

Everything here has been written and unit-tested outside your network; none of it has run against your servers. To test first:

- Packer build on your Hyper-V host (see the image README).
- NTLM from the non-domain-joined VM to the dev org (MCP server and crmkit).
- spkl.onprem's command line (`spkl.pluginArgs` in `crmkit.json`).
- Web resource upload and solution import through `CrmServiceClient` with `AuthType=AD`.
- The GitLab pipeline on a real Windows runner (the YAML parses; the jobs have not run).
