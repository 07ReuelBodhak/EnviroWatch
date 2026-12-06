---
name: stitch-ui-change-prompts
description: Apply to every requested EnviroWatch UI change to draft a Stitch prompt grounded in the approved screen and design system, generate a separate candidate, and preserve visual consistency.
---

# Stitch UI Change Prompts

Use this for any requested new or changed screen before Flutter implementation.

1. Verify Stitch MCP connectivity and inspect the actual available tools and schemas. Use only the operations exposed by the connected version.
2. Retrieve the current approved screen and design references. If they are unavailable, stop and request access; do not invent the visual baseline.
3. Translate the user's requested change into a concise prompt tied to the exact screen/project. Name what must change and what must stay consistent: layout hierarchy, component geometry, spacing, typography, colors/tokens, icon style, navigation, states, and light/dark theme behavior. Include only relevant accessibility and device constraints.
4. Keep the feature within approved requirements and contracts. Do not ask Stitch to add unrequested features, alter API/data semantics, or redesign unrelated components.
5. Generate a separate candidate screen or variant. Never overwrite the approved baseline without explicit user authorization. If the connected MCP cannot create a safe candidate or would modify the approved screen in place, stop and ask before invoking that operation.
6. Retrieve the generated screenshot, HTML, metadata, and assets using supported tools. Compare the candidate to the approved reference and report the exact requested differences and any unintended drift.
7. Present the candidate and the prompt summary for user design approval before implementing it in Flutter. If declined, revise the Stitch candidate from the feedback; do not implement the rejected design.
8. After approval, implement the accepted design in Flutter using shared tokens/components and verify light/dark consistency. Keep original source assets and candidate/approved revision metadata.

Prompt checklist:
- Existing project/screen and approved reference.
- User-requested delta.
- Visual elements to preserve.
- Required states and themes, when applicable.
- Explicit exclusions and no-unrequested-feature instruction.
- Output needed from Stitch, using only the actual connected tool schema.
