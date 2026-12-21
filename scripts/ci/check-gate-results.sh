#!/usr/bin/env bash
set -euo pipefail
if (( $# != 2 )); then
  echo 'Usage: bash scripts/ci/check-gate-results.sh <plan.json> <needs.json>' >&2
  exit 2
fi
jq -e -n --slurpfile plans "$1" --slurpfile results "$2" '
  if ($plans | length) != 1 or ($results | length) != 1 then error("Expected one plan and one result") else . end
  | $plans[0] as $p | $results[0] as $r
  | ["deployment-validation","release-workflow-validation","terraform-validation"] as $checks
  | if ($r.detect.result != "success")
       or any($checks[]; . as $k | ($p[$k] | type) != "boolean")
    then error("Missing or invalid detection result") else . end
  | [$checks[] | . as $k | {job:$k,run:$p[$k]}]
  | map(. + {expected:(if .run then "success" else "skipped" end), actual:$r[.job].result})
  | map(select(.expected != .actual))
  | if length == 0 then true else error("Unexpected check results: \(.)") end'
