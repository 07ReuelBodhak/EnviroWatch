# Project Governance

The primary Antigravity Project Orchestrator is the single task manager. No specialist may change the SRS, system architecture, or shared API/data contracts without an approved impact analysis.

The repository must not contain EnviroWatch product implementation until source requirements, approved design references, contracts, and a user-approved implementation plan are available. Keep bootstrap files separate from product feature code.

Each task must reference SRS IDs and pages, have one owner, narrow scope, explicit exclusions, dependencies, file ownership, contract references, acceptance criteria, tests, and evidence. Status progression: PLANNED, READY, IN_PROGRESS, SELF_TESTED, QA_REVIEW, HUMAN_REVIEW, CHANGES_REQUESTED, APPROVED, BLOCKED.

After every implementation task, run independent QA and stop for the user's approval. Reopen only affected tasks after requested changes.

After each verified task, update the task board and affected project records, then report changes, files, actual verification, limitations, and durable rule/skill updates. Add reusable guidance only when it is likely to recur and is not already covered. Wait for user approval before starting the next task.

Custom agent definitions must explicitly list least-privilege tools in frontmatter. Give implementation roles file read/edit/write and sandboxed command tools; keep review-only roles read-only except for commands needed to run checks. Skills and role descriptions do not grant tool access. Verify supported tool names against installed Antigravity documentation before adding them, and do not assume MCP access unless verified and provided by the parent session.


## Specialist delegation and parallel work

For EnviroWatch implementation, project-orchestrator is the primary agent. Implementation specialists are subagents and must not be launched as primary agents or edit product code independently. Before delegation, create an approved ticket with its contract, acceptance criteria, dependencies, and exclusive file ownership.

When a feature requires both Flutter UI and FastAPI changes, settle the API contract first and split work into non-overlapping frontend and backend tickets. If the tickets can proceed independently, launch flutter-frontend and fastapi-backend concurrently in separate invoke_subagent calls, then wait for both and integrate their outputs before independent QA. Do not parallelize tasks with unresolved interfaces, shared-file writes, or ordering dependencies; sequence those instead. Keep total concurrent workers within the project limit.

Implementation subagents must use the approved LOW effort. The installed interface's per-subagent effort control is not yet verified. Until it is verified, do not invoke implementation subagents through a path that could run them above LOW, and do not work around this by implementing directly. Report the blocker and request a supported dispatch path or user decision.

All implementation specialists must load both simplicity-first and ponytail. Preserve the complete approved scope and safety checks while removing only unnecessary complexity.

