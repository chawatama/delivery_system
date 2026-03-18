"""Unit tests for backend/layers/common/utils/auth.py"""

import sys
import os

sys.path.insert(0, os.path.join(os.path.dirname(__file__), "../../backend/layers/common"))

from utils.auth import (
    extract_claims,
    get_sub,
    get_groups,
    get_profile_status,
    get_zone_id,
    require_group,
    require_any_group,
    get_claim,
)


def _make_event(claims: dict) -> dict:
    return {"requestContext": {"authorizer": {"claims": claims}}}


class TestExtractClaims:
    def test_returns_claims_dict(self):
        event = _make_event({"sub": "abc123"})
        assert extract_claims(event) == {"sub": "abc123"}

    def test_missing_request_context_returns_empty(self):
        assert extract_claims({}) == {}

    def test_missing_authorizer_returns_empty(self):
        assert extract_claims({"requestContext": {}}) == {}

    def test_none_claims_returns_empty(self):
        event = {"requestContext": {"authorizer": {"claims": None}}}
        assert extract_claims(event) == {}


class TestGetSub:
    def test_returns_sub(self):
        event = _make_event({"sub": "user-id-123"})
        assert get_sub(event) == "user-id-123"

    def test_missing_sub_returns_none(self):
        assert get_sub(_make_event({})) is None


class TestGetGroups:
    def test_single_group(self):
        event = _make_event({"cognito:groups": "drivers"})
        assert get_groups(event) == ["drivers"]

    def test_multiple_groups_comma_separated(self):
        event = _make_event({"cognito:groups": "drivers,admins"})
        groups = get_groups(event)
        assert "drivers" in groups
        assert "admins" in groups

    def test_multiple_groups_space_separated(self):
        event = _make_event({"cognito:groups": "drivers admins"})
        groups = get_groups(event)
        assert "drivers" in groups
        assert "admins" in groups

    def test_no_groups_returns_empty_list(self):
        assert get_groups(_make_event({})) == []


class TestCustomAttributes:
    def test_get_profile_status(self):
        event = _make_event({"custom:profile_status": "approved"})
        assert get_profile_status(event) == "approved"

    def test_get_zone_id(self):
        event = _make_event({"custom:zone_id": "zone-north"})
        assert get_zone_id(event) == "zone-north"

    def test_missing_returns_none(self):
        assert get_profile_status(_make_event({})) is None
        assert get_zone_id(_make_event({})) is None


class TestRequireGroup:
    def test_require_group_true(self):
        event = _make_event({"cognito:groups": "admins"})
        assert require_group(event, "admins") is True

    def test_require_group_false(self):
        event = _make_event({"cognito:groups": "drivers"})
        assert require_group(event, "admins") is False

    def test_require_any_group_true(self):
        event = _make_event({"cognito:groups": "drivers"})
        assert require_any_group(event, "drivers", "admins") is True

    def test_require_any_group_false(self):
        event = _make_event({"cognito:groups": "service_providers"})
        assert require_any_group(event, "drivers", "admins") is False


class TestGetClaim:
    def test_returns_claim_value(self):
        event = _make_event({"email": "test@example.com"})
        assert get_claim(event, "email") == "test@example.com"

    def test_missing_claim_returns_none(self):
        assert get_claim(_make_event({}), "email") is None
