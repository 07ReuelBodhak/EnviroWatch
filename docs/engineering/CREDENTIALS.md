# Credential Registry

Never put secret values in this document.

| Credential | Purpose | Required stage | Status |
|---|---|---|---|
| Stitch access | Retrieve approved project and design assets | Design retrieval | CLI server configured/enabled; authenticated connection not verified |
| GROQ_API_KEY | AI inference | Only if the approved SRS and architecture require live Groq use | Configured locally in `.env` (gitignored; never commit or print) |
| SUPABASE_URL | Supabase connection | Backend & Flutter integration | Configured locally in `.env` (gitignored; never commit or print) |
| SUPABASE_PUBLISHABLE_KEY | Client/public project configuration | Flutter Auth & client integration (`TASK-006`) | Configured locally in `.env` (gitignored; never commit) |
| SUPABASE_SECRET_KEY | Privileged backend operations (private Storage) | Backend integration (`TASK-005`) | Configured locally in `.env` (gitignored; never commit) |
| DATABASE_URL | PostgreSQL/PostGIS `asyncpg` connection & migrations | Live DB migrations / integration | Not yet provided |
| GitHub credentials | Push after approval | Publishing only | No push authorized |

Configure secrets through approved environment/secret-management mechanisms. Never paste them into source code or commit .env files.
