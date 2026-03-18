"""Unit tests for backend/layers/common/utils/secrets.py"""

import json
import sys
import os
import time
import pytest

sys.path.insert(0, os.path.join(os.path.dirname(__file__), "../../backend/layers/common"))

import boto3
from moto import mock_aws


@pytest.fixture(autouse=True)
def clear_secrets_cache():
    """Clear the module-level cache before each test."""
    import utils.secrets as secrets_mod
    secrets_mod._cache.clear()
    secrets_mod._secrets_client = None
    yield
    secrets_mod._cache.clear()
    secrets_mod._secrets_client = None


@pytest.fixture
def aws_credentials(monkeypatch):
    monkeypatch.setenv("AWS_ACCESS_KEY_ID", "testing")
    monkeypatch.setenv("AWS_SECRET_ACCESS_KEY", "testing")
    monkeypatch.setenv("AWS_SECURITY_TOKEN", "testing")
    monkeypatch.setenv("AWS_SESSION_TOKEN", "testing")
    monkeypatch.setenv("AWS_DEFAULT_REGION", "us-east-1")
    monkeypatch.setenv("AWS_REGION", "us-east-1")


@mock_aws
def test_get_secret_returns_parsed_dict(aws_credentials):
    client = boto3.client("secretsmanager", region_name="us-east-1")
    client.create_secret(
        Name="graph-api-credentials",
        SecretString=json.dumps({"client_id": "abc", "client_secret": "xyz", "tenant_id": "t1"}),
    )

    from utils.secrets import get_secret
    result = get_secret("graph-api-credentials")
    assert result["client_id"] == "abc"
    assert result["tenant_id"] == "t1"


@mock_aws
def test_get_secret_uses_cache(aws_credentials):
    client = boto3.client("secretsmanager", region_name="us-east-1")
    client.create_secret(
        Name="my-secret",
        SecretString=json.dumps({"key": "value1"}),
    )

    from utils.secrets import get_secret, _cache
    result1 = get_secret("my-secret")
    assert result1["key"] == "value1"

    # Mutate the cached value to verify cache is used
    _cache["my-secret"]["value"]["key"] = "mutated"
    result2 = get_secret("my-secret")
    assert result2["key"] == "mutated"  # still from cache


@mock_aws
def test_get_secret_force_refresh_bypasses_cache(aws_credentials):
    client = boto3.client("secretsmanager", region_name="us-east-1")
    client.create_secret(
        Name="my-secret",
        SecretString=json.dumps({"key": "original"}),
    )

    from utils.secrets import get_secret, _cache
    get_secret("my-secret")
    _cache["my-secret"]["value"]["key"] = "mutated"

    result = get_secret("my-secret", force_refresh=True)
    assert result["key"] == "original"


@mock_aws
def test_get_secret_cache_expires(aws_credentials, monkeypatch):
    client = boto3.client("secretsmanager", region_name="us-east-1")
    client.create_secret(
        Name="expiring-secret",
        SecretString=json.dumps({"key": "fresh"}),
    )

    import utils.secrets as secrets_mod
    from utils.secrets import get_secret

    get_secret("expiring-secret")
    # Simulate cache expiry by backdating the expires_at
    secrets_mod._cache["expiring-secret"]["expires_at"] = time.time() - 1

    result = get_secret("expiring-secret")
    assert result["key"] == "fresh"


@mock_aws
def test_invalidate_cache_single(aws_credentials):
    client = boto3.client("secretsmanager", region_name="us-east-1")
    client.create_secret(Name="s1", SecretString=json.dumps({"a": 1}))
    client.create_secret(Name="s2", SecretString=json.dumps({"b": 2}))

    from utils.secrets import get_secret, invalidate_cache, _cache
    get_secret("s1")
    get_secret("s2")
    assert "s1" in _cache
    assert "s2" in _cache

    invalidate_cache("s1")
    assert "s1" not in _cache
    assert "s2" in _cache


@mock_aws
def test_invalidate_cache_all(aws_credentials):
    client = boto3.client("secretsmanager", region_name="us-east-1")
    client.create_secret(Name="s1", SecretString=json.dumps({"a": 1}))
    client.create_secret(Name="s2", SecretString=json.dumps({"b": 2}))

    from utils.secrets import get_secret, invalidate_cache, _cache
    get_secret("s1")
    get_secret("s2")

    invalidate_cache()
    assert len(_cache) == 0


@mock_aws
def test_get_secret_invalid_json_raises(aws_credentials):
    client = boto3.client("secretsmanager", region_name="us-east-1")
    client.create_secret(Name="bad-secret", SecretString="not-json")

    from utils.secrets import get_secret
    with pytest.raises(ValueError, match="not valid JSON"):
        get_secret("bad-secret")
