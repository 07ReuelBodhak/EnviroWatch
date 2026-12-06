# Credential Registry

Never put secret values in this document.

| Credential | Purpose | Required stage | Status |
|---|---|---|---|
| Stitch access | Retrieve approved project and design assets | Design retrieval | CLI server configured/enabled; authenticated connection not verified |
| GROQ_API_KEY | AI inference | Only if the approved SRS and architecture require live Groq use | Configured locally in `.env` (gitignored; never commit or print) |
| SUPABASE_URL | Supabase connection | Backend & Flutter integration | Configured locally in `.env` (gitignored; never commit or print) |
| SUPABASE_ANON_KEY | Client/public project configuration | Flutter Auth & client integration (`TASK-006`) | Configured locally in `.env` (`SUPABASE_PUBLISHABLE_KEY`, gitignored) |
| SUPABASE_SERVICE_ROLE_KEY or equivalent | Privileged backend operations (private Storage) | Backend integration (`TASK-005`) | Configured locally in `.env` (`SUPABASE_SECRET_KEY`, gitignored) |
| DATABASE_URL | PostgreSQL/PostGIS `asyncpg` connection & migrations | Live DB migrations / integration | Not yet provided |
| GitHub credentials | Push after approval | Publishing only | No push authorized |

Configure secrets through approved environment/secret-management mechanisms. Never paste them into source code or commit .env files.
