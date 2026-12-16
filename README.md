# Dynamics CRM AI development kit

Sandboxed AI development environment for Dynamics 365 CE on-premises (v9).

Start with the [setup guide](docs/SETUP.md).

| Folder | Contents |
|---|---|
| [devvm-image/](devvm-image/README.md) | Packer build of the per-developer Windows 11 Hyper-V VM with Claude Code and managed policy |
| [crm-kit/](crm-kit/README.md) | `crmkit` commands: build, test, lint, pack, deploy only changed components to dev |
| [crm-dev-mcp/](crm-dev-mcp/README.md) | Read-only MCP server for the dev org: plugin steps, trace log, system jobs, metadata |
| [solution-template/](solution-template/README.md) | `CLAUDE.md`, skills and `crmkit.json` to copy into a CE solution repo |
