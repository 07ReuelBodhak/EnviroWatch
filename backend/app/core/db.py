"""Database connection pool management and readiness checks for EnviroWatch."""

import logging

import asyncpg

logger = logging.getLogger(__name__)


async def create_db_pool(database_url: str) -> asyncpg.Pool:
    """Create an asyncpg pool safe for Supabase Supavisor transaction pooling."""
    return await asyncpg.create_pool(
        dsn=database_url,
        min_size=0,
        max_size=5,
        timeout=5,
        command_timeout=10,
        statement_cache_size=0,
    )


async def check_db_connectivity(pool: asyncpg.Pool | None) -> bool:
    """Verify live database connectivity with SELECT 1 (pool creation alone is insufficient)."""
    if pool is None:
        return False
    try:
        async with pool.acquire(timeout=5) as conn:
            result = await conn.fetchval("SELECT 1")
            return result == 1
    except (OSError, asyncpg.PostgresError, TimeoutError) as exc:
        logger.warning("Database connectivity check failed: %s", type(exc).__name__)
        return False


async def close_db_pool(pool: asyncpg.Pool | None) -> None:
    """Close the asyncpg pool gracefully on shutdown."""
    if pool is not None:
        await pool.close()
