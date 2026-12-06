# Project Sources and Change Control

The SRS is the initial product-requirements baseline, not the only source of truth.

Apply sources by domain; do not flatten them into one document that blindly overrides all others. A current explicit user instruction or approval can add/change product intent. Use these sources together:
1. Current explicit user directions and decisions the user has approved. These govern requested changes and can amend earlier baselines.
2. SRS requirements as the initial baseline; preserve their IDs and page traceability unless the user approves a change.
3. Approved Stitch designs govern visual intent; other user-approved product/design decisions supplement the SRS.
4. Approved architecture, API/data/AI contracts, and recorded decisions, which add detail and may supersede earlier project choices only through documented approval.
5. Official technical documentation and observed environment/tool behavior as evidence of feasibility and constraints, not as authority to invent product requirements.

When sources conflict, a requirement is missing, or new improvements are needed, identify the conflicting sources and impacts. Do not silently resolve material conflicts, delete an SRS requirement, or treat technical preference as product requirement. Propose an update to the appropriate authoritative project record and record the user's decision in DECISIONS.md; update SRS_ANALYSIS.md and traceability as needed.

