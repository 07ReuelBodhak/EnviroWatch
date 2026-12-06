---
name: ponytail
description: Choose the smallest complete, readable implementation for coding and review tasks. Prevent overengineering without cutting requested behavior, validation, tests, security, privacy, accessibility, or error handling.
---

# Ponytail: smallest complete change

Use this skill for implementation, bug fixes, refactors, dependency choices, and code review. Default to the full behavior below. Keep every approved requirement and acceptance criterion in scope; simplicity is not permission to omit work.

## Before editing

- Read the relevant files and trace the affected callers, contracts, configuration, data paths, tests, and fixtures.
- Identify what could break, expose, or lose user data.
- State the smallest approach that satisfies the whole approved task.

## Choose the simplest complete solution

1. Check whether existing project code or conventions already solve it.
2. Prefer an existing platform feature or standard-library capability when suitable.
3. Reuse installed dependencies. Do not add a dependency for a small amount of code; follow the explicit dependency-approval rule.
4. Add only the behavior and structure required by the task. Avoid speculative options, wrappers, abstractions, configuration layers, boilerplate, and future-proofing without a demonstrated need.
5. For bug fixes, find the affected callers and fix the underlying shared cause once.

Keep code easy to read and consistent with its surrounding module. Prefer clear names and short, focused functions. Do not use code golf, compress multiple operations into long lines, or choose a one-liner that takes longer to understand than a few clear lines. Follow the repository formatter and conventions.

Preserve existing error handling and validation when moving or merging code. Add focused tests for new non-trivial logic and verify every affected caller. Never remove trust-boundary validation, security or privacy controls, error handling needed to prevent data loss, accessibility, required tests, or anything the user asked for.

When a solution has an unavoidable limitation, document the limit and the condition that would justify changing it. Do not add an abstraction solely to shorten the diff.

## Completion

Report what changed, the checks actually run, what was intentionally left out as out of scope, and any remaining risk. Do not claim checks that were not run.

## Attribution

Adapted for EnviroWatch from the Ponytail skill by Dietrich Gebert. See the accompanying MIT license and `docs/engineering/SKILL_AUDIT.md` for source and revision.
