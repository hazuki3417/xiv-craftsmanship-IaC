#!/bin/sh
# Executed by the PostgreSQL entrypoint after the image's init.sh.
set -e
touch "$PGDATA/.seed-complete"
