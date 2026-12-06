---
name: pre-push-security-review
description: Apply before publishing any commit or branch to GitHub to inspect the complete outgoing change set for secrets and security vulnerabilities.
---

# Pre-Push Security Review

Run this skill only after the change is QA-reviewed and before asking for permission to push. The security reviewer performs a read-oriented review at Gemini 4 Hydrogen MEDIUM.

1. Establish the exact remote, destination branch, and outgoing commit range. Inspect the complete outgoing commit range and working tree: staged and unstaged changes, new files, and every outgoing commit, not only the latest diff.
2. Check for secrets and private data: API keys, OAuth client secrets, bearer tokens, passwords, private keys/certificates, .env files, auth headers, debug dumps, logs, screenshots, and private test data. Inspect config, fixtures, generated artifacts, and commit history in the outgoing range.
3. Use existing secret scanners or security tooling if available. Never install a scanner or other dependency without approval. Avoid printing secret values; report file/line and a redacted token shape only.
4. Review changed code/config for authorization bypass, insecure defaults, unsafe upload/path handling, injection, SSRF, weak cryptography, sensitive-data exposure, unsafe logging, database RLS gaps, and newly introduced dependency risks, as applicable.
5. Report checks performed, exact commands/tools, examined commit range, findings with severity/evidence/file references, limitations, and disposition.

Block publication if a confirmed secret or private credential is included, or a confirmed critical/high security issue remains unresolved. Do not remove credentials or rewrite published history without authorization; if a credential was exposed, tell the user to rotate/revoke it. Route code fixes to the owning specialist, then repeat QA and this review.

If no scanner is installed, perform a careful manual review and state that no automated secret scan ran. Never claim that a repository is guaranteed secret-free or vulnerability-free. Medium/low findings and review limitations must be shown to the user for explicit release approval.

After the review, present the destination, outgoing commits/files, tests, scan/review evidence, findings, and limitations. Push only after explicit user approval.

