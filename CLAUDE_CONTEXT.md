# Claude Context: ByteExpress / Parcel 404

This repository is a small Flask-based web CTF challenge named **ByteExpress (Parcel 404)**. The challenge goal is to access staff-only dispatch data for lost parcel `CYB-404` and retrieve the flag stored in its sealed manifest.

## Repository Tree

```text
.
+-- .gitignore
+-- LICENSE
+-- README.md
+-- compose.yaml
+-- distrib/
|   +-- .gitkeep
+-- sol/
|   +-- README.md
|   +-- solve.py
+-- src/
    +-- Dockerfile
    +-- app.py
    +-- auth.py
    +-- database.py
    +-- entrypoint.sh
    +-- requirements.txt
    +-- data/
    |   +-- .gitkeep            (SQLite DB created at runtime, not checked in)
    +-- keys/
    |   +-- .gitkeep
    |   +-- customer-v1.key
    |   +-- integrations/       (created at runtime; appuser-writable)
    +-- static/
    |   +-- .gitkeep
    |   +-- app.js
    |   +-- integrations.js
    |   +-- staff.js
    |   +-- style.css
    +-- templates/
        +-- .gitkeep
        +-- account.html
        +-- base.html
        +-- error.html
        +-- faq.html
        +-- index.html
        +-- integrations.html
        +-- login.html
        +-- register.html
        +-- staff.html
        +-- track.html
```

`distrib/` only contains `.gitkeep`; README says no participant files are required there.

## Runtime / Deployment

Run locally with Docker Compose:

```powershell
docker compose up --build
```

The web app listens on port `5000`.

`compose.yaml` builds `./src`, maps `5000:5000`, and passes:

```text
FLAG
RESET_ON_BOOT=${RESET_ON_BOOT:-1}
```

If `FLAG` is unset, the app uses:

```text
CYBLTZ2026{example_flag}
```

`src/requirements.txt` pins:

```text
Flask==3.1.0
PyJWT==2.9.0
gunicorn==22.0.0
Werkzeug==3.1.0
pytest==8.3.4
hypothesis==6.123.17
requests==2.32.3
```

`src/Dockerfile` uses `python:3.11-slim`, installs `gosu`, creates unprivileged `appuser`, copies source/templates/static/keys, and uses `entrypoint.sh`. The entrypoint runs as root, resets `/app/data` and `/app/keys/integrations` by default, generates `/app/keys/customer-v1.key`, generates `/app/data/flask_secret`, then runs Gunicorn as `appuser`. `/app/keys` is read-only (`555`, root) except the `integrations/` subdirectory, which is `appuser`-writable so carrier signing secrets can be stored there.

## Main App Structure

`src/app.py` creates the Flask app, loads the Flask session secret from `/app/data/flask_secret` when available, sets `SESSION_COOKIE_NAME = "flask_session"`, calls `database.init_db()`, and defines all routes.

Important constants in `app.py`:

```python
INTEGRATION_NAME_RE = re.compile(r"^[A-Za-z0-9][A-Za-z0-9._-]{0,47}$")
INTEGRATION_NAME_FORBIDDEN = ("/", "\\", "..", "\x00")  # rejected in addition to the regex
ACTIVE_STATUSES = ("sorting", "investigation", "in_transit")
KNOWN_STATUSES = {"sorting", "investigation", "in_transit", "delivered", "returned", "rejected", "lost"}
```

## Route Map

Public pages:

```text
GET /                 homepage with tracking form
GET /track?id=...     public parcel tracking, excludes lost parcels
GET /faq              clues about dispatch/manual classification, links dispatch console
```

Auth/customer routes:

```text
GET,POST /register
GET,POST /login
POST     /logout
GET      /account                 links "Open dispatch console"
GET      /settings/integrations
GET      /api/integrations
POST     /api/integrations
```

Staff routes:

```text
GET /staff
GET /api/dispatch/queues                    every status + parcel count (incl. lost)
GET /api/dispatch/parcels?status=...
GET /api/dispatch/manifests/<tracking>
```

`/staff` only requires any authenticated user to view the UI shell. The data endpoints require staff via `auth.require_staff()`.

## Authentication

Implemented in `src/auth.py`.

JWTs are HS256 with audience:

```python
AUDIENCE = "byteexpress"
```

Normal issued tokens use:

```python
headers={"kid": "customer-v1", "typ": "JWT"}
payload={
    "sub": username.lower(),
    "aud": "byteexpress",
    "iat": now,
    "exp": now + 1 hour,
}
```

There is no `role` claim; authorization is entirely database-backed. `verify_token`
requires `sub, aud, iat, exp`.

JWTs are stored in an HTTP-only cookie named `token`.

