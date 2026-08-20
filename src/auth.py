import os
from datetime import datetime, timedelta, timezone
from pathlib import Path

import jwt
from flask import abort, make_response, request

import database


APP_ROOT = Path(__file__).resolve().parent
CONTAINER_ROOT = Path("/app")
DEFAULT_KEY_DIR = str(CONTAINER_ROOT / "keys") if CONTAINER_ROOT.exists() else str(APP_ROOT / "keys")
DEFAULT_INTEGRATION_DIR = str(CONTAINER_ROOT / "integrations") if CONTAINER_ROOT.exists() else str(APP_ROOT / "integrations")
AUDIENCE = "byteexpress"


def key_dir() -> Path:
    return Path(os.environ.get("BYTEEXPRESS_KEY_DIR", DEFAULT_KEY_DIR)).resolve()


def integration_dir() -> Path:
    return Path(os.environ.get("BYTEEXPRESS_INTEGRATION_DIR", DEFAULT_INTEGRATION_DIR)).resolve()


def _is_relative_to(path: Path, base: Path) -> bool:
    try:
        path.relative_to(base)
        return True
    except ValueError:
        return False


def _read_key_for_kid(kid) -> str:
    path = (key_dir() / f"{kid}.key").resolve()
    if not (_is_relative_to(path, key_dir()) or _is_relative_to(path, integration_dir())):
        raise ValueError("key path outside allowed directories")
    with open(path, "r") as f:
        return f.read().strip()


def issue_token(username: str, role: str = "customer") -> str:
    now = datetime.now(timezone.utc)
    payload = {
        "sub": username.lower(),
        "role": role,
        "aud": AUDIENCE,
        "iat": int(now.timestamp()),
        "exp": int((now + timedelta(hours=1)).timestamp()),
    }
    key = _read_key_for_kid("customer-v1")
    return jwt.encode(payload, key, algorithm="HS256", headers={"kid": "customer-v1", "typ": "JWT"})


def verify_token(token: str) -> dict | None:
    try:
        header = jwt.get_unverified_header(token)
        kid = header["kid"]
        key = _read_key_for_kid(kid)
        return jwt.decode(
            token,
            key,
            algorithms=["HS256"],
            audience=AUDIENCE,
            options={"require": ["sub", "aud", "iat", "exp"]},
        )
    except Exception:
        return None


def require_user() -> dict:
    payload = verify_token(request.cookies.get("token", ""))
    if payload is None:
        abort(401)
    return payload


def require_staff() -> dict:
    payload = require_user()
    row = database.get_user(str(payload.get("sub", "")).lower())
    if row is None or not bool(row["is_staff"]):
        abort(make_response("You don't work here.", 403))
    return payload


def require_customer() -> dict:
    payload = require_user()
    row = database.get_user(str(payload.get("sub", "")).lower())
    if row is None:
        abort(401)
    if bool(row["is_staff"]):
        abort(make_response("Staff accounts cannot manage integrations.", 403))
    return payload
