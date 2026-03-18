"""Unit tests for the cognito_trigger Lambda handler.

Covers:
- Pre-token-generation injects correct claims
- Failed attempt counter increments correctly
- Account locks after 5 failures
- Account lock emits EventBridge event
- DynamoDB errors don't block pre-token-generation
"""

import importlib
import json
import os
import sys
import types
import unittest
from unittest.mock import MagicMock, patch, call

import pytest

# ---------------------------------------------------------------------------
# Helpers to build Cognito trigger events
# ---------------------------------------------------------------------------

def _pre_token_event(username="user123", groups=None, profile_status="approved", zone_id="zone-1"):
    return {
        "triggerSource": "PreTokenGeneration_Authentication",
        "userName": username,
        "request": {
            "userAttributes": {
                "sub": username,
                "email": f"{username}@example.com",
                "custom:profile_status": profile_status,
                "custom:zone_id": zone_id,
            },
            "groupConfiguration": {
                "groupsToOverride": groups or ["drivers"],
            },
        },
        "response": {},
    }


def _auth_failure_event(username="user123", groups=None):
    return {
        "triggerSource": "UserMigration_Authentication",
        "userName": username,
        "request": {
            "userAttributes": {
                "sub": username,
                "email": f"{username}@example.com",
            },
            "groupConfiguration": {
                "groupsToOverride": groups or ["drivers"],
            },
        },
        "response": {},
    }


# ---------------------------------------------------------------------------
# Fixture: patch shared utils so the handler can be imported without real AWS
# ---------------------------------------------------------------------------

def _make_mock_utils():
    """Return a mock utils package that the handler can import."""
    utils_pkg = types.ModuleType("utils")
    utils_dynamodb = types.ModuleType("utils.dynamodb")
    utils_dynamodb.get_dynamodb_client = MagicMock()
    utils_dynamodb.get_main_table = MagicMock()
    utils_pkg.dynamodb = utils_dynamodb
    sys.modules.setdefault("utils", utils_pkg)
    sys.modules["utils.dynamodb"] = utils_dynamodb
    return utils_dynamodb


# ---------------------------------------------------------------------------
# Tests
# ---------------------------------------------------------------------------

class TestPreTokenGeneration(unittest.TestCase):
    """Pre-token-generation claim injection."""

    def setUp(self):
        self.mock_utils = _make_mock_utils()
        # Provide a mock table that returns no item (no DB enrichment needed)
        mock_table = MagicMock()
        mock_table.get_item.return_value = {}
        self.mock_utils.get_main_table.return_value = mock_table

        # Force re-import so patched utils are used
        if "backend.lambdas.cognito_trigger.handler" in sys.modules:
            del sys.modules["backend.lambdas.cognito_trigger.handler"]
        if "cognito_trigger.handler" in sys.modules:
            del sys.modules["cognito_trigger.handler"]

        sys.path.insert(0, os.path.join(os.path.dirname(__file__), "../../backend/lambdas"))
        sys.path.insert(0, os.path.join(os.path.dirname(__file__), "../../backend/layers/common"))
        import cognito_trigger.handler as h
        self.handler_mod = h

    def test_injects_groups_claim(self):
        event = _pre_token_event(groups=["drivers"])
        result = self.handler_mod.handler(event, None)
        claims = (
            result["response"]["claimsAndScopeOverrideDetails"]
            ["idTokenGeneration"]["claimsToAddOrOverride"]
        )
        self.assertEqual(claims["cognito:groups"], ["drivers"])

    def test_injects_profile_status_claim(self):
        event = _pre_token_event(profile_status="approved")
        result = self.handler_mod.handler(event, None)
        claims = (
            result["response"]["claimsAndScopeOverrideDetails"]
            ["idTokenGeneration"]["claimsToAddOrOverride"]
        )
        self.assertEqual(claims["profile_status"], "approved")

    def test_injects_zone_id_claim(self):
        event = _pre_token_event(zone_id="zone-42")
        result = self.handler_mod.handler(event, None)
        claims = (
            result["response"]["claimsAndScopeOverrideDetails"]
            ["idTokenGeneration"]["claimsToAddOrOverride"]
        )
        self.assertEqual(claims["zone_id"], "zone-42")

    def test_access_token_also_gets_claims(self):
        event = _pre_token_event(groups=["service_providers"])
        result = self.handler_mod.handler(event, None)
        access_claims = (
            result["response"]["claimsAndScopeOverrideDetails"]
            ["accessTokenGeneration"]["claimsToAddOrOverride"]
        )
        self.assertIn("cognito:groups", access_claims)

    def test_dynamodb_error_does_not_block_login(self):
        """If DynamoDB raises, the handler must still return the event."""
        self.mock_utils.get_main_table.side_effect = Exception("DynamoDB unavailable")
        event = _pre_token_event()
        # Should not raise
        result = self.handler_mod.handler(event, None)
        self.assertEqual(result["triggerSource"], "PreTokenGeneration_Authentication")
        # Claims from user attributes should still be injected
        claims = (
            result["response"]["claimsAndScopeOverrideDetails"]
            ["idTokenGeneration"]["claimsToAddOrOverride"]
        )
        self.assertIn("profile_status", claims)

    def test_unknown_trigger_returns_event_unchanged(self):
        event = {"triggerSource": "SomeOtherTrigger", "response": {}}
        result = self.handler_mod.handler(event, None)
        self.assertEqual(result, event)


