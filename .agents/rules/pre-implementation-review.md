# Pre-Implementation Review and Approval

Before each implementation task, the orchestrator assigns a MEDIUM-effort pre-implementation stress review. The reviewer challenges assumptions and searches for task-relevant failure modes, drawbacks, and defects before code is written.

For each material finding, present evidence, severity/likelihood, impact, the smallest proposed mitigation, cost/trade-offs, and acceptance criteria. Ask the user to approve or decline each proposed mitigation before adding it to task scope.

If approved, update the task and implement the mitigation. If declined, record the accepted risk and continue with the original task. If the original task would violate an approved requirement or carries critical security, data-loss, or safety risk, block instead of proceeding knowingly.

After implementation, independent QA checks the findings and runs relevant boundary/failure/load tests where practical. Do not label analysis as executed stress testing; report only tests actually run.
