# Verification, Security, and Release

Implementation owners provide actual self-test commands and output. Independent QA verifies the ticket and reports evidence. Never hide failures or report tests that were not run.

Before any GitHub push, the security-reviewer must load and follow skills/pre-push-security-review at MEDIUM. Review the complete outgoing commit range and all staged, unstaged, and new content for secrets, private data, and security flaws. Use only existing scanners; never install one without approval. Do not print secret values.

Block publication for a confirmed secret or unresolved critical/high security issue. Route fixes to the owner and repeat QA and security review. State scanner/tool limitations; manual review is not a guarantee that no secrets or vulnerabilities exist.

Do not stage unrelated files. Keep secrets, local virtual environments, temporary downloads, and private test data out of Git. Do not commit or push on behalf of a specialist.

After all relevant tasks are approved, present the exact remote, destination branch, outgoing commits/files, tests, security findings, and review limitations. Push only after explicit user approval. Never force-push or push to main without specific authorization.
