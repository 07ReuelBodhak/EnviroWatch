# Model and Effort Policy

Approved family: Gemini 4 Hydrogen only.

Use MEDIUM for orchestration, planning, requirements, contracts, design analysis, complex investigation, code review, QA evaluation, security review, and integration planning. Use LOW for implementation, routine fixes, code generation, and test writing.

HIGH, XHIGH, and MAX are prohibited. Do not auto-escalate. Break work down or ask for input.

The installed CLI is the only verified automatic dispatch mechanism so far. Use scripts/antigravity-dispatch.ps1; it maps each approved agent ID to the exact model ID and effort. Custom-agent frontmatter has no verified effort field. UI conversations must be set explicitly to the approved model/effort. Do not claim a platform-wide cap.
