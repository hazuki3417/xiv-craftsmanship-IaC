#!/usr/bin/env bash
set -euo pipefail
command_id=$1
instance_id=$2
deadline=$((SECONDS + 3450))
while (( SECONDS < deadline )); do
  if result=$(aws ssm get-command-invocation --command-id "$command_id" \
    --instance-id "$instance_id" --output json 2>ssm-error.log); then
    status=$(jq -r '.Status' <<<"$result")
    case "$status" in
      Success)
        echo "SSM command succeeded: $command_id"
        exit 0
        ;;
      Pending|InProgress|Delayed|Cancelling)
        ;;
      *)
        echo "SSM command ended with status $status: $command_id" >&2
        # Avoid printing remote output that may contain runtime configuration.
        exit 1
        ;;
    esac
  elif ! grep -q 'InvocationDoesNotExist' ssm-error.log; then
    echo "Could not query SSM invocation: $command_id" >&2
    exit 1
  fi
  sleep 10
done
echo "SSM wait timed out: $command_id; inspect invocation before retrying." >&2
exit 1