Staff authorization loads the user named by `sub` from the database and checks `is_staff`.

```python
def require_staff() -> dict:
    payload = require_user()
    row = database.get_user(str(payload.get("sub", "")).lower())
    if row is None or not bool(row["is_staff"]):
        abort(make_response("You don't work here.", 403))
    return payload
```

This means a forged token with `sub = "dispatcher"` is staff if it verifies cryptographically.

## Key Lookup Behavior / Intended Vulnerability

`auth._read_key_for_kid(kid)` resolves JWT signing keys from the untrusted JWT header:

```python
path = (key_dir() / f"{kid}.key").resolve()
if not _is_relative_to(path, key_dir()):
    raise ValueError("key path outside allowed directories")
with open(path, "r") as f:
    return f.read().strip()
```

Carrier integration secrets live at `/app/keys/integrations/<id>/<name>.key`, i.e. a
subtree of `key_dir()`, so a single containment check covers both the built-in
customer key and customer-provisioned integration keys. A customer creates an
integration whose secret is written to `/app/keys/integrations/<id>/<name>.key`, and
the returned `signing_reference` (`integrations/<id>/<name>`) is used verbatim as the
JWT `kid` -- no `../` traversal needed. That resolves to:

```text
/app/keys/integrations/<id>/<name>.key
```

which is the attacker-controlled HS256 verification key. The intended vulnerability
is that the `kid` (untrusted) selects an arbitrary key file the attacker can write.

## Database

Implemented in `src/database.py`.

Default paths:

```python
DEFAULT_DB_PATH = "/app/data/byteexpress.sqlite3" when /app exists, else src/data/byteexpress.sqlite3
DEFAULT_INTEGRATION_DIR = "/app/keys/integrations" when /app exists, else src/keys/integrations
```

SQLite schema:

```sql
CREATE TABLE users (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    username TEXT UNIQUE NOT NULL,
    password_hash TEXT NOT NULL,
    is_staff INTEGER NOT NULL DEFAULT 0
);

CREATE TABLE parcels (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    tracking TEXT UNIQUE NOT NULL,
    owner TEXT,
    status TEXT NOT NULL,
    classification TEXT,
    sender TEXT,
    recipient TEXT,
    contents TEXT,
    handled_by TEXT
);

CREATE TABLE integrations (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    owner TEXT NOT NULL,
    name TEXT NOT NULL,
    webhook_url TEXT,
    key_id TEXT NOT NULL DEFAULT ''
);
```

No SQLite DB is checked in; `init_db()` creates and seeds it on startup. The seed
adds one user: `username=dispatcher, is_staff=1` (random password).

Seed parcel rows (`tracking / status / classification / sender / recipient`):

```text
CYB-392   delivered      STANDARD  ByteExpress Intake  Case Review       handled_by=dispatcher
CYB-400   rejected       STANDARD  Legacy Client       Sorting Desk
CYB-401   investigation  PRIORITY  Unknown             Security Review
CYB-403   investigation  PRIORITY  Access Control      Dispatch Review
CYB-404   lost           SEALED    CYBERBLITZ          CLASSIFIED        contents = FLAG (DEFAULT_FLAG or $FLAG)
CYB-405   returned       STANDARD  QA Lab              Sender
CYB-418   delivered      STANDARD  Kitchenware Co      Break Room
CYB-451   sorting        STANDARD  Records             Legal Hold
CYB-500   delivered      STANDARD  Ops Desk            Archive
CYB-502   in_transit     PRIORITY  Partner Carrier     ByteExpress Hub
CYB-1337  delivered      STANDARD  Parts Vendor        Build Desk
```

`refresh_flag()` sets `CYB-404.contents` from `$FLAG` (or `DEFAULT_FLAG`) on init.
The manifest is addressed by tracking number now; there is no `manifest_id` column
or salt.

## Integration Creation

