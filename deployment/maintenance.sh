#!/usr/bin/env bash
set -euo pipefail
umask 077

ROOT=/opt/xiv-craftsmanship
die() { echo "$*" >&2; exit 1; }
valid_id() { [[ "$1" =~ ^[a-zA-Z0-9][a-zA-Z0-9._-]{0,79}$ ]]; }

[[ $EUID -eq 0 ]] || die "Run as root."
[[ -d "$ROOT/releases" ]] || die "No release directory."
exec 9>"$ROOT/deploy.lock"
flock -n 9 || die "Deployment or maintenance is running."
[[ ! -e "$ROOT/pending" ]] || die "Pending deployment; recover first."
[[ -f "$ROOT/state" ]] || die "No committed release."
read -r current previous extra < "$ROOT/state" || die "Invalid state."
[[ -z "$extra" ]] && valid_id "$current" || die "Invalid state."
[[ "$previous" == - ]] || valid_id "$previous" || die "Invalid previous release."
[[ -d "$ROOT/releases/$current" && ! -L "$ROOT/releases/$current" ]] || die "Current release missing."
[[ "$previous" == - ]] || [[ -d "$ROOT/releases/$previous" && ! -L "$ROOT/releases/$previous" ]] || die "Previous release missing."

case "${1:-}" in
  list)
    [[ $# -eq 1 ]] || die "Usage: maintenance.sh list"
    printf 'Current: %s\nPrevious: %s\n' "$current" "$previous"
    echo "Disk usage:"
    df -h "$ROOT"
    docker system df
    echo "Unprotected release directories (review before removal):"
    for dir in "$ROOT/releases/"*; do
      [[ -d "$dir" && ! -L "$dir" ]] || continue
      id=${dir##*/}
      valid_id "$id" || continue
      [[ "$id" != "$current" && "$id" != "$previous" ]] || continue
      printf '%s\n' "$id"
    done
    ;;
  remove-release)
    [[ $# -eq 2 ]] || die "Usage: maintenance.sh remove-release RELEASE_ID"
    id=$2
    valid_id "$id" || die "Invalid release ID."
    [[ "$id" != "$current" && "$id" != "$previous" ]] || die "Protected release."
    dir="$ROOT/releases/$id"
    [[ -d "$dir" && ! -L "$dir" ]] || die "Release missing or unsafe."
    rm -rf -- "$dir"
    echo "Removed release: $id"
    ;;
  *)
    die "Usage: maintenance.sh {list|remove-release RELEASE_ID}"
    ;;
esac
