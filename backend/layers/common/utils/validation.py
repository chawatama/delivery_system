"""Input sanitisation helpers to prevent injection attacks.

Requirement 21.4: validate and sanitise all inputs received via the API
before processing to prevent injection attacks.
"""

import re
from typing import Any


class ValidationError(ValueError):
    """Raised when an input fails validation."""


def validate_max_length(value: str, max_length: int, field_name: str = "field") -> str:
    """Ensure a string does not exceed the maximum allowed length.

    Args:
        value: The string to validate.
        max_length: Maximum number of characters allowed.
        field_name: Human-readable field name for error messages.

    Returns:
        The original value if valid.

    Raises:
        ValidationError: If the value exceeds max_length.
    """
    if not isinstance(value, str):
        raise ValidationError(f"{field_name} must be a string")
    if len(value) > max_length:
        raise ValidationError(
            f"{field_name} exceeds maximum length of {max_length} characters"
        )
    return value


def validate_min_length(value: str, min_length: int, field_name: str = "field") -> str:
    """Ensure a string meets the minimum required length.

    Args:
        value: The string to validate.
        min_length: Minimum number of characters required.
        field_name: Human-readable field name for error messages.

    Returns:
        The original value if valid.

    Raises:
        ValidationError: If the value is shorter than min_length.
    """
    if not isinstance(value, str):
        raise ValidationError(f"{field_name} must be a string")
    if len(value) < min_length:
        raise ValidationError(
            f"{field_name} must be at least {min_length} characters"
        )
    return value


def validate_regex(value: str, pattern: str, field_name: str = "field") -> str:
    """Ensure a string matches the given regex pattern.

    Args:
        value: The string to validate.
        pattern: Compiled or raw regex pattern string.
        field_name: Human-readable field name for error messages.

    Returns:
        The original value if it matches.

    Raises:
        ValidationError: If the value does not match the pattern.
    """
    if not isinstance(value, str):
        raise ValidationError(f"{field_name} must be a string")
    if not re.fullmatch(pattern, value):
        raise ValidationError(f"{field_name} contains invalid characters or format")
    return value


def validate_allowed_value(value: Any, allowed: list | tuple | set, field_name: str = "field") -> Any:
    """Ensure a value is one of the explicitly allowed values.

    Args:
        value: The value to check.
        allowed: Collection of permitted values.
        field_name: Human-readable field name for error messages.

    Returns:
        The original value if it is in the allowed set.

    Raises:
        ValidationError: If the value is not in the allowed set.
    """
    if value not in allowed:
        raise ValidationError(
            f"{field_name} must be one of: {', '.join(str(v) for v in allowed)}"
        )
    return value


def sanitise_string(value: str, max_length: int = 1024) -> str:
    """Strip leading/trailing whitespace and enforce a maximum length.

    This is a lightweight sanitisation step — not a substitute for
    parameterised queries or ORM-level escaping.

    Args:
        value: Raw input string.
        max_length: Maximum allowed length after stripping.

    Returns:
        Sanitised string.

    Raises:
        ValidationError: If the stripped value exceeds max_length.
    """
    if not isinstance(value, str):
        raise ValidationError("value must be a string")
    stripped = value.strip()
    return validate_max_length(stripped, max_length, "value")


# Common pre-compiled patterns
EMAIL_PATTERN = r"[a-zA-Z0-9._%+\-]+@[a-zA-Z0-9.\-]+\.[a-zA-Z]{2,}"
PHONE_PATTERN = r"\+?[0-9\s\-\(\)]{7,20}"
ULID_PATTERN = r"[0-9A-HJKMNP-TV-Z]{26}"
UUID_PATTERN = r"[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}"
ALPHANUMERIC_PATTERN = r"[a-zA-Z0-9]+"
SAFE_NAME_PATTERN = r"[a-zA-Z0-9 '\-\.]+"
