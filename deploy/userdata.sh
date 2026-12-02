#!/bin/bash
# Cloud-init runs this once as root on first boot. The launch template
# downloads it from GitHub main and runs it. Output goes to
# /var/log/cloud-init-output.log.
#
# The template must export these before calling this script. Do not commit
# them, and do not put the database password in this file:
#   POSTGRES_HOST       RDS endpoint
#   POSTGRES_SECRET_ID  Secrets Manager secret id
#   AWS_REGION          region of that secret and the database
#
# gunicorn on this instance reads the secret at startup. PostgreSQL runs on RDS.

# Stop on the first failed command, unset variable, or failed command in a pipeline.
set -euo pipefail

if [ -z "${POSTGRES_HOST:-}" ]; then
  echo "POSTGRES_HOST is required (RDS endpoint)" >&2
  exit 1
fi
if [ -z "${POSTGRES_SECRET_ID:-}" ]; then
  echo "POSTGRES_SECRET_ID is required" >&2
  exit 1
fi
region="${AWS_REGION:-${AWS_DEFAULT_REGION:-}}"
if [ -z "$region" ]; then
  echo "AWS_REGION or AWS_DEFAULT_REGION is required" >&2
  exit 1
fi

# This repo. Push before launch; the instance clones whatever is on GitHub.
REPO_URL="https://github.com/cs390f26/It-Ticketing-System-Final-Phase2.git"

APP_DIR=/home/ec2-user/it-ticket-system-monolith
postgres_port="${POSTGRES_PORT:-5432}"
postgres_user="${POSTGRES_USER:-tickets}"
postgres_database="${POSTGRES_DATABASE:-tickets}"

# Amazon Linux 2023. python3.12 is the version this app requires.
# python3.12-pip supplies ensurepip, which `python3.12 -m venv` needs.
# postgresql15 provides libpq, which psycopg loads from the system.
# The database server is RDS, so postgresql15-server is not installed.
# Do not install the curl package. Amazon Linux already has curl-minimal,
# and the full curl package conflicts with it. curl-minimal provides curl.
yum install -y python3.12 python3.12-pip git postgresql15

git clone "$REPO_URL" "$APP_DIR"
cd "$APP_DIR"

# Install into a virtualenv so the app does not use the system Python.
python3.12 -m venv .venv
.venv/bin/pip install --upgrade pip
.venv/bin/pip install -r requirements.txt
.venv/bin/pip install -e .

# gunicorn runs as ec2-user, so that user must own the app tree.
chown -R ec2-user:ec2-user "$APP_DIR"

# git ignores .env. systemd reads this file. The password is not written here.
# launch() reads POSTGRES_SECRET_ID and loads the password from Secrets Manager.
umask 077
printf '%s\n' \
  "POSTGRES_HOST=${POSTGRES_HOST}" \
  "POSTGRES_PORT=${postgres_port}" \
  "POSTGRES_USER=${postgres_user}" \
  "POSTGRES_DATABASE=${postgres_database}" \
  "POSTGRES_SECRET_ID=${POSTGRES_SECRET_ID}" \
  "AWS_REGION=${region}" \
  > "$APP_DIR/.env"
chown ec2-user:ec2-user "$APP_DIR/.env"
chmod 600 "$APP_DIR/.env"
umask 022

# Ports below 1024 normally require root. gunicorn runs as ec2-user.
# This lets that user bind port 80. The file keeps the setting across reboots.
sysctl -w net.ipv4.ip_unprivileged_port_start=80
printf '%s\n' 'net.ipv4.ip_unprivileged_port_start=80' > /etc/sysctl.d/50-unprivileged-port.conf

# Install the unit from this script. The cloned repo can be an older copy.
# launch() creates the tables. Restart=on-failure retries if RDS is not ready yet.
cat > /etc/systemd/system/it-ticket-system.service <<EOF
[Unit]
Description=IT ticket system (gunicorn)
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
User=ec2-user
Group=ec2-user
WorkingDirectory=${APP_DIR}
EnvironmentFile=${APP_DIR}/.env
ExecStart=${APP_DIR}/.venv/bin/gunicorn --workers 1 --bind 0.0.0.0:80 "tickets.app:launch()"
Restart=on-failure
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
systemctl enable --now it-ticket-system.service

health_ok=0
for _ in $(seq 1 30); do
  if curl -sf http://127.0.0.1/health >/dev/null; then
    health_ok=1
    break
  fi
  sleep 2
done
if [ "$health_ok" != 1 ]; then
  echo "gunicorn did not answer on port 80" >&2
  systemctl status it-ticket-system --no-pager || true
  journalctl -u it-ticket-system --no-pager -n 50 || true
  exit 1
fi
