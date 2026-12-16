---
name: review-change
description: Review a CE solution diff (plugins, web resources, solution XML) for correctness, platform rules and deployment risk. Use when asked to review a branch, PR or the current changes.
---

# Review a change

1. Get the diff: `git diff origin/main...HEAD` (or the branch or PR the developer names). Run `crmkit changes` to see which components it deploys.
2. Check every changed plugin against the plugin rules in CLAUDE.md:
   - stateless, no mutable static or instance fields
   - Depth/message/entity/stage guards, update loops
   - filtering attributes and images match what the code reads (verify with `list_plugin_steps` for existing steps)
   - correct service user (`context.UserId` vs SYSTEM)
   - exceptions: `InvalidPluginExecutionException` for users, nothing swallowed
   - performance: queries in loops, missing `ColumnSet` limits, sync steps doing heavy work
   - field names and types exist (`get_entity_metadata`, `get_option_set`)
3. Check web resources: execution context use, no `Xrm.Page`, `Xrm.WebApi` error handling, no unsupported DOM access, mapping rule in `crmkit.json` for new files.
4. Check solution XML: only intended components changed, no GUID or schema name changes, prefix kept, `crmkit pack` passes.
5. Check tests: each behavior change has a FakeXrmEasy test that would fail without it. Run `crmkit test` and `crmkit lint`.
6. Report findings as a list ordered by severity, each with file and line, why it matters and a concrete fix. Say explicitly when you found nothing serious. Do not change code unless asked.
