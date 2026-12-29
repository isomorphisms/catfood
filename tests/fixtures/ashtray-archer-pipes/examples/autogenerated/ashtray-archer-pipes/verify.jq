# The admitted spec and parameter file live outside the runner's copy.
$spec[0] as $plan | $bindings[0] as $inputs |
[ $plan.stages[] | { name, kind, cwd, argv: [ .argv[] |
  if startswith("{{") then $inputs[.[2:-2]] else . end ] } ] as $expected |
.schema_version == 1 and .pipeline == "ashtray-offline" and
.execution_mode == "exploratory" and .qualified_operation == false and
.repository_commit == $commit and .pipeline_sha256 == $digest and
.status == "PASS" and .parameters == $inputs and
(.stages | map({name, kind, cwd, argv})) == $expected and
(.stages | map(.name)) == ["amazon-link","abe-link","indeed-url","indeed-audit","jobicy-status","jobicy-exact","vin-fixture","amazon-jobs","aa-help"] and
(.stages | map(.index)) == [1,2,3,4,5,6,7,8,9] and
all(.stages[]; .exit_code == 0 and (.stdout_sha256|test("^[a-f0-9]{64}$")) and (.stderr_sha256|test("^[a-f0-9]{64}$")))
