param([Parameter(Mandatory)][string]$Workspace,[ValidateSet('Schema','Export')][string]$Mode)
$ErrorActionPreference='Stop'
$feature='ServerArchitectureAndAgentReadiness'
$id='PAYMENT-TRIAL-GIT-ENV-001'
$featureRoot=Join-Path $Workspace ".ai-workspace/specs/features/$feature"
$path=Join-Path $featureRoot "findings/$id.json"
$schema=Join-Path $Workspace '.ai-sop/schemas/finding.schema.json'
$raw=[IO.File]::ReadAllText($path)
if(-not (Test-Json -Json $raw -SchemaFile $schema -ErrorAction Stop)){throw 'CURRENT_SCHEMA_INVALID'}
$f=$raw|ConvertFrom-Json
if($Mode -eq 'Schema'){
    $tokens=$null;$errors=$null
    [Management.Automation.Language.Parser]::ParseFile($PSCommandPath,[ref]$tokens,[ref]$errors)|Out-Null
    if($errors.Count){throw 'VALIDATION_SCRIPT_SYNTAX_INVALID'}
    Write-Output 'SCHEMA_PASS: current finding validates against installed schema; verifier parses'
    return
}
# 保留并验证真实旧反例，既不修补旧文件，也不把旧观察改写成成功。
$before=[IO.File]::ReadAllText((Join-Path $PSScriptRoot 'before-finding.json'))
if(Test-Json -Json $before -SchemaFile $schema -ErrorAction SilentlyContinue){throw 'OLD_INVALID_RECORD_NOT_REPRODUCED'}
$old=Get-Content -LiteralPath (Join-Path $PSScriptRoot 'before-review.json') -Raw|ConvertFrom-Json
if($old.findingCoverage -ne 'INCOMPLETE' -or @($old.findings|Where-Object id -eq $id).Count -or
    -not @($old.diagnostics|Where-Object {$_ -like "FINDING_UNREADABLE: *$id.json"}).Count){throw 'OLD_EXPORT_COUNTEREXAMPLE_MISSING'}
$report=& (Join-Path $Workspace '.ai-sop/scripts/export-review.ps1') -WorkspacePath $Workspace -Feature $feature -TaskId payment-finding-schema-repair -Scope @('.ai-workspace/scripts/run-payment-sensitivity.ps1') -CheckCurrent
$report|Set-Content -LiteralPath (Join-Path $PSScriptRoot 'after-review.json')
$j=$report|ConvertFrom-Json
$target=@($j.findings|Where-Object id -eq $id)
if($target.Count -ne 1 -or $j.findingCoverage -ne 'DECLARED_PATH_SCOPE_ONLY' -or @($j.diagnostics|Where-Object {$_ -like 'FINDING_*'}).Count){throw 'FINDING_EXPORT_INCOMPLETE'}
$entry=$target[0]
$expectedRuns=@('f1326e020dec4f148058139c11417192','99ebcd75008b4fdea4967ef07b24af84')
if($entry.declaredStatus -ne 'CLOSED' -or $entry.repair.feature -ne $feature -or $entry.repair.taskId -ne 'payment-trial-git-isolation' -or
    @($entry.repair.commits).Count -ne 1 -or $entry.repair.commits[0] -cne '5db14a3057207ec2c5e5990ea60bb4ab4809b8cb' -or
    @($entry.repair.regressionRunIds).Count -ne 2 -or @($expectedRuns|Where-Object {$_ -notin $entry.repair.regressionRunIds}).Count -or
    $entry.closure.result -ne 'PASS' -or $entry.closure.evidence -cne 'tasks/payment-trial-git-isolation/validation.md'){throw 'CLOSURE_EXPORT_INCORRECT'}
$repair=Get-Content -LiteralPath (Join-Path $featureRoot 'tasks/payment-trial-git-isolation/task.json') -Raw|ConvertFrom-Json
foreach($runId in $expectedRuns){
    $run=@($repair.verifications|Where-Object runId -eq $runId)
    if($run.Count -ne 1 -or $run[0].outcome -ne 'PASSED' -or $run[0].exitCode -ne 0 -or -not $run[0].inputsStable -or $run[0].inputDigest -cne $f.closure.inputDigest){throw "REGRESSION_REFERENCE_INVALID: $runId"}
}
if(-not [IO.File]::Exists((Join-Path $featureRoot $entry.closure.evidence)) -or -not [IO.File]::Exists((Join-Path $featureRoot 'tasks/payment-trial-git-isolation/review.md'))){throw 'CLOSURE_EVIDENCE_MISSING'}
@{schemaValid=$true;beforeCoverage=$old.findingCoverage;beforeTargetCount=0;afterCoverage=$j.findingCoverage;afterTargetCount=$target.Count;regressionRunIds=$expectedRuns;closureEvidence=$entry.closure.evidence;findingDiagnostics=@($j.diagnostics|Where-Object {$_ -like 'FINDING_*'});scope='Record structure and actual exporter only; historical Git/Maven results referenced, not reexecuted'}|ConvertTo-Json -Depth 5|Set-Content -LiteralPath (Join-Path $PSScriptRoot 'verification-result.json')
Write-Output 'FINDING_EXPORT_PASS: schema valid; target included once; complete declared path scope; original regression references verified'