class TestFailedAttemptCounter(unittest.TestCase):
    """Failed-login counter increments correctly."""

    def setUp(self):
        self.mock_utils = _make_mock_utils()
        self.mock_table = MagicMock()
        self.mock_utils.get_main_table.return_value = self.mock_table

        if "cognito_trigger.handler" in sys.modules:
            del sys.modules["cognito_trigger.handler"]

        sys.path.insert(0, os.path.join(os.path.dirname(__file__), "../../backend/lambdas"))
        sys.path.insert(0, os.path.join(os.path.dirname(__file__), "../../backend/layers/common"))
        import cognito_trigger.handler as h
        self.handler_mod = h

    def test_increments_counter_on_auth_failure(self):
        self.mock_table.update_item.return_value = {
            "Attributes": {"failed_attempts": {"N": "1"}}
        }
        # Patch update_item to return a plain int via UPDATED_NEW
        self.mock_table.update_item.return_value = {"Attributes": {"failed_attempts": 1}}

        event = _auth_failure_event(username="driver1", groups=["drivers"])
        with patch.object(self.handler_mod, "_lock_account") as mock_lock:
            self.handler_mod.handler(event, None)
            # update_item should have been called once
            self.mock_table.update_item.assert_called_once()
            call_kwargs = self.mock_table.update_item.call_args[1]
            self.assertEqual(call_kwargs["Key"], {"PK": "DRIVER#driver1", "SK": "PROFILE"})
            # Should NOT lock (only 1 attempt)
            mock_lock.assert_not_called()

    def test_uses_sp_prefix_for_service_providers(self):
        self.mock_table.update_item.return_value = {"Attributes": {"failed_attempts": 2}}
        event = _auth_failure_event(username="sp1", groups=["service_providers"])
        with patch.object(self.handler_mod, "_lock_account"):
            self.handler_mod.handler(event, None)
        call_kwargs = self.mock_table.update_item.call_args[1]
        self.assertEqual(call_kwargs["Key"]["PK"], "SP#sp1")

    def test_resolves_pk_when_no_group_in_event(self):
        """When groups are absent, the handler resolves PK via DynamoDB lookup."""
        # Test _resolve_pk directly: DRIVER# not found, SP# found
        self.mock_table.get_item.side_effect = [
            {},  # DRIVER# not found
            {"Item": {"PK": "SP#unknown", "SK": "PROFILE"}},  # SP# found
        ]
        result = self.handler_mod._resolve_pk("unknown")
        self.assertEqual(result, "SP#unknown")


