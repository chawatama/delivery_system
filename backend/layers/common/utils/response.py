"""Standard Lambda response builder with CORS headers."""

import json
from typing import Any

_CORS_HEADERS = {
    "Access-Control-Allow-Origin": "*",
    "Access-Control-Allow-Headers": "Content-Type,Authorization,X-Api-Key",
    "Access-Control-Allow-Methods": "GET,POST,PUT,DELETE,OPTIONS",
    "Content-Type": "application/json",
}


def build_response(status_code: int, body: Any, extra_headers: dict | None = None) -> dict:
    """Build a standard API Gateway Lambda proxy response.

    Args:
        status_code: HTTP status code.
        body: Response payload — will be JSON-serialised.
        extra_headers: Optional additional headers to merge.

    Returns:
        API Gateway proxy integration response dict.
    """
    headers = {**_CORS_HEADERS}
    if extra_headers:
        headers.update(extra_headers)

    return {
        "statusCode": status_code,
        "headers": headers,
        "body": json.dumps(body, default=str),
    }


def ok(body: Any = None) -> dict:
    """200 OK."""
    return build_response(200, body if body is not None else {})


def created(body: Any = None) -> dict:
    """201 Created."""
    return build_response(201, body if body is not None else {})


def bad_request(message: str) -> dict:
    """400 Bad Request."""
    return build_response(400, {"error": message})


def unauthorized(message: str = "Unauthorized") -> dict:
    """401 Unauthorized."""
    return build_response(401, {"error": message})


def forbidden(message: str = "Forbidden") -> dict:
    """403 Forbidden."""
    return build_response(403, {"error": message})


def not_found(message: str = "Not found") -> dict:
    """404 Not Found."""
    return build_response(404, {"error": message})


def conflict(message: str) -> dict:
    """409 Conflict."""
    return build_response(409, {"error": message})


def internal_error(message: str = "Internal server error") -> dict:
    """500 Internal Server Error."""
    return build_response(500, {"error": message})
