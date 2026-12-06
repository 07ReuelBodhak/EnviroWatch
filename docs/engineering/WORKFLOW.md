# Antigravity Development Workflow

1. Discover repository state and project sources without overwriting user work. Treat the source SRS PDF as immutable; keep analysis in separate documents.
2. Treat the SRS as the evolving requirements baseline, supplemented by current user decisions, approved designs, accepted contracts, and verified technical constraints. Preserve traceability and surface conflicts.
3. Retrieve approved Stitch assets. Stop dependent requirements/design work if required sources or access are missing.
4. Analyze requirements and ambiguities. If anything needed is unclear, missing, conflicting, or unverifiable, ask the user and stop dependent work; do not hallucinate or choose silently.
5. Propose architecture, API/data/AI contracts, design tokens, dependencies, and task plan. Wait for user approval.
6. For each READY implementation task, the orchestrator invokes risk-reviewer at MEDIUM before coding. Review task-relevant failure modes, drawbacks, and boundary cases.
7. Present material findings with evidence, severity/likelihood, impact, the smallest mitigation, trade-offs, and acceptance criteria. Ask the user to approve or decline each material mitigation.
8. If approved, add the mitigation to the task. If declined, record the accepted risk and continue the original scope. Block if the original violates an approved requirement or carries critical security, data-loss, or safety risk.
9. For any UI task, the frontend agent uses stitch-ui-change-prompts: retrieve the approved screen, draft a consistency-focused prompt, and generate a separate candidate using verified Stitch MCP operations. Preserve the approved screen; stop if a safe variant is not supported. Present the candidate and wait for user design approval before Flutter implementation.
10. Start product work with project-orchestrator as the primary agent. It delegates each approved ticket to the assigned specialist through `invoke_subagent`; implementation specialists must not be launched as primary agents. Specialists load simplicity-first and relevant skills, ask before package/tool installation or credentials, implement only assigned scope, and supply exact self-test output.
10a. If an approved feature independently requires both Flutter UI and FastAPI changes, settle the shared API contract and exclusive file ownership first, then invoke `flutter-frontend` and `fastapi-backend` concurrently. Wait for both before integrating and running QA. Sequence dependent/shared-file work. Only use a native implementation-subagent path when approved LOW effort is explicitly available; otherwise report the blocker instead of making changes directly or using unverified effort.
11. Independent QA checks acceptance criteria, accepted risks, and relevant boundary/failure/load behavior where practical. Distinguish analysis from tests actually run.
12. Fix failures with the original specialist and rerun QA.
13. After QA passes, update task status and report what changed, files, actual results, limitations, blockers, and rule/skill changes. Never modify the source SRS PDF. Stop at HUMAN_REVIEW and wait for user approval before the next implementation task.
14. Reopen only impacted tasks after requested changes.
15. Before any push, invoke security-reviewer at MEDIUM with pre-push-security-review. Inspect the complete outgoing commit range, staged/unstaged/new files, secrets, private data, and security flaws. Block confirmed secrets or unresolved critical/high issues; repeat QA and security review after fixes. Present tools, evidence, limitations, branch, and remote; ask explicit permission. Never force-push.

Runtime model selection: use scripts/antigravity-dispatch.ps1 for CLI sessions. The installed Antigravity UI's ability to enforce a project-wide effort ceiling has not been verified.


