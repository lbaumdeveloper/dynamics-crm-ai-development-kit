---
name: fix-bug
description: Fix a CE plugin or web resource bug using the dev org trace log, a failing FakeXrmEasy test, a dev deploy and a pull request. Use when asked to fix, investigate or reproduce an error in the CE solution.
---

# Fix a bug

Follow these steps in order. Report what you found after step 2 if the cause is unclear.

1. **Collect evidence from the dev org** (crm-dev MCP tools):
   - `get_plugin_trace_logs` with `onlyExceptions: true` and the entity, message or plugin type from the bug report. Widen `sinceMinutes` if nothing shows up.
   - `get_async_operations` with `status: failed` for async plugins and workflows.
   - `list_plugin_steps` for the entity and message, to see every step in the pipeline, its stage, rank, filtering attributes and images.
   - `get_entity_metadata` / `get_option_set` for the fields involved.
   If the trace log is empty, plug-in trace logging may be off in the dev org. Say so instead of guessing.

2. **Locate the cause** in the code. Quote the stack frame or trace line that points to it. Check whether another step on the same message (rank, stage) is involved.

3. **Write a failing test** with FakeXrmEasy that reproduces the bug: same message, stage, target attributes, images and depth as in the trace. Run `crmkit test` and confirm it fails for the right reason.

4. **Fix** with the smallest change. Keep the step registration attributes in sync.

5. **Verify locally**: `crmkit test` and `crmkit lint` must pass.

6. **Deploy to dev**: run `crmkit changes` and show the plan, then `crmkit deploy-dev`. The developer approves the deploy. Never add `-IncludeSolution`.

7. **Verify in dev**: ask the developer to repeat the action that failed (or reproduce it yourself only if it is read-only), then check `get_plugin_trace_logs` again, ideally by `correlationId`. Use `query_records` to check the resulting data.

8. **Commit and open a PR** on the feature branch. In the description: symptom, root cause with the trace evidence, the fix, the test, and the dev verification.
