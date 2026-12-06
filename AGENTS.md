# EnviroWatch Antigravity Project Instructions

This repository's reusable engineering team runs in Google Antigravity. Codex may build and maintain this infrastructure, but this bootstrap must not implement EnviroWatch product features.

## Authority and prerequisites
Load and follow the clarification-and-no-guessing rule. The source SRS PDF is immutable: never edit, rename, replace, or overwrite it. Put analysis in separate docs.
- The primary Antigravity Project Orchestrator is the single accountable project manager.
- Treat docs/srs.pdf as the initial requirements baseline, not the sole source of truth. Combine it with current user-approved decisions, approved Stitch/product designs, and accepted architecture/contracts. Preserve SRS traceability. If it is missing or sources conflict, record the gap and ask before resolving material ambiguity.
- Retrieve the approved Stitch project and screen before design planning or UI work. Do not invent a replacement design.
- No product feature implementation until SRS analysis, Stitch retrieval, shared architecture/contracts, skills review, and an implementation plan are ready and the user approves the plan.
- After each task, update the task board and affected project records, then report changes, files, actual verification, risks, and rule/skill updates. Capture reusable lessons in the smallest relevant Antigravity rule/skill without duplicating instructions. Wait for user review before starting the next task. The user owns architectural decisions and task approval. Before each implementation task, stress-review likely flaws and propose minimal mitigations for approval. If approved, add them to the task; if declined, record the accepted risk and continue the original scope unless it is critical or violates an approved requirement. Stop after every QA-passed task for human review.

## Model and effort
The only approved model family is Gemini 4 Hydrogen. Use MEDIUM for orchestration, planning, design/contract analysis, review, QA, and security. Use LOW for implementation and test writing. Never choose HIGH, XHIGH, or MAX. Do not set reasoning effort in custom-agent frontmatter unless official Antigravity documentation for the installed version supports it. Dispatch sessions through scripts/antigravity-dispatch.ps1, which pairs each agent ID with its approved effort and model ID. Use project-orchestrator as the primary agent for product work; do not launch implementation specialists as primary sessions. The orchestrator must use invoke_subagent for specialist work. For independent tasks requiring both Flutter and FastAPI, it must launch both specialists concurrently after their shared API contract and file ownership are fixed. Implementation subagents may run only when the invocation path explicitly verifies approved LOW effort; this per-subagent control is not yet verified locally. If unavailable, stop and report the blocker rather than implementing directly or using an unverified effort. If using the Antigravity UI directly, select the approved model and effort explicitly before starting work. The CLI wrapper is a controlled launch path, not a platform-wide permission boundary.

## Shared engineering rules
- Load the relevant workspace skill before work; every implementation agent must follow both simplicity-first and ponytail. Keep code readable: avoid unnecessarily long lines, tangled expressions, deep nesting, monolithic functions, and code golf.
- Every custom agent must explicitly declare its least-privilege tools frontmatter. Coding agents need file read/edit/write and sandboxed command tools; review-only agents must not receive file-edit tools. Verify tool names against the installed Antigravity version before adding them. Skills and role text do not grant tools. Grant MCP tools only when the parent session has verified and explicitly provided the needed server access.
- Do not add a library, SDK, CLI, or system tool without the user's explicit approval. Prefer existing dependencies and standard libraries.
- Never install Python packages globally. After approval, use an existing or approved project virtual environment.
- Stop and ask for missing credentials. Never invent, search for, print, or commit secrets.
- FastAPI owns business API contracts; database migrations belong to the database specialist; AI workflows stay separate from HTTP routes.
- Use deterministic algorithms for geographical clustering and risk rules. Validate all model output. Never represent image classification as confirmed diagnosis.
- Independent QA is required after every implementation task. Tests must actually run before reporting their result.
- Before any GitHub push, the security reviewer must run pre-push-security-review over the complete outgoing commits and working changes. Block confirmed secrets and unresolved critical/high issues. Never push without review evidence and explicit user approval.

## Specialist coordination
Before implementation, use risk-reviewer at MEDIUM; after implementation, QA verifies relevant boundaries and failure cases. Start product work with project-orchestrator and invoke specialists from .agents/agents/ as subagents. For independent frontend/backend scope, invoke both in parallel after contract and file ownership are agreed. The orchestrator creates and assigns tickets, resolves dependencies, integrates work, invokes QA, and presents results for human approval. Keep concurrent work at three or fewer where supported. Do not delegate overlapping file ownership. A subagent instruction is not a security sandbox; enforce actual permissions in the parent Antigravity session.

## Bootstrap status
See .agents/rules/clarification-and-no-guessing.md, .agents/rules/task-completion-reporting.md, docs/engineering/TASK_BOARD.md, docs/engineering/ANTIGRAVITY_RUNTIME.md, docs/engineering/CREDENTIALS.md, and docs/engineering/STITCH_ASSETS.md for verified state and blockers. Do not infer requirements from these status documents.










