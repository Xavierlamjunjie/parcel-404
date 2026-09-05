# ByteExpress (Parcel 404) application image
#
# Design notes (see design.md / requirements 16.1-16.3, 17.1-17.3):
#   - Runs the app under a non-root `appuser` (UID 1000).
#   - The Signing_Key_Directory (/app/keys) is made read-only to appuser
#     after entrypoint.sh generates the per-instance customer JWT key.
#     Its /app/keys/integrations subdirectory is appuser-writable so
#     customer-provisioned carrier signing secrets can be stored there.
#   - /app/data and /app/keys/integrations are writable, non-root-owned
#     runtime directories reset by entrypoint.sh on each boot by default.
#   - The USER switch is intentionally NOT performed here — entrypoint.sh
#     runs as root first (to fix up volume ownership / seed the Flask
#     secret) and then execs Gunicorn as `appuser`.
#   - Gunicorn is used as the production WSGI server; the Flask dev
#     server is never used (Requirement 17.1).

FROM python:3.11-slim

# gosu lets entrypoint.sh drop root privileges before exec'ing gunicorn
# without introducing the TTY/signal-forwarding quirks of su/sudo.
RUN apt-get update \
    && apt-get install --no-install-recommends -y gosu \
    && rm -rf /var/lib/apt/lists/*

# Create the unprivileged application user (Requirement 16.2).
RUN groupadd --gid 1000 appuser \
    && useradd --uid 1000 --gid appuser --no-create-home --shell /usr/sbin/nologin appuser

WORKDIR /app

# Install pinned Python dependencies (Requirement 17.3) before copying
# the rest of the source so dependency layers are cached independently
# of application code changes.
COPY requirements.txt /app/requirements.txt
RUN pip install --no-cache-dir -r /app/requirements.txt

# Application source, templates, static assets, and the placeholder
# signing-key directory. entrypoint.sh overwrites
# authentication/v1/customer.key at boot.
COPY app.py auth.py database.py /app/
COPY templates/ /app/templates/
COPY static/ /app/static/
COPY keys/ /app/keys/
COPY entrypoint.sh /app/entrypoint.sh

# Lock down the Signing_Key_Directory: read/execute only, owned by root,
# so appuser can read the key file(s) but nothing can write into this
# directory at runtime (Requirement 16.3). The integrations/ subdirectory
# is a deliberate exception -- appuser owns it and writes carrier signing
# secrets there.
RUN chown -R root:root /app/keys \
    && find /app/keys -type f -exec chmod 444 {} \; \
    && find /app/keys -type d -exec chmod 555 {} \; \
    && mkdir -p /app/keys/integrations \
    && chown appuser:appuser /app/keys/integrations \
    && chmod 755 /app/keys/integrations

# Writable data directory, owned by appuser. entrypoint.sh resets it (and
# /app/keys/integrations) by default before Gunicorn starts so every CTF
# boot begins from clean mutable state.
RUN mkdir -p /app/data \
    && chown -R appuser:appuser /app/data

RUN sed -i 's/\r$//' /app/entrypoint.sh \
    && chmod +x /app/entrypoint.sh \
    && chown root:root /app/entrypoint.sh

EXPOSE 5000

# Intentionally no `USER appuser` here — entrypoint.sh starts as root to
# perform first-run setup, then execs gunicorn as appuser.
ENTRYPOINT ["/app/entrypoint.sh"]
