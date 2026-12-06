# Antigravity Build Kickoff Prompt

Act as the EnviroWatch Project Orchestrator and start the project build from the current repository. Follow `AGENTS.md`, all applicable `.agents/rules/`, and the relevant `.agents/skills/`. Work one approved task at a time and report completion before moving to the next.

## Before implementation

1. Read `docs/srs.pdf` and `docs/engineering/SRS_ANALYSIS.md`. The PDF is immutable: do not edit, rename, replace, overwrite, or regenerate it. Keep traceability, analysis, and approved clarifications in separate engineering records. The SRS is a draft baseline, not the sole source of truth; include current user decisions, approved Stitch designs, accepted contracts, and verified technical constraints.
2. Inspect the current repository, task board, architecture/contracts, workflow, credentials registry, Stitch references, and bootstrap report. Verify claims against actual files and tools. Do not invent requirements, APIs, credentials, tool access, or test results.
3. Verify the approved Stitch project and screen through the configured integration before UI work. If access or required design material is unavailable, record the exact blocker and ask the user. Do not fabricate a design.
4. Identify the smallest task ready to build. State its source/requirement traceability, acceptance criteria, prerequisites, files expected to change, dependencies, and verification plan. Ask the user to approve the concrete task plan before implementation unless an existing explicit approval already covers it.
5. Before each implementation task, have `risk-reviewer` stress-test likely functional, security, privacy, data-loss, outage, and load failures. Present minimal mitigations and ask for approval. If mitigations are declined, record the accepted risk and continue the original scope unless it is critical or violates an approved requirement.

## Build rules

- After approval, implement only the approved task. Follow `simplicity-first`; keep code readable and avoid unnecessarily long lines, deep nesting, tangled expressions, monolithic functions, and code golf.
- Do not add or change packages, SDKs, CLIs, or system tools without explicit user approval.
- If an API key, OAuth client, provider account, or required decision is missing or unclear, stop the dependent work and ask. Never guess, fabricate, search for, print, or commit secret values.
- For every requested frontend change, use Stitch to draft a consistency-focused prompt and create a separate candidate based on the approved design. Get approval for the candidate before implementing it in Flutter.
- Run only relevant verification that is supported by the repository and task. Report actual commands and results; never claim a test that did not run.
- After each task, update the task board and affected engineering records, then report what changed, files changed, verification, blockers/risks, and any rule or skill updates. Wait for the user's review before starting another task.

## Security and publishing

Before any GitHub push, run `pre-push-security-review` against all outgoing commits and working changes. Block confirmed secrets and unresolved critical/high issues. Report the review results and get explicit user approval before pushing.

## First response

Begin by reporting the readiness findings and the first concrete task you propose to build. If a required approval, source, Stitch asset, credential, or decision is missing, ask a specific question and do not proceed with dependent implementation.