`POST /api/integrations` requires a customer account, validates `name` with
`^[A-Za-z0-9][A-Za-z0-9._-]{0,47}$` and additionally rejects any name containing
`/`, `\`, `..`, or a NUL byte, validates non-empty `secret` with max length `128`,
and then:

1. Inserts an integration row.
2. Sets `key_id = f"integrations/{integration_id}/{name}"`.
3. Writes the submitted secret to `database.integration_key_path(key_id)`.
4. Returns JSON containing `signing_reference` and `key_id`.

Response shape:

```json
{
  "id": 1,
  "name": "test",
  "signing_reference": "integrations/1/test",
  "key_id": "integrations/1/test",
  "webhook_url": "https://example.invalid/hook",
  "status": "active"
}
```

## Dispatch Data

`GET /api/dispatch/queues` (staff) returns `[{"queue": "<status>", "count": n}, ...]`
for every status that has at least one parcel, including `lost`. This is how the
staff console (and a player) discovers the `lost` queue; there is no
`X-Dispatch-Status-Catalog` response header anymore.

`GET /api/dispatch/parcels?status=active` returns parcels with statuses
`sorting, investigation, in_transit`. If `status` is in `KNOWN_STATUSES` it returns
rows with that exact status, including `lost`.

`_dispatch_parcel(row)` returns:

```json
{
  "tracking": "...",
  "status": "...",
  "classification": "...",
  "sender": "...",
  "recipient": "...",
  "manifest": "/api/dispatch/manifests/<tracking>"
}
```

Every dispatch parcel carries a `manifest` URL.

`GET /api/dispatch/manifests/<tracking>` (staff) returns a curated document:
`tracking, status, classification, sender, recipient, handled_by, contents`
(no `id`, `owner`). 404 for an unknown tracking number. The flag is `contents` for
`CYB-404`.

## Frontend Notes

`templates/base.html` defines global navigation to Track, FAQ, Account, and Login.

`templates/index.html` has a tracking form and public examples: `CYB-392, CYB-418, CYB-502`.

`templates/track.html` displays public parcel fields and, when `handled_by` is set,
a one-line handling history (`Handled by: <name>`). Public tracking calls
`database.get_parcel`, which excludes `status = 'lost'`. CYB-392 shows
`Handled by: dispatcher` -- the first recon clue.

`templates/account.html` links customers to carrier integrations and to the dispatch
console (`Open dispatch console` -> `/staff`).

`templates/integrations.html` says: "Use the Signing Reference when a system asks
which signing secret to load." The Signing Reference is used verbatim as the JWT
`kid`.

`src/static/integrations.js` loads `/api/integrations` and creates integrations using
JSON fields `name`, `webhook_url`, and `secret`.

`templates/staff.html` has a single `<select id="status">`; `src/static/staff.js`
populates it from `/api/dispatch/queues` (endpoint named openly in a top-of-file
comment alongside `STAFF_API = "/api/dispatch/parcels"`), then fetches
`STAFF_API?status=<selected>` and renders manifest links.

## Existing Solution

`sol/README.md` contains the full intended manual walkthrough:

1. Track `CYB-392` and notice `dispatcher`.
2. Register/login as a normal customer; the account page links the dispatch console.
3. Create an integration with an attacker-controlled signing secret.
4. Use the returned signing reference verbatim as the JWT `kid` (no `../`).
5. Forge an HS256 JWT signed with the integration secret and `sub = dispatcher`.
6. Replace the `token` cookie.
7. Load `/staff` / `GET /api/dispatch/queues` and see the `lost` queue.
8. Request `/api/dispatch/parcels?status=lost`.
9. Follow the returned `/api/dispatch/manifests/CYB-404` URL.
10. Read `contents` as the flag.

`sol/solve.py` automates the same flow. Usage:

```powershell
python .\sol\solve.py http://localhost:5000
```

The script registers a random customer, creates an integration, forges a `dispatcher` token with:

```python
headers={"kid": signing_reference, "typ": "JWT"}
payload={"sub": "dispatcher", "aud": "byteexpress", ...}
```

Then it fetches `/api/dispatch/parcels?status=lost`, follows the manifest URL, and prints `contents`.

## Important Files To Edit For Common Changes

Challenge behavior/routes:

```text
src/app.py
```

JWT key lookup and auth checks:

```text
src/auth.py
```

Schema, seed data, default flag, integration storage:

```text
src/database.py
```

UI:

```text
src/templates/*.html
src/static/*.js
src/static/style.css
```

Docker startup/reset/runtime permissions:

```text
compose.yaml
src/Dockerfile
src/entrypoint.sh
```

Exploit docs/script:

```text
sol/README.md
sol/solve.py
```

## Notes For Future Changes

- Keep the intentional vulnerability in mind before "fixing" auth: `_read_key_for_kid` loading an attacker-writable key file selected by the untrusted `kid` is the challenge core.
- The real staff gate is database-backed `is_staff`; there is no `role` claim.
- `dispatcher` registration is blocked, but the seeded staff account exists with a random unknown password.
- Container boot regenerates `customer-v1.key`; the checked-in `src/keys/customer-v1.key` is not the production key.
- Integration secrets live under `/app/keys/integrations/` (a writable subtree of the otherwise read-only key dir).
- `RESET_ON_BOOT=1` deletes old SQLite state, integration secrets, and Flask session secret each boot. No SQLite DB is checked in.
- Public tracking intentionally excludes lost parcels.
- The `lost` queue is discoverable via `/api/dispatch/queues` / the staff console, not a response header.
- The flag lives in the `contents` field of the `CYB-404` parcel row.
