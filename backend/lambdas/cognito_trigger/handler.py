"""Cognito trigger Lambda handler.

Handles two trigger sources:
- PreTokenGeneration_Authentication: injects custom claims into the JWT
- Auth failure triggers (UserMigration_Authentication, etc.): increments
  failed_attempts counter; locks account after 5 failures.

Requirements: 21.5, 15.2
"""

import json
import logging
import os
from datetime import datetime, timezone

import boto3
from botocore.exceptions import ClientError

from utils.dynamodb import get_dynamodb_client, get_main_table

logger = logging.getLogger(__name__)
logger.setLevel(logging.INFO)

# Trigger source prefixes
_PRE_TOKEN_PREFIX = "PreTokenGeneration"
_AUTH_FAILURE_SOURCES = {
    "UserMigration_Authentication",
    "UserMigration_ForgotPassword",
}

MAX_FAILED_ATTEMPTS = 5


# ---------------------------------------------------------------------------
# Entry point
# ---------------------------------------------------------------------------

def handler(event: dict, context) -> dict:
    """Main Lambda entry point — routes by triggerSource."""
    trigger_source = event.get("triggerSource", "")
    logger.info("Cognito trigger: %s", trigger_source)

    if trigger_source.startswith(_PRE_TOKEN_PREFIX):
        return _handle_pre_token_generation(event)

    if trigger_source in _AUTH_FAILURE_SOURCES:
        return _handle_auth_failure(event)

    # Unknown trigger — return event unchanged
    return event


# ---------------------------------------------------------------------------
# Pre-token-generation: inject custom claims
# ---------------------------------------------------------------------------

def _handle_pre_token_generation(event: dict) -> dict:
    """Inject cognito:groups, profile_status, and zone_id into the JWT."""
    user_attributes = _get_user_attributes(event)
    username = event.get("userName", "")

    # Determine entity prefix for DynamoDB lookup
    groups = _extract_groups_from_event(event)
    profile_status = user_attributes.get("custom:profile_status", "")
    zone_id = user_attributes.get("custom:zone_id", "")

    # Attempt to enrich from DynamoDB (non-blocking — login must not fail)
    try:
        db_profile = _fetch_profile(username, groups)
        if db_profile:
            profile_status = profile_status or db_profile.get("profile_status", "")
            zone_id = zone_id or db_profile.get("zone_id", "")
    except Exception:  # noqa: BLE001
        logger.exception("DynamoDB lookup failed for user %s — continuing without enrichment", username)

    # Build claims override
    claims_to_add = {}
    if groups:
        claims_to_add["cognito:groups"] = groups
    if profile_status:
        claims_to_add["profile_status"] = profile_status
    if zone_id:
        claims_to_add["zone_id"] = zone_id

    event.setdefault("response", {})
    event["response"]["claimsAndScopeOverrideDetails"] = {
        "idTokenGeneration": {
            "claimsToAddOrOverride": claims_to_add,
        },
        "accessTokenGeneration": {
            "claimsToAddOrOverride": claims_to_add,
        },
    }
    return event


def _get_user_attributes(event: dict) -> dict:
    """Return user attributes as a flat dict from the Cognito event."""
    raw = event.get("request", {}).get("userAttributes", {})
    return raw if isinstance(raw, dict) else {}


def _extract_groups_from_event(event: dict) -> list:
    """Extract group memberships from the Cognito event."""
    groups_in_event = (
        event.get("request", {})
        .get("groupConfiguration", {})
        .get("groupsToOverride", [])
    )
    return groups_in_event if isinstance(groups_in_event, list) else []


def _fetch_profile(username: str, groups: list) -> dict | None:
    """Fetch the user's profile item from DynamoDB.

    Returns the item dict or None if not found / on error.
    """
    table_name = os.environ.get("DYNAMODB_TABLE", "delivery-platform")
    table = get_main_table()

    # Determine PK prefix from group membership
    if "drivers" in groups:
        pk = f"DRIVER#{username}"
    elif "service_providers" in groups:
        pk = f"SP#{username}"
    else:
        return None

    response = table.get_item(Key={"PK": pk, "SK": "PROFILE"})
    return response.get("Item")


# ---------------------------------------------------------------------------
# Auth failure: increment failed_attempts, lock after 5
# ---------------------------------------------------------------------------

