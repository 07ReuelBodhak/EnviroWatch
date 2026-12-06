---
name: simplicity-first
description: Apply before any EnviroWatch application implementation to minimize code, packages, abstractions, and scope while satisfying an approved project requirement.
---

# Simplicity First

Before implementation, also apply the project Ponytail skill to choose a minimal complete solution. Keep every approved requirement and safety check in scope; see skills/ponytail/SKILL.md.

Before implementation, answer in the task plan:
1. Which approved source requires this change: SRS baseline, user-approved decision, approved design, or accepted contract?
2. Can existing project code satisfy it?
3. Can the language standard library solve it?
4. Is a package actually necessary?
5. Can a smaller function or existing component solve it?
6. Is an abstraction being added before a real need exists?
7. Is this harder to maintain than a simpler option?
8. Is the scope approved?

Prefer KISS, YAGNI, small readable functions, explicit interfaces, separation of concerns, and genuine reuse. Avoid needless wrappers, patterns, microservices, configuration layers, helpers, state machinery, duplicate code, and out-of-scope features.

Keep lines, functions, and files readable. Break up long expressions and deeply nested logic when doing so improves clarity. Follow the repository formatter instead of inventing a rigid line-length rule. Avoid code golf and monolithic functions. Do not add an abstraction solely to shorten a file.

Record the simplest viable approach, reused behavior, package need, reason for the choice, and unavoidable complexity. Readability and maintainability matter more than line count.


