# Input: fetch-metadata updated-dependencies-json; $files[0]: PR file list.
def parse($pattern):
  if type == "string" then ([capture($pattern)] | .[0]) else null end;
def version:
  parse("^v?(?<major>[1-9][0-9]*)\\.(?<minor>0|[1-9][0-9]*)\\.(?<patch>0|[1-9][0-9]*)$");
def greater($old):
  (length > ($old | length)) or (length == ($old | length) and . > $old);
def compatible:
  . as $dep |
    ($dep.prevVersion | version) as $old | ($dep.newVersion | version) as $new |
    $old != null and $new != null and $old.major == $new.major and
    (if $old.minor == $new.minor then
       $dep.updateType == "version-update:semver-patch" and ($new.patch | greater($old.patch))
     else
       $dep.updateType == "version-update:semver-minor" and ($new.minor | greater($old.minor))
     end);
def known_dependency:
  type == "object" and (.dependencyName | type == "string" and length > 0) and
  (.dependencyType == "direct:production" or .dependencyType == "direct:development") and
  .maintainerChanges == false;
def changed_lines($prefix):
  [.patch | split("\n")[] | select(startswith($prefix)) | .[1:]];
def complete_patch:
  .status == "modified" and (.patch | type == "string") and
  (.additions | type == "number" and . > 0) and .additions == .deletions and
  ((changed_lines("+") | length) == .additions) and
  ((changed_lines("-") | length) == .deletions);
def action_ref:
  parse("^(?<prefix>[ \\t]*(?:- )?uses:[ \\t]*)(?<name>[A-Za-z0-9_.-]+/[A-Za-z0-9_./-]+)@(?<sha>[0-9a-f]{40})[ \\t]*(?:#.*)?$");
def action_file($names):
  if complete_patch and
    (.filename | test("^\\.github/(workflows/[^/]+\\.ya?ml|actions/.+/action\\.ya?ml)$")) and
    .filename != ".github/workflows/dependabot-policy.yml" then
    (changed_lines("-") | map(action_ref)) as $old |
    (changed_lines("+") | map(action_ref)) as $new |
    all(range(0; $old | length); . as $i |
      $old[$i] != null and $new[$i] != null and
      $old[$i].prefix == $new[$i].prefix and $old[$i].name == $new[$i].name and
      $old[$i].sha != $new[$i].sha and ($names | index($old[$i].name) != null))
  else false end;
# Require the updated Action reference to appear in a workflow executed by the quality gate.
def validated_action($name):
  .filename as $path |
  (($name == "actions/checkout" and ($path | IN(
       ".github/workflows/quality-gate.yml",
       ".github/workflows/terraform-validation.yml",
       ".github/workflows/deployment-validation.yml",
       ".github/workflows/release-workflow-validation.yml")))
     or ($name == "actions/setup-go" and $path == ".github/workflows/release-workflow-validation.yml")
     or ($name == "hashicorp/setup-terraform" and $path == ".github/workflows/terraform-validation.yml")) and
  (changed_lines("+") | map(action_ref) | any(.[]; .name == $name));
. as $deps | $files[0] as $changed |
if ($deps | type != "array" or length == 0) or ($changed | type != "array" or length == 0) then false
elif ($deps | all(.[]; known_dependency and .packageEcosystem == "github_actions" and .directory == "/" and (.dependencyName | IN("actions/checkout", "actions/setup-go", "hashicorp/setup-terraform")) and compatible)) then
  ($deps | map(.dependencyName) | unique) as $names |
  ($changed | all(.[]; action_file($names))) and
  (($changed | map(changed_lines("+") | map(action_ref) | map(.name)) | add | unique) == $names) and
  all($names[]; . as $name | $changed | any(.[]; validated_action($name)))
else false end
