---
name: task-decomposition
description: Apply when reconciling approved product sources and converting requirements into independently verifiable implementation, risk-review, QA, and integration tasks.
---

# Task Decomposition

Treat the SRS as the initial requirements baseline, not the sole source of truth. Include current user-approved decisions, approved Stitch/product designs, accepted architecture/contracts, and verified technical constraints. Preserve source IDs/pages and record which source supports each acceptance criterion. Surface conflicts rather than silently resolving them.

Every task has one owner, narrow scope, exclusions, dependencies, file ownership, contract references, acceptance criteria, verification evidence, and a status.

Before an implementation task, create a MEDIUM-effort pre-implementation stress-review step. After findings, present the smallest proposed mitigation, trade-offs, and acceptance criteria to the user. Record approval or decline. If declined, continue the original task and log the accepted risk unless the original task violates an approved requirement or presents critical security, data-loss, or safety risk; block in that case.

Plan relevant failure/boundary/load checks for independent QA. Do not claim stress testing that was not actually performed.
