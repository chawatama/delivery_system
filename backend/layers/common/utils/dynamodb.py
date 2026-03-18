"""DynamoDB client singleton with retry logic.

Uses a module-level singleton so the boto3 client is reused across
Lambda invocations within the same execution environment (warm starts).
"""

import os
import boto3
from botocore.config import Config

# Retry configuration: standard mode with up to 3 retries and exponential backoff.
# Requirement 19.4: retry up to 3 times with exponential backoff on transient errors.
_RETRY_CONFIG = Config(
    retries={
        "max_attempts": 3,
        "mode": "standard",  # standard mode uses exponential backoff
    }
)

_dynamodb_client = None
_dynamodb_resource = None


def get_dynamodb_client():
    """Return the module-level DynamoDB client singleton.

    Creates the client on first call; subsequent calls return the cached
    instance. Thread-safe for Lambda's single-threaded execution model.

    Returns:
        boto3 DynamoDB client.
    """
    global _dynamodb_client
    if _dynamodb_client is None:
        region = os.environ.get("AWS_REGION", "us-east-1")
        _dynamodb_client = boto3.client(
            "dynamodb",
            region_name=region,
            config=_RETRY_CONFIG,
        )
    return _dynamodb_client


def get_dynamodb_resource():
    """Return the module-level DynamoDB resource singleton.

    The resource interface provides a higher-level API (Table objects)
    compared to the low-level client.

    Returns:
        boto3 DynamoDB resource.
    """
    global _dynamodb_resource
    if _dynamodb_resource is None:
        region = os.environ.get("AWS_REGION", "us-east-1")
        _dynamodb_resource = boto3.resource(
            "dynamodb",
            region_name=region,
            config=_RETRY_CONFIG,
        )
    return _dynamodb_resource


def get_table(table_name: str):
    """Return a DynamoDB Table object for the given table name.

    Args:
        table_name: DynamoDB table name (or environment variable key).

    Returns:
        boto3 DynamoDB Table resource.
    """
    resource = get_dynamodb_resource()
    return resource.Table(table_name)


def get_main_table():
    """Return the main platform DynamoDB table.

    Table name is read from the ``DYNAMODB_TABLE`` environment variable,
    defaulting to ``delivery-platform``.
    """
    table_name = os.environ.get("DYNAMODB_TABLE", "delivery-platform")
    return get_table(table_name)


def get_audit_table():
    """Return the audit log DynamoDB table.

    Table name is read from the ``DYNAMODB_AUDIT_TABLE`` environment variable,
    defaulting to ``delivery-platform-audit``.
    """
    table_name = os.environ.get("DYNAMODB_AUDIT_TABLE", "delivery-platform-audit")
    return get_table(table_name)
