from __future__ import annotations

import base64
import binascii
import hashlib
import hmac
import secrets
from typing import Any

DEFAULT_ITERATIONS = 200_000
ALGORITHM = "pbkdf2_sha256"


class AuthError(ValueError):
    """Raised when a password record is malformed."""


def generate_salt(length: int = 16) -> str:
    return base64.b64encode(secrets.token_bytes(length)).decode("ascii")


def hash_secret(secret: str, salt: str, iterations: int = DEFAULT_ITERATIONS) -> str:
    if not isinstance(secret, str) or not secret:
        raise AuthError("PIN/password cannot be empty.")
    if not salt:
        raise AuthError("Salt is required.")

    try:
        salt_bytes = base64.b64decode(salt.encode("ascii"))
    except (ValueError, binascii.Error) as exc:
        raise AuthError("Salt is not valid base64.") from exc

    digest = hashlib.pbkdf2_hmac("sha256", secret.encode("utf-8"), salt_bytes, iterations)
    return base64.b64encode(digest).decode("ascii")


def create_password_record(secret: str, iterations: int = DEFAULT_ITERATIONS) -> dict[str, Any]:
    salt = generate_salt()
    return {
        "algorithm": ALGORITHM,
        "iterations": iterations,
        "salt": salt,
        "hash": hash_secret(secret, salt, iterations),
    }


def verify_secret(secret: str, record: dict[str, Any] | None) -> bool:
    if not record:
        return False
    if record.get("algorithm") != ALGORITHM:
        raise AuthError("Unsupported password hashing algorithm.")

    iterations = int(record.get("iterations") or DEFAULT_ITERATIONS)
    salt = record.get("salt", "")
    expected_hash = record.get("hash", "")
    candidate_hash = hash_secret(secret, salt, iterations)
    return hmac.compare_digest(candidate_hash, expected_hash)
