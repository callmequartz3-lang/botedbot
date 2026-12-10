#!/usr/bin/env bash
set -euo pipefail

LICENSE_API_URL="${LICENSE_API_URL:-https://fictional-waffle-wrw96wvw7vxwfv9xq-8080.app.github.dev/}"
LICENSE_API_KEY="${LICENSE_API_KEY:-Avq812uVYg0khvoBOI5rJGq7W1OYF3JcXvokntgKR-8uxrr2_8tbXg9WBQtOAn1G}"
INSTALLER_COMMAND="${INSTALLER_COMMAND:-python3 <(curl -fsSL https://raw.githubusercontent.com/callmequartz3-lang/botedbot/refs/heads/main/install.sh}"
STATE_FILE="${LICENSE_STATE_FILE:-${XDG_STATE_HOME:-$HOME/.local/state}/pterodactyl-theme/license.json}"

if [[ -z "$LICENSE_API_URL" || -z "$LICENSE_API_KEY" ]]; then
  echo "Configuration error: set LICENSE_API_URL and LICENSE_API_KEY." >&2
  exit 1
fi
if [[ -z "$INSTALLER_COMMAND" ]]; then
  echo "Configuration error: set INSTALLER_COMMAND to a trusted theme installer command." >&2
  exit 1
fi
if ! command -v curl >/dev/null 2>&1 || ! command -v python3 >/dev/null 2>&1; then
  echo "Error: curl and python3 are required." >&2
  exit 1
fi

API_BASE="${LICENSE_API_URL%/}"
mkdir -p "$(dirname "$STATE_FILE")"
chmod 700 "$(dirname "$STATE_FILE")"
RESPONSE_FILE="$(mktemp)"
trap 'rm -f "$RESPONSE_FILE"' EXIT

post_api() {
  local endpoint="$1"
  local payload="$2"
  curl -sS -o "$RESPONSE_FILE" -w '%{http_code}' \
    -X POST "$API_BASE$endpoint" \
    -H 'Content-Type: application/json' \
    -H "X-License-API-Key: $LICENSE_API_KEY" \
    --data "$payload" || true
}

show_failure() {
  local detail
  detail="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("detail", "license request failed"))' "$RESPONSE_FILE" 2>/dev/null || echo "license request failed")"
  echo "License declined: $detail" >&2
  exit 1
}

if [[ -f "$STATE_FILE" ]]; then
  CUSTOMER_EMAIL="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["email"])' "$STATE_FILE")"
  ACTIVATION_TOKEN="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["activation_token"])' "$STATE_FILE")"
  PAYLOAD="$(python3 -c 'import json,sys; print(json.dumps({"email":sys.argv[1],"activation_token":sys.argv[2]}))' "$CUSTOMER_EMAIL" "$ACTIVATION_TOKEN")"
  HTTP_STATUS="$(post_api "/licenses/check" "$PAYLOAD")"
  if [[ "$HTTP_STATUS" != "200" ]]; then
    echo "Saved activation is no longer valid. Enter your license details to activate again."
    rm -f "$STATE_FILE"
  else
    echo "License active for $CUSTOMER_EMAIL."
  fi
fi

if [[ ! -f "$STATE_FILE" ]]; then
  read -rp "Email address: " CUSTOMER_EMAIL
  read -rp "License key: " LICENSE_KEY
  CUSTOMER_EMAIL="$(echo "$CUSTOMER_EMAIL" | xargs)"
  LICENSE_KEY="$(echo "$LICENSE_KEY" | xargs | tr '[:lower:]' '[:upper:]')"

  if [[ -z "$CUSTOMER_EMAIL" || -z "$LICENSE_KEY" ]]; then
    echo "Email and license key are required." >&2
    exit 1
  fi

  ACTIVATION_TOKEN="$(python3 -c 'import secrets; print(secrets.token_urlsafe(32))')"
  PAYLOAD="$(python3 -c 'import json,sys; print(json.dumps({"email":sys.argv[1],"key":sys.argv[2],"activation_token":sys.argv[3]}))' "$CUSTOMER_EMAIL" "$LICENSE_KEY" "$ACTIVATION_TOKEN")"
  TEMP_STATE_FILE="$STATE_FILE.tmp"
  python3 - "$TEMP_STATE_FILE" "$CUSTOMER_EMAIL" "$ACTIVATION_TOKEN" <<'PY'
import json
import os
import sys

state_path, email, activation_token = sys.argv[1:]
with open(state_path, "w", encoding="utf-8") as state_file:
    json.dump({"email": email, "activation_token": activation_token}, state_file)
    state_file.flush()
    os.fsync(state_file.fileno())
PY
  chmod 600 "$TEMP_STATE_FILE"
  HTTP_STATUS="$(post_api "/licenses/activate" "$PAYLOAD")"
  if [[ "$HTTP_STATUS" != "200" ]]; then
    rm -f "$TEMP_STATE_FILE"
    show_failure
  fi
  mv -f "$TEMP_STATE_FILE" "$STATE_FILE"
  echo "License activated and saved for this server."
fi

echo "1 - Execute theme installer"
echo "2 - Exit"
read -rp "Choose an option: " CHOICE

case "$CHOICE" in
  1)
    echo "Executing installer..."
    bash -c "$INSTALLER_COMMAND"
    ;;
  2)
    echo "Cancelled."
    ;;
  *)
    echo "Invalid option." >&2
    exit 1
    ;;
esac