def _handle_auth_failure(event: dict) -> dict:
    """Increment failed_attempts counter; lock account after MAX_FAILED_ATTEMPTS."""
    username = event.get("userName", "")
    user_attributes = _get_user_attributes(event)
    groups = _extract_groups_from_event(event)

    if not username:
        logger.warning("Auth failure event missing userName — skipping counter")
        return event

    # Determine PK
    if "drivers" in groups:
        pk = f"DRIVER#{username}"
    elif "service_providers" in groups:
        pk = f"SP#{username}"
    else:
        # Try both prefixes; use whichever exists
        pk = _resolve_pk(username)
        if not pk:
            logger.warning("Cannot resolve PK for user %s — skipping counter", username)
            return event

    try:
        new_count = _increment_failed_attempts(pk)
        logger.info("User %s failed_attempts=%d", username, new_count)

        if new_count >= MAX_FAILED_ATTEMPTS:
            _lock_account(username, user_attributes, new_count)
    except Exception:  # noqa: BLE001
        logger.exception("Failed to process auth failure for user %s", username)

    return event


def _resolve_pk(username: str) -> str | None:
    """Try DRIVER# then SP# prefix to find the user's profile PK."""
    table = get_main_table()
    for prefix in ("DRIVER", "SP"):
        pk = f"{prefix}#{username}"
        resp = table.get_item(Key={"PK": pk, "SK": "PROFILE"})
        if resp.get("Item"):
            return pk
    return None


def _increment_failed_attempts(pk: str) -> int:
    """Atomically increment failed_attempts on the profile item.

    Returns the new counter value.
    """
    table = get_main_table()
    response = table.update_item(
        Key={"PK": pk, "SK": "PROFILE"},
        UpdateExpression="SET failed_attempts = if_not_exists(failed_attempts, :zero) + :one",
        ExpressionAttributeValues={":zero": 0, ":one": 1},
        ReturnValues="UPDATED_NEW",
    )
    return int(response["Attributes"].get("failed_attempts", 1))


def _lock_account(username: str, user_attributes: dict, attempt_count: int) -> None:
    """Set Cognito user to FORCE_CHANGE_PASSWORD and emit account.locked event."""
    user_pool_id = os.environ.get("COGNITO_USER_POOL_ID", "")
    region = os.environ.get("AWS_REGION", "us-east-1")
    email = user_attributes.get("email", "")

    # Force password change (effectively locks the account)
    if user_pool_id:
        try:
            cognito_client = boto3.client("cognito-idp", region_name=region)
            cognito_client.admin_set_user_password(
                UserPoolId=user_pool_id,
                Username=username,
                Password=_generate_temp_password(),
                Permanent=False,
            )
            logger.info("Account locked for user %s (FORCE_CHANGE_PASSWORD)", username)
        except ClientError:
            logger.exception("Failed to set FORCE_CHANGE_PASSWORD for user %s", username)
    else:
        logger.warning("COGNITO_USER_POOL_ID not set — skipping account lock for %s", username)

    # Emit account.locked event to EventBridge
    _emit_account_locked_event(username, email)


def _generate_temp_password() -> str:
    """Generate a temporary password that satisfies Cognito complexity requirements."""
    import secrets
    import string
    alphabet = string.ascii_letters + string.digits + "!@#$%^&*()"
    # Ensure at least one of each required character class
    pwd = (
        secrets.choice(string.ascii_uppercase)
        + secrets.choice(string.ascii_lowercase)
        + secrets.choice(string.digits)
        + secrets.choice("!@#$%^&*()")
        + "".join(secrets.choice(alphabet) for _ in range(8))
    )
    return pwd


def _emit_account_locked_event(user_id: str, email: str) -> None:
    """Put an account.locked event onto the EventBridge custom bus."""
    bus_name = os.environ.get("EVENTBRIDGE_BUS_NAME", "delivery-platform-bus")
    region = os.environ.get("AWS_REGION", "us-east-1")

    detail = {
        "user_id": user_id,
        "email": email,
        "timestamp": datetime.now(timezone.utc).isoformat(),
    }

    try:
        eb_client = boto3.client("events", region_name=region)
        eb_client.put_events(
            Entries=[
                {
                    "Source": "delivery-platform",
                    "DetailType": "account.locked",
                    "Detail": json.dumps(detail),
                    "EventBusName": bus_name,
                }
            ]
        )
        logger.info("Emitted account.locked event for user %s", user_id)
    except ClientError:
        logger.exception("Failed to emit account.locked event for user %s", user_id)
