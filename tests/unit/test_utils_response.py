"""Unit tests for backend/layers/common/utils/response.py"""

import json
import sys
import os

sys.path.insert(0, os.path.join(os.path.dirname(__file__), "../../backend/layers/common"))

from utils.response import (
    build_response,
    ok,
    created,
    bad_request,
    unauthorized,
    forbidden,
    not_found,
    conflict,
    internal_error,
    _CORS_HEADERS,
)


def _parse_body(response: dict) -> dict:
    return json.loads(response["body"])


class TestBuildResponse:
    def test_status_code_is_set(self):
        r = build_response(200, {})
        assert r["statusCode"] == 200

    def test_body_is_json_string(self):
        r = build_response(200, {"key": "value"})
        assert isinstance(r["body"], str)
        assert _parse_body(r) == {"key": "value"}

    def test_cors_headers_present(self):
        r = build_response(200, {})
        assert r["headers"]["Access-Control-Allow-Origin"] == "*"
        assert "Access-Control-Allow-Headers" in r["headers"]
        assert "Access-Control-Allow-Methods" in r["headers"]

    def test_extra_headers_merged(self):
        r = build_response(200, {}, extra_headers={"X-Custom": "yes"})
        assert r["headers"]["X-Custom"] == "yes"
        # CORS headers still present
        assert r["headers"]["Access-Control-Allow-Origin"] == "*"

    def test_body_with_non_serialisable_uses_default_str(self):
        from datetime import datetime
        r = build_response(200, {"ts": datetime(2024, 1, 1)})
        body = _parse_body(r)
        assert "ts" in body


class TestHelpers:
    def test_ok_returns_200(self):
        assert ok()["statusCode"] == 200

    def test_ok_with_body(self):
        r = ok({"id": "123"})
        assert _parse_body(r)["id"] == "123"

    def test_created_returns_201(self):
        assert created()["statusCode"] == 201

    def test_bad_request_returns_400(self):
        r = bad_request("invalid input")
        assert r["statusCode"] == 400
        assert _parse_body(r)["error"] == "invalid input"

    def test_unauthorized_returns_401(self):
        r = unauthorized()
        assert r["statusCode"] == 401

    def test_forbidden_returns_403(self):
        r = forbidden()
        assert r["statusCode"] == 403

    def test_not_found_returns_404(self):
        r = not_found()
        assert r["statusCode"] == 404

    def test_conflict_returns_409(self):
        r = conflict("already exists")
        assert r["statusCode"] == 409

    def test_internal_error_returns_500(self):
        r = internal_error()
        assert r["statusCode"] == 500
