#!/usr/bin/env bash
set -Eeuo pipefail
umask 077

ROOT=/opt/xiv-craftsmanship
PROJECT=xiv-craftsmanship
WAIT_SECONDS=900
STATE="$ROOT/state"
PENDING="$ROOT/pending"
SUSPENDED="$ROOT/suspended"

die() { echo "$*" >&2; exit 1; }
valid_id() { [[ "$1" =~ ^[a-zA-Z0-9][a-zA-Z0-9._-]{0,79}$ ]]; }
release_dir() { printf '%s/releases/%s\n' "$ROOT" "$1"; }

[[ $EUID -eq 0 ]] || die "Run as root."
install -d -m 0700 "$ROOT" "$ROOT/releases"
exec 9>"$ROOT/deploy.lock"
flock -n 9 || die "Another deployment is running."

# Use only the saved release environment, never caller overrides.
unset CADDY_IMAGE WEB_IMAGE API_IMAGE DB_IMAGE DOMAIN_NAME DB_PASSWORD VALIDATE_EXAMPLE
unset COMPOSE_FILE COMPOSE_PROJECT_NAME COMPOSE_PROFILES COMPOSE_ENV_FILES COMPOSE_DISABLE_ENV_FILE

compose() {
  local dir=$1
  shift
  docker compose --project-name "$PROJECT" --project-directory "$dir" \
    --env-file "$dir/.env" -f "$dir/compose.yaml" "$@"
}

current=-
previous=-
if [[ -f "$STATE" ]]; then
  read -r current previous extra < "$STATE" || die "Invalid release state."
  [[ -z "$extra" ]] || die "Invalid release state."
  valid_id "$current" || die "Invalid current release."
  [[ "$previous" == - ]] || valid_id "$previous" || die "Invalid previous release."
  [[ -d "$(release_dir "$current")" ]] || die "Current release missing."
  [[ "$previous" == - || -d "$(release_dir "$previous")" ]] || die "Previous release missing."
fi

validate() {
  local dir
  dir=$(release_dir "$1")
  bash "$dir/validate-release.sh" || return 1
}

pull_release() {
  local dir
  dir=$(release_dir "$1")
  compose "$dir" pull || return 1
}

# Keep named Caddy volumes; remove only the DB container's anonymous volume.
stop_release() {
  local dir
  dir=$(release_dir "$1")
  compose "$dir" stop || return 1
  compose "$dir" rm -f -v db || return 1
  compose "$dir" down --remove-orphans || return 1
}

wait_https() {
  local dir domain
  dir=$1
  domain=$(compose "$dir" config --format json | python3 -c 'import json,sys; print(json.load(sys.stdin)["services"]["caddy"]["environment"]["DOMAIN_NAME"])') || return 1
  # Exercise the real reverse proxy and TLS with normal certificate verification.
  # DNS must already point at this host for public ACME issuance.
  local attempt status
  for ((attempt=1; attempt<=36; attempt++)); do
    if status=$(curl --fail --silent --show-error --noproxy '*' --max-time 10 \
      --resolve "$domain:443:127.0.0.1" --output /dev/null --write-out '%{http_code}' "https://$domain/") && [[ "$status" == 200 ]]; then
      return 0
    fi
    sleep 5
  done
  return 1
}

start_release() {
  local dir
  dir=$(release_dir "$1")
  if [[ -e "$SUSPENDED" ]]; then
    # Start only private services. Do not publish a release until resume.
    compose "$dir" up -d --pull never --wait --wait-timeout "$WAIT_SECONDS" db api web || return 1
    caddy_stopped "$dir" || return 1
    echo "Private services healthy; publication remains suspended."
    return 0
  fi
  compose "$dir" up -d --pull never --wait --wait-timeout "$WAIT_SECONDS" || return 1
  wait_https "$dir"
}

# A stopped or absent Caddy is expected while publication is suspended.
caddy_stopped() {
  local dir=$1 ids id state
  ids=$(compose "$dir" ps --all --quiet caddy) || return 1
  while IFS= read -r id; do
    [[ -n "$id" ]] || continue
    state=$(docker inspect --format '{{.State.Running}} {{.State.Restarting}}' "$id") || return 1
    [[ "$state" == 'false false' ]] || return 1
  done <<< "$ids"
}

stop_caddy() {
  local dir=$1 ids
  ids=$(compose "$dir" ps --all --quiet caddy) || return 1
  if [[ -n "$ids" ]]; then
    compose "$dir" stop caddy || return 1
  fi
  caddy_stopped "$dir"
}

require_committed_release() {
  [[ ! -e "$PENDING" ]] || die "Interrupted deployment; run recover first."
  [[ "$current" != - ]] || die "No committed release."
}

suspend_publication() {
  require_committed_release
  # Record the intended state before stopping, so failure or interruption
  # cannot allow a subsequent deployment to start Caddy automatically.
  : > "$SUSPENDED"
  stop_caddy "$(release_dir "$current")" || die "Cannot confirm Caddy stopped; suspension marker retained. Inspect and retry suspend."
  echo "Publication suspended."
}

