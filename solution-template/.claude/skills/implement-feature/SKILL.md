---
name: implement-feature
description: Implement a new CE feature (plugin step, web resource or small customization) test-first and deploy it to the dev org. Use when asked to build or add functionality to the CE solution.
---

# Implement a feature

1. **Clarify** the trigger (entity, message, stage, sync/async), the fields involved and the expected result. Ask one question if the request is ambiguous.
2. **Check the org**: `get_entity_metadata` and `get_option_set` for every field you will use, `list_plugin_steps` for existing steps on the same entity and message (ordering, conflicts).
3. **Plan** in a few lines: new or changed classes, step registration (stage, mode, rank, filtering attributes, images), web resources, solution changes. Wait for the developer if the plan includes solution XML changes.
4. **Tests first**: FakeXrmEasy tests for the main path and the edge cases (missing attributes, depth > 1, wrong entity).
5. **Implement**, with `CrmPluginRegistration` attributes for new steps and a `crmkit.json` mapping rule for new web resources.
6. `crmkit test` and `crmkit lint` must pass.
7. `crmkit changes`, then `crmkit deploy-dev` (developer approves).
8. Verify in dev with the developer, then commit and open a PR with what, why, tests and verification.
