#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/.github/config" "$tmp/scripts/ci" "$tmp/terraform/production"
cp "$root/.github/config/path-filters.json" "$tmp/.github/config/"
cp "$root/scripts/ci/"{detect-changes,check-gate-results}.sh "$tmp/scripts/ci/"
printf 'terraform {}\n' > "$tmp/terraform/production/existing.tf"
cd "$tmp"
git init -q
git config user.name 'CI regression test'
git config user.email 'ci@example.invalid'
git add .
git commit -qm base
base=$(git rev-parse HEAD)

reset_case() {
  git reset --hard -q "$base"
  git clean -fdq
}
assert_plan() {
  local label=$1 assertion=$2 plan
  plan=$(bash scripts/ci/detect-changes.sh "$base" HEAD)
  if ! jq -e "$assertion" <<< "$plan" >/dev/null; then
    printf 'Unexpected plan for %s: %s\n' "$label" "$plan" >&2
    exit 1
  fi
  printf 'PASS: %s\n' "$label"
}
check() {
  local file=$1 assertion=$2
  reset_case
  mkdir -p "$(dirname "$file")"
  printf '\n' >> "$file"
  git add -- "$file"
  git commit -qm case
  assert_plan "$file" "$assertion"
}
all='del(.unknown) | all(. == true)'
none='del(.unknown) | all(. == false)'
terraform='."terraform-validation" and (."deployment-validation"|not) and (."release-workflow-validation"|not)'
deployment='."deployment-validation" and (."terraform-validation"|not) and (."release-workflow-validation"|not)'
release='."release-workflow-validation" and (."deployment-validation"|not) and (."terraform-validation"|not)'
check terraform/bootstrap/versions.tf "$terraform"
check terraform/production/.terraform.lock.hcl "$terraform"
check 'terraform/production/templates/cloud init.sh' "$terraform"
check devbox.json "$terraform"
check devbox.lock "$terraform"
check deployment/compose.yaml "$deployment"
check deployment/.env.example "$deployment"
check .github/scripts/release-state.sh "$release"
check README.md "$none"
check docs/operations/release-deployment.md "$none"
check terraform/production/README.md "$none"
check deployment/README.md "$none"
check .github/workflows/quality-gate.yml "$all"
check .github/workflows/production-deployment.yml "$all"
check .github/workflows/dependabot-policy.yml "$all"
check .github/dependabot.yml "$all"
check .github/config/path-filters.json "$all"
check scripts/ci/dependabot-policy.jq "$all"
check mystery.txt '(.unknown == ["mystery.txt"]) and (del(.unknown) | all(. == true))'
reset_case
git rm -q terraform/production/existing.tf
git commit -qm deletion
assert_plan deletion "$terraform"
reset_case
mkdir -p deployment
git mv terraform/production/existing.tf deployment/moved.tf
git commit -qm rename
assert_plan rename '."deployment-validation" and ."terraform-validation" and (."release-workflow-validation"|not)'
reset_case
assert_plan empty-diff "$all"
if bash scripts/ci/detect-changes.sh invalid-ref HEAD; then exit 1; fi
printf '{invalid' > .github/config/path-filters.json
if bash scripts/ci/detect-changes.sh; then exit 1; fi
reset_case
jq 'del(."terraform-validation")' .github/config/path-filters.json > bad.json
mv bad.json .github/config/path-filters.json
if bash scripts/ci/detect-changes.sh; then exit 1; fi
reset_case
jq '.all=["["]' .github/config/path-filters.json > bad.json
mv bad.json .github/config/path-filters.json
if bash scripts/ci/detect-changes.sh; then exit 1; fi
reset_case
bash scripts/ci/detect-changes.sh > plan.json
jq -e "$all" plan.json >/dev/null
jq '{detect:{result:"success"}} + (del(.unknown)|map_values({result:"success"}))' plan.json > needs.json
bash scripts/ci/check-gate-results.sh plan.json needs.json
for result in skipped failure cancelled; do
  jq --arg result "$result" '."terraform-validation".result=$result' needs.json > bad.json
  if bash scripts/ci/check-gate-results.sh plan.json bad.json; then exit 1; fi
done
jq '.detect.result="failure"' needs.json > bad.json
if bash scripts/ci/check-gate-results.sh plan.json bad.json; then exit 1; fi
jq 'del(."terraform-validation")' needs.json > bad.json
if bash scripts/ci/check-gate-results.sh plan.json bad.json; then exit 1; fi
jq '."terraform-validation"=false' plan.json > skip.json
if bash scripts/ci/check-gate-results.sh skip.json needs.json; then exit 1; fi
jq '."terraform-validation".result="skipped"' needs.json > skip-needs.json
bash scripts/ci/check-gate-results.sh skip.json skip-needs.json
jq '."terraform-validation"="false"' plan.json > bad.json
if bash scripts/ci/check-gate-results.sh bad.json needs.json; then exit 1; fi
printf 'PASS: manual plan and gate aggregation\n'
