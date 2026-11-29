"""Canonical managed-dataset resource identity.

Dataset IDs are server-created UUIDs.  This module is deliberately small so
routes, services, and clients share one boundary rule without introducing a
schema or storage dependency.
"""

from __future__ import annotations

from uuid import UUID


class InvalidResourceId(ValueError):
    """Raised when a client supplies an ID that cannot be a managed resource."""


def canonical_resource_id(value: str, *, field: str = "dataset ID") -> str:
    """Return the normalized UUID or reject a forged/malformed resource ID."""

    candidate = str(value or "").strip()
    try:
        return str(UUID(candidate))
    except (AttributeError, ValueError, TypeError) as exc:
        raise InvalidResourceId(f"Invalid {field}.") from exc
