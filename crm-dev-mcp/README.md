# crm-dev MCP server

Read-only MCP server (stdio) that lets the agent inspect the shared CE on-prem dev org through the v9 Web API with Windows authentication (NTLM/Negotiate). It only sends `GET` requests.

## Tools

| Tool | Reads | Notes |
|---|---|---|
| `list_plugin_steps` | `sdkmessageprocessingstep` + `sdkmessage`, `sdkmessagefilter`, `plugintype`, `sdkmessageprocessingstepimage` | Enabled custom steps by default; filter by entity, message, plugin type |
| `get_plugin_trace_logs` | `plugintracelog` | Newest first; filter by type, message, entity, correlation id, exceptions only. Long text truncated to 4,000 chars |
| `get_async_operations` | `asyncoperation` | Default: failed jobs of the last 24 h |
| `get_entity_metadata` | `EntityDefinitions` | Attributes with type, required level, max length, lookup targets |
| `get_option_set` | Attribute metadata | Choice, multi-select, status, state, two-option |
| `query_records` | Any entity via FetchXML | Row count capped (`CRM_DEV_MAX_ROWS`), DTDs rejected |

Records come back with formatted values merged in, e.g. `"stage": "40 (Post-operation)"`.

## Configuration

Environment variables, set in `managed-mcp.json` by the image build:

| Variable | Default | Meaning |
|---|---|---|
| `CRM_DEV_URL` | required | Org URL incl. org name, e.g. `https://crm-dev.corp.local/ContosoDev` |
| `CRM_DEV_API_VERSION` | `v9.0` | Web API version segment |
| `CRM_DEV_CREDENTIAL` | `CrmDev:read` | Windows Credential Manager target with the read-only account (`DOMAIN\user`). If missing, the process identity is used |
| `CRM_DEV_USE_PROXY` | `false` | The dev org is reached directly, not through the egress proxy |
| `CRM_DEV_MAX_ROWS` | `50` | Upper limit for every query |
| `CRM_DEV_TIMEOUT_SECONDS` | `60` | HTTP timeout |

The read-only account should have a security role with **read** privileges only (Customization entities, Plug-in Trace Log, System Job, and the business entities you want `query_records` to see). The server never writes, but the account is what actually guarantees that.

## Build and test

```powershell
dotnet test
dotnet publish src/CrmDevMcp -c Release -r win-x64 --self-contained false -o out
```

Tests cover query building, escaping, row caps, response shaping and a full stdio round trip against a fake Web API.

## Not verified against a real org

Written against the documented v9 entities and Web API, but not yet run against your server:
- NTLM from the non-domain-joined VM with an explicit `DOMAIN\user` credential.
- Filtering `sdkmessagefilter.primaryobjecttypecode` by logical name in FetchXML.
- IIS `maxQueryString` on the CE server: FetchXML is sent in the URL. Long `query_records` queries can hit the default 2,048-byte limit.
- Data returned by `query_records` goes to the LLM gateway. Keep personal data out of the dev org or restrict the read-only role.
