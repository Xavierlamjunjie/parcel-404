#!/bin/sh
# ByteExpress container entrypoint.
#
# Runs as root on container start so it can prepare runtime directories,
# then drops to the unprivileged `appuser` before executing application
# code (Requirement 16.2).
#
# Responsibilities:
#   1. Reset mutable challenge state by default so each container boot
#      starts from a clean CTF instance: no old accounts, integration
#      secrets, SQLite database, or Flask session secret.
#   2. Ensure /app/data and /app/keys/integrations exist with correct
#      ownership (the latter is the appuser-writable exception inside the
#      otherwise read-only key directory).
#   3. Generate /app/keys/authentication/v1/customer.key so the legitimate
#      JWT signing key is per-instance and not recoverable from source.
#   4. Generate /app/data/flask_secret, separate from the JWT `token`
#      cookie mechanism.
#   5. Hand off to Gunicorn as `appuser`.

set -e

DATA_DIR="/app/data"
KEY_DIR="/app/keys"
INTEGRATIONS_DIR="${KEY_DIR}/integrations"
CUSTOMER_KEY_FILE="${KEY_DIR}/authentication/v1/customer.key"
FLASK_SECRET_FILE="${DATA_DIR}/flask_secret"
RESET_ON_BOOT="${RESET_ON_BOOT:-1}"

# Reset per-instance mutable state unless explicitly disabled.
if [ "${RESET_ON_BOOT}" = "1" ]; then
    rm -rf "${DATA_DIR:?}/"* "${DATA_DIR:?}/".[!.]* "${DATA_DIR:?}/"..?* 2>/dev/null || true
    rm -rf "${INTEGRATIONS_DIR:?}/"* "${INTEGRATIONS_DIR:?}/".[!.]* "${INTEGRATIONS_DIR:?}/"..?* 2>/dev/null || true
fi

mkdir -p "${DATA_DIR}" "${INTEGRATIONS_DIR}"
chown -R appuser:appuser "${DATA_DIR}" "${INTEGRATIONS_DIR}"
chmod 755 "${INTEGRATIONS_DIR}"

# Generate the legitimate JWT signing key at runtime. This prevents a
# player who has source or image access from using the baked development
# key to skip the intended carrier-integration step.
mkdir -p "$(dirname "${CUSTOMER_KEY_FILE}")"
python3 -c "import secrets; print(secrets.token_hex(32))" > "${CUSTOMER_KEY_FILE}"
# Lock down the customer key subtree (authentication/...): root-owned,
# files read-only, directories traverse-only. It must stay outside the
# appuser-writable integrations/ exception.
chown -R root:root "${KEY_DIR}/authentication"
find "${KEY_DIR}/authentication" -type f -exec chmod 444 {} \;
find "${KEY_DIR}/authentication" -type d -exec chmod 555 {} \;
# Read/execute only for /app/keys itself; the integrations/ subdirectory
# keeps its own appuser-writable mode set just above.
chmod 555 "${KEY_DIR}"

# With RESET_ON_BOOT=1 this is new on every boot; with RESET_ON_BOOT=0 it
# is generated only once.
if [ ! -f "${FLASK_SECRET_FILE}" ]; then
    python3 -c "import secrets; print(secrets.token_hex(32))" > "${FLASK_SECRET_FILE}"
    chown appuser:appuser "${FLASK_SECRET_FILE}"
    chmod 600 "${FLASK_SECRET_FILE}"
fi

exec gosu appuser gunicorn --workers 2 --bind 0.0.0.0:5000 app:app
