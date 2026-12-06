# Antigravity Runtime Verification

Last checked: 2026-12-06, local Windows workstation.

## Verified from installed CLI

- CLI: agy 1.5.25 at C:/Users/HP/AppData/Local/agy/bin/agy.exe (checked during tool-access audit on 2026-12-06).
- agy --help exposes --agent, --model, --effort, and -p/--print.
- Effort options shown: low, medium, high, xhigh, max. This project permits only low and medium.
- agy models returned: gemini-4-hydrogen-low, gemini-4-hydrogen-medium, gemini-4-hydrogen-high, gemini-4-hydrogen-xhigh.
- The model IDs used by the dispatcher are the exact CLI-returned LOW and MEDIUM IDs.
- agy mcp list reported a global Stitch entry as enabled.
- No product task was dispatched during initial bootstrap discovery.

## Pending verification

- Eight project agent definitions exist. `agy agents` currently lists the orchestrator and review agents as primary choices; four implementation specialists are configured as subagent-only.
- Dispatcher syntax, invalid-agent rejection, and all eight agent-to-model/effort previews were checked without launching a model session. Use scripts/antigravity-dispatch.ps1 -AgentId <listed-id> -Prompt <task>; add -Preview to inspect the fixed selection without dispatch.
- A live model dispatch and orchestration dry run were not run because the platform-wide effort restriction is not verifiable; the supplied correction says to stop at this limitation.
- Native invoke_subagent does not document explicit LOW/MEDIUM effort selection in the installed version documentation. Implementation must use the verified CLI dispatch path. The Antigravity CLI help confirms flags, but it does not prove that UI sessions enforce a project-wide effort ceiling. Direct UI sessions can select other listed effort levels unless Antigravity provides an additional verified policy control.
- This Codex session does not expose Stitch MCP tools. Global configuration enabled does not prove authenticated connectivity or asset retrieval.

## Effort policy

| Work | Required effort | Verified model ID |
|---|---|---|
| Orchestration, planning, contracts, QA, security | MEDIUM | gemini-4-hydrogen-medium |
| Pre-implementation risk review | MEDIUM | gemini-4-hydrogen-medium |
| Product implementation and test writing | LOW | gemini-4-hydrogen-low |

Do not set effort in custom-agent frontmatter. The installed CLI/docs have not established such a field. The dispatch script pins one model/effort per agent. It does not technically prevent manually started UI sessions from using a prohibited effort. Do not claim full enforcement until this limitation is resolved.


## Official references checked

- Customization discovery: https://antigravity.google/docs/customization-discovery/
- Custom subagents and supported frontmatter: https://antigravity.google/docs/subagents/
- CLI effort control and headless overrides: https://antigravity.google/docs/cli/commands/effort/
- CLI settings and MCP configuration locations: https://antigravity.google/docs/cli-settings/
- Model IDs: use agy models from the installed account; documentation: https://antigravity.google/docs/models/
## Agent tool access audit

- All eight project agents originally omitted the custom-agent `tools` frontmatter field. Antigravity documents the default as an empty allowlist for custom subagents; role text by itself does not grant filesystem or command tools.
- Added documented `read_file`, `edit_file`, `write_file`, `run_command`, and `send_message` tools only where required by each role. Risk reviewer remains read-only; QA and security can read and run checks but cannot edit files.
- Agents that can run commands explicitly use `commandExecutionPolicy: sandbox`. Parent/session permissions still apply; frontmatter does not override workspace boundaries or user approvals.
- A live task dispatch after this change has not been run. Treat effective tool availability as configured but not end-to-end verified. Stitch MCP access must be passed/available to frontend work through a verified parent invocation; it was not added by guessing MCP server schema.


## Why specialist sessions edited directly

The CLI dispatcher accepts `--agent <id>` and had been used with `fastapi-backend`, which selected that custom agent as the primary session (`mainAgent: true`). Primary agents do not automatically invoke sibling specialists. In addition, project-orchestrator did not have `invoke_subagent` in its tool allowlist, and AGENTS.md prohibited implementation subagents until child LOW-effort selection was verified. These settings together caused direct specialist execution instead of orchestration.

The implementation specialists are now marked subagent-only, the dispatcher rejects direct primary launches for implementation agents, and project-orchestrator has the documented `invoke_subagent` tool. A parallel Flutter/FastAPI rule is recorded in project-governance.md. The child-effort limitation remains: parallel implementation cannot proceed through native subagents until LOW effort is explicitly verifiable. Native invocation has not been tested in a live task.