class TestAccountLockout(unittest.TestCase):
    """Account locks after 5 failures and emits EventBridge event."""

    def setUp(self):
        self.mock_utils = _make_mock_utils()
        self.mock_table = MagicMock()
        self.mock_utils.get_main_table.return_value = self.mock_table

        if "cognito_trigger.handler" in sys.modules:
            del sys.modules["cognito_trigger.handler"]

        sys.path.insert(0, os.path.join(os.path.dirname(__file__), "../../backend/lambdas"))
        sys.path.insert(0, os.path.join(os.path.dirname(__file__), "../../backend/layers/common"))
        import cognito_trigger.handler as h
        self.handler_mod = h

    def _run_with_attempt_count(self, count: int):
        self.mock_table.update_item.return_value = {"Attributes": {"failed_attempts": count}}
        event = _auth_failure_event(username="driver1", groups=["drivers"])
        os.environ["COGNITO_USER_POOL_ID"] = "us-east-1_testpool"
        os.environ["EVENTBRIDGE_BUS_NAME"] = "test-bus"
        return event

    def test_no_lock_before_5_attempts(self):
        event = self._run_with_attempt_count(4)
        with patch("boto3.client") as mock_boto:
            self.handler_mod.handler(event, None)
            # boto3.client should NOT be called for cognito-idp
            cognito_calls = [
                c for c in mock_boto.call_args_list
                if c.args and c.args[0] == "cognito-idp"
            ]
            self.assertEqual(len(cognito_calls), 0)

    def test_locks_account_on_5th_attempt(self):
        event = self._run_with_attempt_count(5)
        mock_cognito = MagicMock()
        mock_eb = MagicMock()
        mock_eb.put_events.return_value = {"FailedEntryCount": 0, "Entries": [{"EventId": "abc"}]}

        def boto_client_factory(service, **kwargs):
            if service == "cognito-idp":
                return mock_cognito
            if service == "events":
                return mock_eb
            return MagicMock()

        with patch("boto3.client", side_effect=boto_client_factory):
            self.handler_mod.handler(event, None)

        mock_cognito.admin_set_user_password.assert_called_once()
        call_kwargs = mock_cognito.admin_set_user_password.call_args[1]
        self.assertEqual(call_kwargs["Username"], "driver1")
        self.assertFalse(call_kwargs["Permanent"])  # FORCE_CHANGE_PASSWORD

    def test_emits_eventbridge_event_on_lock(self):
        event = self._run_with_attempt_count(5)
        mock_cognito = MagicMock()
        mock_eb = MagicMock()
        mock_eb.put_events.return_value = {"FailedEntryCount": 0, "Entries": [{"EventId": "abc"}]}

        def boto_client_factory(service, **kwargs):
            if service == "cognito-idp":
                return mock_cognito
            if service == "events":
                return mock_eb
            return MagicMock()

        with patch("boto3.client", side_effect=boto_client_factory):
            self.handler_mod.handler(event, None)

        mock_eb.put_events.assert_called_once()
        entries = mock_eb.put_events.call_args[1]["Entries"]
        self.assertEqual(len(entries), 1)
        entry = entries[0]
        self.assertEqual(entry["Source"], "delivery-platform")
        self.assertEqual(entry["DetailType"], "account.locked")
        detail = json.loads(entry["Detail"])
        self.assertEqual(detail["user_id"], "driver1")
        self.assertIn("timestamp", detail)

    def test_eventbridge_event_includes_email(self):
        self.mock_table.update_item.return_value = {"Attributes": {"failed_attempts": 5}}
        event = _auth_failure_event(username="driver1", groups=["drivers"])
        event["request"]["userAttributes"]["email"] = "driver1@example.com"
        os.environ["COGNITO_USER_POOL_ID"] = "us-east-1_testpool"

        mock_cognito = MagicMock()
        mock_eb = MagicMock()
        mock_eb.put_events.return_value = {"FailedEntryCount": 0, "Entries": [{"EventId": "abc"}]}

        def boto_client_factory(service, **kwargs):
            if service == "cognito-idp":
                return mock_cognito
            if service == "events":
                return mock_eb
            return MagicMock()

        with patch("boto3.client", side_effect=boto_client_factory):
            self.handler_mod.handler(event, None)

        entries = mock_eb.put_events.call_args[1]["Entries"]
        detail = json.loads(entries[0]["Detail"])
        self.assertEqual(detail["email"], "driver1@example.com")

    def test_locks_on_6th_attempt_too(self):
        """Counter >= 5 should always trigger lock."""
        event = self._run_with_attempt_count(6)
        mock_cognito = MagicMock()
        mock_eb = MagicMock()
        mock_eb.put_events.return_value = {"FailedEntryCount": 0, "Entries": [{"EventId": "abc"}]}

        def boto_client_factory(service, **kwargs):
            if service == "cognito-idp":
                return mock_cognito
            if service == "events":
                return mock_eb
            return MagicMock()

        with patch("boto3.client", side_effect=boto_client_factory):
            self.handler_mod.handler(event, None)

        mock_cognito.admin_set_user_password.assert_called_once()


if __name__ == "__main__":
    unittest.main()