resume_cleanup() {
  local result=$?
  trap - EXIT
  if [[ -e "$SUSPENDED" ]]; then
    if ! stop_caddy "$(release_dir "$current")"; then
      echo "Cannot confirm Caddy stopped; inspect the host and retry suspend." >&2
      result=1
    fi
    echo "Suspension marker retained." >&2
  fi
  exit "$result"
}

resume_publication() {
  require_committed_release
  local dir
  dir=$(release_dir "$current")
  if [[ ! -e "$SUSPENDED" ]]; then
    wait_https "$dir" || die "No suspension recorded and HTTPS check failed; inspect the host."
    echo "Publication already resumed."
    return 0
  fi
  # A suspended deployment may not have a Caddy container yet. Do not
  # recreate or start its dependencies when publishing the committed release.
  # If start or TLS validation fails (or the script is interrupted), stop
  # Caddy again and retain the marker. Only a successful check clears it.
  trap resume_cleanup EXIT
  trap 'exit 130' INT
  trap 'exit 143' TERM
  compose "$dir" up -d --no-deps --pull never caddy || die "Cannot start Caddy."
  wait_https "$dir" || die "HTTPS check failed."
  rm -f "$SUSPENDED"
  trap - EXIT INT TERM
  echo "Publication resumed."
}

write_state() {
  printf '%s %s\n' "$1" "$2" > "$STATE.tmp" || return 1
  mv -f "$STATE.tmp" "$STATE" || return 1
}

# Recovery uses the last committed release, not a partially applied candidate.
recover() {
  local interrupted extra
  read -r interrupted extra < "$PENDING" || return 1
  [[ -z "$extra" ]] && valid_id "$interrupted" || return 1
  [[ -d "$(release_dir "$interrupted")" ]] || return 1
  stop_release "$interrupted" || return 1
  if [[ "$current" != - ]]; then
    validate "$current" || return 1
    start_release "$current" || return 1
  fi
  rm -f "$PENDING" || return 1
}

switch_release() {
  local target=$1
  if [[ -e "$SUSPENDED" && "$current" != - ]]; then
    stop_caddy "$(release_dir "$current")" || die "Cannot confirm Caddy stopped; inspect and retry suspend."
  fi
  # Validate and obtain every image before taking the running service down.
  validate "$target" || die "Invalid release."
  pull_release "$target" || die "Image pull failed; running release unchanged."
  if [[ "$current" == - ]]; then
    local existing
    existing=$(docker ps -aq --filter "label=com.docker.compose.project=$PROJECT") || die "Cannot inspect existing containers."
    [[ -z "$existing" ]] || die "Unmanaged Compose containers exist; inspect before deploying."
  fi
  printf '%s\n' "$target" > "$PENDING"
  if { [[ "$current" == - ]] || stop_release "$current"; } && start_release "$target"; then
    write_state "$target" "$current" || die "State commit failed; run recover."
    rm -f "$PENDING"
    echo "Deployment successful: $target"
    return 0
  fi
  echo "Deployment failed; restoring committed release." >&2
  if recover; then
    die "Deployment failed; recovery completed (no prior release on first deployment)."
  fi
  die "Recovery failed; pending state retained. Inspect the host and run recover."
}

case "${1:-}" in
  deploy)
    [[ $# -eq 3 ]] || die "Usage: deploy.sh deploy RELEASE_ID BUNDLE_DIR"
    [[ ! -e "$PENDING" ]] || die "Interrupted deployment; run recover first."
    valid_id "$2" || die "Invalid release ID."
    target=$2
    bundle=$3
    dir=$(release_dir "$target")
    [[ ! -e "$dir" ]] || die "Release ID already exists."
    # Store a snapshot of all runtime files, including the private environment.
    staging=$(mktemp -d "$ROOT/releases/.incoming.XXXXXXXX")
    trap 'rm -rf -- "$staging"' EXIT
    for file in compose.yaml Caddyfile db-ready.sh validate-release.sh .env; do
      [[ -f "$bundle/$file" && ! -L "$bundle/$file" ]] || die "Missing or unsafe bundle file: $file"
      install -m 0600 "$bundle/$file" "$staging/$file"
    done
    # PostgreSQL runs as a non-root user and must read the init marker script.
    chmod 0644 "$staging/db-ready.sh" "$staging/Caddyfile"
    mv -T "$staging" "$dir"
    trap - EXIT
    switch_release "$target"
    ;;
  rollback)
    [[ $# -eq 1 ]] || die "Usage: deploy.sh rollback"
    [[ ! -e "$PENDING" ]] || die "Interrupted deployment; run recover first."
    [[ "$previous" != - ]] || die "No previous release."
    switch_release "$previous"
    ;;
  recover)
    [[ $# -eq 1 ]] || die "Usage: deploy.sh recover"
    [[ -f "$PENDING" ]] || die "No interrupted deployment."
    recover || die "Recovery failed; pending state retained."
    echo "Recovery completed."
    ;;
  suspend)
    [[ $# -eq 1 ]] || die "Usage: deploy.sh suspend"
    suspend_publication
    ;;
  resume)
    [[ $# -eq 1 ]] || die "Usage: deploy.sh resume"
    resume_publication
    ;;
  *)
    die "Usage: deploy.sh {deploy RELEASE_ID BUNDLE_DIR|rollback|recover|suspend|resume}"
    ;;
esac
