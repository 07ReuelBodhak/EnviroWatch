---
name: pre-implementation-stress-review
description: Apply before implementing each EnviroWatch task to challenge assumptions, expose failure modes, and propose minimal mitigations for user approval.
---

# Pre-Implementation Stress Review

Review the approved task, source requirements, design, contracts, and current implementation context before coding. Do not invent requirements or silently expand scope.

Check only relevant risks, including:
- invalid, missing, duplicated, oversized, or adversarial inputs;
- network, service, model, database, GPS, and permission failures;
- authorization, privacy, sensitive data, and upload safety;
- boundary conditions, concurrency, timeouts, retries, and performance;
- migration compatibility, data loss, and rollback;
- accessibility, theme consistency, and error/loading states;
- dependency, maintenance, observability, and operational cost.

For every material finding, report evidence/context, likelihood, severity, impact, smallest reasonable mitigation, acceptance criteria, cost/trade-offs, and whether it changes scope/contracts/dependencies. Separate confirmed defects from plausible risks.

Present proposed mitigations to the user before implementing them. If approved, add the mitigation to the task and acceptance criteria. If declined, document the accepted risk and continue the original task, unless the original task would violate an approved requirement or proceed with critical security, data-loss, or safety risk; in that case block and explain why.

If review finds no material issue, state that and proceed with the approved task. After implementation, independent QA should run relevant boundary/failure/load checks where practical and verify accepted mitigations. Do not claim load or stress testing unless it was actually performed.
