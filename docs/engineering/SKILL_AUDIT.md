# Skill Audit

## Project-native skills created

Most skills under .agents/skills/ are original project instructions derived from the user's bootstrap requirements. Ponytail is an attributed, project-local adaptation; no third-party runtime plugin or executable code was installed.

## Upstream sources to evaluate before product implementation

| Repository | Relevant candidates | Status | License/version |
|---|---|---|---|
| https://github.com/google-labs-code/stitch-skills | design-system extraction, Stitch retrieval, design-to-code | Pending full README/skill/license review against connected MCP version |
| https://github.com/anthropics/skills | skills/frontend-design | Pending full SKILL.md review and Flutter adaptation; per-skill LICENSE.txt should be preserved if reused |
| https://github.com/obra/superpowers | writing-plans, test-driven-development, systematic-debugging, verification-before-completion, requesting-code-review, subagent-driven-development, using-git-worktrees | Pending README/skill/license and Antigravity compatibility review |

No package or skill installer was run. Do not install or copy third-party skills without review and explicit user approval. Record exact commit, author, license, adaptation, dependencies, and security considerations before reuse.
## Reviewed and adopted: Ponytail

- **Upstream:** [DietrichGebert/ponytail](https://github.com/DietrichGebert/ponytail), skill `skills/ponytail/SKILL.md`; author Dietrich Gebert.
- **Revision reviewed:** `ebd8654c2c627f721eb8f9c0d1bd4090a29f9e10` (`main`, checked 2026-12-06; upstream identifies the release line as Ponytail 5.3).
- **License:** MIT. The required copyright/license notice is included in `.agents/skills/ponytail/LICENSE`.
- **Compatibility:** Upstream documents an Antigravity CLI plugin path and also allows copying the single skill for other agents. EnviroWatch uses a project-local adapted `SKILL.md`, which Antigravity discovers under `.agents/skills/`.
- **Adaptation:** Focuses on the smallest complete readable change, tracing callers, reusing existing code, avoiding speculative abstractions/dependencies, and retaining safety checks. It explicitly rejects code golf and scope reduction. It complements `simplicity-first` rather than replacing requirements traceability or dependency approval.
- **Security/dependencies:** Only Markdown instructions and a license file were added. No plugin, lifecycle hook, executable script, network tool, or package was installed. The skill has no runtime dependency.
- **Evidence limits:** Upstream benchmark figures are author-reported Claude Code results, not a guarantee of code reduction or quality in Antigravity. EnviroWatch has not run a comparative benchmark.

