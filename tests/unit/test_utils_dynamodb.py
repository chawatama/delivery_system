"""Unit tests for backend/layers/common/utils/dynamodb.py"""

import sys
import os
import pytest

sys.path.insert(0, os.path.join(os.path.dirname(__file__), "../../backend/layers/common"))

from moto import mock_aws
import boto3


@pytest.fixture(autouse=True)
def reset_singletons():
    """Reset module-level singletons before each test."""
    import utils.dynamodb as ddb_mod
    ddb_mod._dynamodb_client = None
    ddb_mod._dynamodb_resource = None
    yield
    ddb_mod._dynamodb_client = None
    ddb_mod._dynamodb_resource = None


@pytest.fixture
def aws_credentials(monkeypatch):
    monkeypatch.setenv("AWS_ACCESS_KEY_ID", "testing")
    monkeypatch.setenv("AWS_SECRET_ACCESS_KEY", "testing")
    monkeypatch.setenv("AWS_SECURITY_TOKEN", "testing")
    monkeypatch.setenv("AWS_SESSION_TOKEN", "testing")
    monkeypatch.setenv("AWS_DEFAULT_REGION", "us-east-1")
    monkeypatch.setenv("AWS_REGION", "us-east-1")


@mock_aws
def test_get_dynamodb_client_returns_client(aws_credentials):
    from utils.dynamodb import get_dynamodb_client
    client = get_dynamodb_client()
    assert client is not None


@mock_aws
def test_get_dynamodb_client_is_singleton(aws_credentials):
    from utils.dynamodb import get_dynamodb_client
    c1 = get_dynamodb_client()
    c2 = get_dynamodb_client()
    assert c1 is c2


@mock_aws
def test_get_dynamodb_resource_is_singleton(aws_credentials):
    from utils.dynamodb import get_dynamodb_resource
    r1 = get_dynamodb_resource()
    r2 = get_dynamodb_resource()
    assert r1 is r2


@mock_aws
def test_get_table_returns_table_object(aws_credentials):
    # Create the table first
    ddb = boto3.client("dynamodb", region_name="us-east-1")
    ddb.create_table(
        TableName="test-table",
        KeySchema=[{"AttributeName": "PK", "KeyType": "HASH"}],
        AttributeDefinitions=[{"AttributeName": "PK", "AttributeType": "S"}],
        BillingMode="PAY_PER_REQUEST",
    )

    from utils.dynamodb import get_table
    table = get_table("test-table")
    assert table.name == "test-table"


@mock_aws
def test_get_main_table_uses_env_var(aws_credentials, monkeypatch):
    monkeypatch.setenv("DYNAMODB_TABLE", "my-custom-table")

    ddb = boto3.client("dynamodb", region_name="us-east-1")
    ddb.create_table(
        TableName="my-custom-table",
        KeySchema=[{"AttributeName": "PK", "KeyType": "HASH"}],
        AttributeDefinitions=[{"AttributeName": "PK", "AttributeType": "S"}],
        BillingMode="PAY_PER_REQUEST",
    )

    from utils.dynamodb import get_main_table
    table = get_main_table()
    assert table.name == "my-custom-table"


@mock_aws
def test_get_audit_table_uses_env_var(aws_credentials, monkeypatch):
    monkeypatch.setenv("DYNAMODB_AUDIT_TABLE", "my-audit-table")

    ddb = boto3.client("dynamodb", region_name="us-east-1")
    ddb.create_table(
        TableName="my-audit-table",
        KeySchema=[{"AttributeName": "PK", "KeyType": "HASH"}],
        AttributeDefinitions=[{"AttributeName": "PK", "AttributeType": "S"}],
        BillingMode="PAY_PER_REQUEST",
    )

    from utils.dynamodb import get_audit_table
    table = get_audit_table()
    assert table.name == "my-audit-table"
