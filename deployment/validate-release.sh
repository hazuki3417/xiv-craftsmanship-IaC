#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
unset CADDY_IMAGE WEB_IMAGE API_IMAGE DB_IMAGE DOMAIN_NAME DB_PASSWORD
unset COMPOSE_FILE COMPOSE_PROJECT_NAME COMPOSE_PROFILES COMPOSE_ENV_FILES COMPOSE_DISABLE_ENV_FILE

# Parse the resolved Compose model, without printing credentials.
docker compose --project-name xiv-craftsmanship --env-file .env -f compose.yaml config --format json | python3 -c '
import json, re, sys
model = json.load(sys.stdin)
services = model["services"]
expected = {
    "caddy": "docker.io/library/caddy",
    "web": "ghcr.io/hazuki3417/xiv-craftsmanship-web",
    "api": "ghcr.io/hazuki3417/xiv-craftsmanship-api",
    "db": "ghcr.io/hazuki3417/xiv-craftsmanship-db",
}
if set(services) != set(expected):
    sys.exit("Unexpected Compose service set")
for name, repo in expected.items():
    image = services[name]["image"]
    if not re.fullmatch(re.escape(repo) + r"@sha256:[0-9a-f]{64}", image):
        sys.exit(f"{name}: expected repository and sha256 digest")
    if not sys.argv[1] and image.endswith("0" * 64):
        sys.exit(f"{name}: replace placeholder digest")
    if name != "caddy" and services[name].get("ports"):
        sys.exit(f"{name}: public ports are forbidden")
domain = services["caddy"]["environment"]["DOMAIN_NAME"]
if not re.fullmatch(r"(?=.{1,253}$)(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?", domain):
    sys.exit("DOMAIN_NAME must be a lowercase public DNS hostname")
password = services["db"]["environment"]["POSTGRES_PASSWORD"]
if not sys.argv[1] and not re.fullmatch(r"[0-9a-f]{32,128}", password):
    sys.exit("DB_PASSWORD must be random lowercase hex (32–128 characters)")
if services["api"]["environment"]["POSTGRE_SQL_PASSWORD"] != password:
    sys.exit("DB/API passwords do not match")
' "${VALIDATE_EXAMPLE:-}"
