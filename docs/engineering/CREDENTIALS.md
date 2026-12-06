# Credential Registry

Never put secret values in this document.

| Credential | Purpose | Required stage | Status |
|---|---|---|---|
| Stitch access | Retrieve approved project and design assets | Design retrieval | CLI server configured/enabled; authenticated connection not verified |
| GROQ_API_KEY | AI inference | Only if the approved SRS and architecture require live Groq use | Configured locally in `.env` (gitignored; never commit or print) |
| SUPABASE_URL | Supabase connection | Only if approved architecture requires a project connection | Not requested; no current integration task |
| SUPABASE_ANON_KEY | Client/public project configuration if required | Integration stage | Not requested |
| SUPABASE_SERVICE_ROLE_KEY or equivalent | Privileged backend operations, only if required | Backend integration | Not requested |
| GitHub credentials | Push after approval | Publishing only | No push authorized |

Configure secrets through approved environment/secret-management mechanisms. Never paste them into source code or commit .env files.
