from __future__ import annotations

import os
import threading
from contextlib import contextmanager
from typing import Any, Iterator


_POOL_LOCK = threading.Lock()
_POOLS: dict[str, Any] = {}


class DatabasePoolBusy(OSError):
    """Raised when database work cannot be queued within the bounded pool."""


def _pool_size() -> int:
    try:
        configured = int(os.environ.get("LUMA_DATABASE_POOL_SIZE", "12"))
    except ValueError:
        configured = 12
    return max(2, min(configured, 32))


def _pool_for(database_url: str) -> Any:
    from psycopg_pool import ConnectionPool

    with _POOL_LOCK:
        pool = _POOLS.get(database_url)
        if pool is None:
            size = _pool_size()
            pool = ConnectionPool(
                conninfo=database_url,
                min_size=1,
                max_size=size,
                max_waiting=size * 8,
                timeout=5,
                kwargs={"connect_timeout": 5},
                open=False,
            )
            pool.open(wait=False)
            _POOLS[database_url] = pool
        return pool


@contextmanager
def database_connection(database_url: str) -> Iterator[Any]:
    """Reuse a bounded PostgreSQL pool, with direct-connect fallback locally."""
    try:
        from psycopg_pool import PoolClosed, PoolTimeout, TooManyRequests
    except ImportError:
        import psycopg

        with psycopg.connect(database_url, connect_timeout=5) as connection:
            yield connection
        return

    pool = _pool_for(database_url)
    try:
        with pool.connection(timeout=5) as connection:
            yield connection
    except (PoolClosed, PoolTimeout, TooManyRequests) as error:
        raise DatabasePoolBusy("The database is busy. Try again shortly.") from error
