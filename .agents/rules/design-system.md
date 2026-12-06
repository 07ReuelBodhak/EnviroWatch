# Design System

The approved Stitch screen is the visual baseline. Extract actual tokens, geometry, typography, imagery, icons, and interaction patterns from retrieved references; do not guess them.

For every requested UI change, first use the Stitch UI-change prompt skill to ground a precise prompt in the approved design and produce a separate candidate through verified MCP tools. Do not overwrite the approved baseline unless the user explicitly asks for that operation. Stop if Stitch access or safe variant creation is unavailable. Get user approval of the candidate before Flutter implementation.

Support light and dark themes while preserving component geometry and hierarchy. Use shared tokens and reusable widgets; do not change approved visual elements beyond the requested and approved delta.
