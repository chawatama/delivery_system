"""Unit tests for backend/layers/common/utils/validation.py"""

import sys
import os
import pytest

sys.path.insert(0, os.path.join(os.path.dirname(__file__), "../../backend/layers/common"))

from utils.validation import (
    ValidationError,
    validate_max_length,
    validate_min_length,
    validate_regex,
    validate_allowed_value,
    sanitise_string,
    EMAIL_PATTERN,
    PHONE_PATTERN,
)


class TestValidateMaxLength:
    def test_valid_string_passes(self):
        assert validate_max_length("hello", 10) == "hello"

    def test_exact_length_passes(self):
        assert validate_max_length("hello", 5) == "hello"

    def test_exceeds_length_raises(self):
        with pytest.raises(ValidationError, match="exceeds maximum length"):
            validate_max_length("hello world", 5)

    def test_non_string_raises(self):
        with pytest.raises(ValidationError, match="must be a string"):
            validate_max_length(123, 10)

    def test_empty_string_passes(self):
        assert validate_max_length("", 10) == ""


class TestValidateMinLength:
    def test_valid_string_passes(self):
        assert validate_min_length("hello", 3) == "hello"

    def test_exact_length_passes(self):
        assert validate_min_length("hi", 2) == "hi"

    def test_too_short_raises(self):
        with pytest.raises(ValidationError, match="at least"):
            validate_min_length("hi", 5)

    def test_non_string_raises(self):
        with pytest.raises(ValidationError, match="must be a string"):
            validate_min_length(42, 1)


class TestValidateRegex:
    def test_matching_pattern_passes(self):
        assert validate_regex("abc123", r"[a-z0-9]+") == "abc123"

    def test_non_matching_pattern_raises(self):
        with pytest.raises(ValidationError, match="invalid characters"):
            validate_regex("abc 123!", r"[a-z0-9]+")

    def test_email_pattern(self):
        assert validate_regex("user@example.com", EMAIL_PATTERN) == "user@example.com"

    def test_invalid_email_raises(self):
        with pytest.raises(ValidationError):
            validate_regex("not-an-email", EMAIL_PATTERN)

    def test_non_string_raises(self):
        with pytest.raises(ValidationError, match="must be a string"):
            validate_regex(None, r"\w+")


class TestValidateAllowedValue:
    def test_value_in_list_passes(self):
        assert validate_allowed_value("pending", ["pending", "accepted", "delivered"]) == "pending"

    def test_value_not_in_list_raises(self):
        with pytest.raises(ValidationError, match="must be one of"):
            validate_allowed_value("unknown", ["pending", "accepted"])

    def test_works_with_set(self):
        assert validate_allowed_value(1, {1, 2, 3}) == 1

    def test_works_with_tuple(self):
        assert validate_allowed_value("a", ("a", "b")) == "a"


class TestSanitiseString:
    def test_strips_whitespace(self):
        assert sanitise_string("  hello  ") == "hello"

    def test_respects_max_length(self):
        with pytest.raises(ValidationError):
            sanitise_string("a" * 1025)

    def test_custom_max_length(self):
        assert sanitise_string("hi", max_length=5) == "hi"

    def test_non_string_raises(self):
        with pytest.raises(ValidationError):
            sanitise_string(42)
