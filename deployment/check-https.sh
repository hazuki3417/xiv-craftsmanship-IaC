#!/usr/bin/env bash
set -euo pipefail
domain=$1
python3 - "$domain" <<'PY'
import re, sys
if not re.fullmatch(r"(?=.{1,253}$)(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?", sys.argv[1]):
    sys.exit("Invalid public hostname")
PY

# Check public DNS, TLS and the Web entry point without accepting redirects.
# A transient network error gets two retries before reporting a failure.
for attempt in 1 2 3; do
  if result=$(curl --proto '=https' --silent --show-error --connect-timeout 5 \
      --max-time 20 --output /dev/null --write-out '%{http_code} %{time_total}' \
      "https://$domain/"); then
    read -r code duration <<<"$result"
    if [[ "$code" == 200 ]]; then
      printf 'HTTPS healthy: %s HTTP %s (%ss)\n' "$domain" "$code" "$duration"
      exit 0
    fi
    echo "Unexpected HTTP status: $code" >&2
  fi
  if [[ "$attempt" != 3 ]]; then sleep 10; fi
done
echo "HTTPS check failed: $domain" >&2
exit 1
