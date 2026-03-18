"""Secrets Manager client with module-level cache (60-second TTL).

Secrets are fetched at Lambda cold start and cached in module-level
variables. The cache expires after 60 seconds so that secret rotations
are picked up without requiring a cold start.
"""

import json
import os
import time
import boto3
from botocore.config import Config
from botocore.exceptions import ClientError

_RETRY_CONFIG = Config(
    retries={
        "max_attempts": 3,
        "mode": "standard",
    }
)

# Cache TTL in seconds
_CACHE_TTL = 60

# Module-level cache: {secret_name: {"value": ..., "expires_at": float}}
_cache: dict = {}

_secrets_client = None


def _get_client():
    """Return the module-level Secrets Manager client singleton."""
    global _secrets_client
    if _secrets_client is None:
        region = os.environ.get("AWS_REGION", "us-east-1")
        _secrets_client = boto3.client(
            "secretsmanager",
            region_name=region,
            config=_RETRY_CONFIG,
        )
    return _secrets_client


def get_secret(secret_name: str, force_refresh: bool = False) -> dict:
    """Fetch a secret from AWS Secrets Manager with a 60-second TTL cache.

    Secrets are expected to be stored as JSON strings. The returned value
    is the parsed dict.

    Args:
        secret_name: The name or ARN of the secret.
        force_refresh: If True, bypass the cache and fetch from Secrets Manager.

    Returns:
        Parsed secret dict.

    Raises:
        ClientError: If the secret cannot be retrieved.
        ValueError: If the secret value is not valid JSON.
    """
    now = time.time()
    cached = _cache.get(secret_name)

    if not force_refresh and cached and cached["expires_at"] > now:
        return cached["value"]

    client = _get_client()
    try:
        response = client.get_secret_value(SecretId=secret_name)
    except ClientError as exc:
        error_code = exc.response["Error"]["Code"]
        raise ClientError(
            exc.response,
            f"Failed to retrieve secret '{secret_name}': {error_code}",
        ) from exc

    secret_string = response.get("SecretString")
    if secret_string is None:
        raise ValueError(f"Secret '{secret_name}' has no SecretString value")

    try:
        value = json.loads(secret_string)
    except json.JSONDecodeError as exc:
        raise ValueError(
            f"Secret '{secret_name}' is not valid JSON: {exc}"
        ) from exc

    _cache[secret_name] = {
        "value": value,
        "expires_at": now + _CACHE_TTL,
    }
    return value


def get_graph_api_credentials() -> dict:
    """Return Microsoft Graph API credentials from Secrets Manager.

    Returns dict with keys: ``client_id``, ``client_secret``, ``tenant_id``.
    """
    return get_secret("graph-api-credentials")


def get_whatsapp_credentials() -> dict:
    """Return WhatsApp Business API credentials from Secrets Manager.

    Returns dict with keys: ``account_sid``, ``auth_token``.
    """
    return get_secret("whatsapp-credentials")


def get_payment_gateway_credentials() -> dict:
    """Return payment gateway credentials from Secrets Manager.

    Returns dict with keys: ``api_key``, ``webhook_secret``.
    """
    return get_secret("payment-gateway-credentials")


def invalidate_cache(secret_name: str | None = None) -> None:
    """Invalidate the secret cache.

    Args:
        secret_name: If provided, invalidate only this secret's cache entry.
                     If None, clear the entire cache.
    """
    if secret_name is None:
        _cache.clear()
    else:
        _cache.pop(secret_name, None)
