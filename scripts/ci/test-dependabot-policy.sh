#!/usr/bin/env bash
set -euo pipefail

policy="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/dependabot-policy.jq"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
count=0

check() {
  local name=$1 expected=$2 deps=$3 files=$4 actual
  printf '%s\n' "$files" > "$tmp/files.json"
  actual=$(jq -c --slurpfile files "$tmp/files.json" -f "$policy" <<< "$deps")
  if [[ "$actual" != "$expected" ]]; then
    printf 'FAIL: %s (expected %s, got %s)\n' "$name" "$expected" "$actual" >&2
    exit 1
  fi
  count=$((count + 1))
  printf 'PASS: %s\n' "$name"
}

actions='[{"dependencyName":"actions/checkout","dependencyType":"direct:production","packageEcosystem":"github_actions","directory":"/","maintainerChanges":false,"updateType":"version-update:semver-patch","prevVersion":"4.39.5","newVersion":"4.39.6"}]'
printf -v old_sha '%040d' 1
printf -v new_sha '%040d' 2
action_files() {
  local name=${1:-actions/checkout} path=${2:-.github/workflows/terraform-validation.yml}
  local target=${3:-$name} ref=${4:-$new_sha} patch
  printf -v patch '@@ -1 +1 @@\n-        uses: %s@%s # v4.39.5\n+        uses: %s@%s # v4.39.6' "$name" "$old_sha" "$target" "$ref"
  jq -cn --arg path "$path" --arg patch "$patch" '[{filename:$path,status:"modified",additions:1,deletions:1,patch:$patch}]'
}
check 'Actions patch' true "$actions" "$(action_files)"
check 'Actions minor with v prefix' true "$(jq -c '.[0] |= (.prevVersion="v4.39.5" | .newVersion="v4.40.0" | .updateType="version-update:semver-minor")' <<< "$actions")" "$(action_files)"
check 'Actions major' false "$(jq -c '.[0] |= (.newVersion="5.0.0" | .updateType="version-update:semver-major")' <<< "$actions")" "$(action_files)"
check 'Actions non-SHA reference' false "$actions" "$(action_files actions/checkout .github/workflows/terraform-validation.yml actions/checkout v4.39.6)"
check 'Actions changed source' false "$actions" "$(action_files actions/checkout .github/workflows/terraform-validation.yml other/action)"
check 'Actions policy workflow' false "$actions" "$(action_files actions/checkout .github/workflows/dependabot-policy.yml)"
check 'Actions policy dependency' false "$(jq -c '.[0].dependencyName="dependabot/fetch-metadata"' <<< "$actions")" "$(action_files dependabot/fetch-metadata)"
check 'Actions additional metadata without diff' false "$(jq -c '. + [.[0] | .dependencyName="other/action"]' <<< "$actions")" "$(action_files)"
check 'Actions composite without CI reference' false "$actions" "$(action_files actions/checkout .github/actions/setup-project/action.yml)"
check 'Actions production-only reference' false "$actions" "$(action_files actions/checkout .github/workflows/production-deployment.yml)"
check 'Actions mixed CI and production refs' true "$actions" "$(jq -cn --argjson ci "$(action_files)" --argjson prod "$(action_files actions/checkout .github/workflows/production-deployment.yml)" '$ci+$prod')"
check 'Actions missing patch' false "$actions" "$(action_files | jq -c '.[0].patch=null')"

check 'empty metadata' false '[]' "$(action_files)"
check 'empty files' false "$actions" '[]'
check 'Actions 0.x' false "$(jq -c '.[0] |= (.prevVersion="0.4.1" | .newVersion="0.4.2")' <<< "$actions")" "$(action_files)"
check 'Actions prerelease' false "$(jq -c '.[0].newVersion="4.39.6-beta"' <<< "$actions")" "$(action_files)"
check 'Actions downgrade' false "$(jq -c '.[0].newVersion="4.39.4"' <<< "$actions")" "$(action_files)"
check 'Actions indirect' false "$(jq -c '.[0].dependencyType="indirect"' <<< "$actions")" "$(action_files)"
check 'Actions maintainer change' false "$(jq -c '.[0].maintainerChanges=true' <<< "$actions")" "$(action_files)"
check 'Actions incomplete patch' false "$actions" "$(action_files | jq -c '.[0].additions=2')"
check 'Actions extra file' false "$actions" "$(action_files | jq -c '. + [{filename:"README.md",status:"modified"}]')"
check 'Actions AWS credentials' false "$(jq -c '.[0].dependencyName="aws-actions/configure-aws-credentials"' <<< "$actions")" "$(action_files aws-actions/configure-aws-credentials .github/workflows/production-deployment.yml)"
check 'Actions setup-go' true "$(jq -c '.[0].dependencyName="actions/setup-go"' <<< "$actions")" "$(action_files actions/setup-go .github/workflows/release-workflow-validation.yml)"
check 'Actions setup-terraform' true "$(jq -c '.[0].dependencyName="hashicorp/setup-terraform"' <<< "$actions")" "$(action_files hashicorp/setup-terraform)"
go_dep=$(jq -c '.[0].dependencyName="actions/setup-go"' <<< "$actions")
check 'Actions grouped updates' true "$(jq -cn --argjson a "$actions" --argjson b "$go_dep" '$a+$b')" "$(jq -cn --argjson a "$(action_files)" --argjson b "$(action_files actions/setup-go .github/workflows/release-workflow-validation.yml)" '$a+$b')"
check 'Actions unknown dependency' false "$(jq -c '.[0].dependencyName="other/action"' <<< "$actions")" "$(action_files other/action)"
terraform=$(jq -c '.[0] |= (.dependencyName="hashicorp/aws" | .packageEcosystem="terraform" | .directory="/terraform/production")' <<< "$actions")
check 'Terraform provider patch' false "$terraform" '[{"filename":"terraform/production/.terraform.lock.hcl","status":"modified"}]'
check 'mixed ecosystems' false "$(jq -cn --argjson a "$terraform" --argjson b "$actions" '$a+$b')" "$(action_files)"
printf '%s policy cases passed\n' "$count"
