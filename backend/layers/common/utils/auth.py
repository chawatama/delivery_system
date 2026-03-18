"""JWT claim extractor from API Gateway proxy events.

Cognito JWT claims are injected into the event by the API Gateway
Cognito authorizer under `requestContext.authorizer.claims`.
"""

from typing import Any

# Cognito groups defined in the platform
GROUPS = frozenset({"drivers", "service_providers", "admins"})


def extract_claims(event: dict) -> dict:
    """Extract Cognito JWT claims from an API Gateway proxy event.

    Args:
        event: API Gateway Lambda proxy integration event.

    Returns:
        Dict of claims. Empty dict if no claims are present.
    """
    try:
        return event["requestContext"]["authorizer"]["claims"] or {}
    except (KeyError, TypeError):
        return {}


def get_sub(event: dict) -> str | None:
    """Return the Cognito `sub` (user ID) from the event claims."""
    return extract_claims(event).get("sub")


def get_groups(event: dict) -> list[str]:
    """Return the list of Cognito groups the caller belongs to.

    Cognito may deliver the ``cognito:groups`` claim as a comma-separated
    or space-separated string depending on the token generation trigger.
    Both formats are handled.
    """
    claims = extract_claims(event)
    raw = claims.get("cognito:groups", "")
    if not raw:
        return []
    # Prefer comma-separated; fall back to whitespace-separated
    if "," in raw:
        return [g.strip() for g in raw.split(",") if g.strip()]
    return [g.strip() for g in raw.split() if g.strip()]


def get_profile_status(event: dict) -> str | None:
    """Return the custom `profile_status` Cognito attribute."""
    return extract_claims(event).get("custom:profile_status")


def get_zone_id(event: dict) -> str | None:
    """Return the custom `zone_id` Cognito attribute."""
    return extract_claims(event).get("custom:zone_id")


def require_group(event: dict, group: str) -> bool:
    """Return True if the caller belongs to the specified group."""
    return group in get_groups(event)


def require_any_group(event: dict, *groups: str) -> bool:
    """Return True if the caller belongs to at least one of the given groups."""
    caller_groups = set(get_groups(event))
    return bool(caller_groups.intersection(groups))


def get_claim(event: dict, claim_name: str) -> Any:
    """Generic claim accessor.

    Args:
        event: API Gateway proxy event.
        claim_name: Exact claim key (e.g. ``"email"``, ``"custom:zone_id"``).

    Returns:
        Claim value or ``None`` if absent.
    """
    return extract_claims(event).get(claim_name)
