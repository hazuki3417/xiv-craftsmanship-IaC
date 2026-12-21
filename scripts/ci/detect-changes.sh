#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../.."
command -v jq >/dev/null || { echo 'Required command not found: jq' >&2; exit 1; }
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
case $# in
  0) force=true; : > "$tmp/all" ;;
  2)
    force=false
    base=$(git rev-parse --verify --end-of-options "$1^{commit}")
    head=$(git rev-parse --verify --end-of-options "$2^{commit}")
    merge_base=$(git merge-base "$base" "$head")
    git diff --no-renames --name-only -z "$merge_base" "$head" -- > "$tmp/all"
    ;;
  *) echo 'Usage: bash scripts/ci/detect-changes.sh [base-ref head-ref]' >&2; exit 2 ;;
esac
jq -ce -n --slurpfile config .github/config/path-filters.json --argjson force "$force" \
  --rawfile all "$tmp/all" '
  def paths: split("\u0000") | map(select(length > 0));
  def patterns: type == "array" and all(.[]; type == "string" and length > 0);
  def matches($rules): . as $path | any($rules[]; . as $rule | $path | test($rule));
  def selected($rule): matches($rule.include) and (matches($rule.exclude) | not);
  (if ($config | length) != 1 then error("Expected one configuration") else $config[0] end) as $c
  | ($c | del(.all, .ignored) | to_entries) as $checks
  | ["deployment-validation","release-workflow-validation","terraform-validation"] as $required
  | if (($c.all | patterns) and ($c.ignored | patterns) and
        ([$checks[].key] | sort) == $required and
        all($checks[]; (.value.include | patterns) and (.value.exclude | patterns)))
    then . else error("Invalid filter configuration") end
  | [$c.all[], $c.ignored[], ($checks[].value | .include[], .exclude[])] as $rules
  | reduce $rules[] as $rule (true; ("" | test($rule)) as $valid | .)
  | ($all | paths) as $changed
  | ($changed | map(select((matches($c.ignored) or matches($c.all) or
       (. as $path | any($checks[]; .value as $r | $path | selected($r)))) | not))) as $unknown
  | ($force or ($changed | length == 0) or ($unknown | length > 0) or any($changed[]; matches($c.all))) as $full
  | {unknown: $unknown}
    + (reduce $checks[] as $check ({}; .[$check.key] = ($full or any($changed[]; selected($check.value)))))'
