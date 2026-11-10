#requires -Version 7.0
param([string]$EngineRoot='.ai-sop')
$ErrorActionPreference='Stop'
$engine=$ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($EngineRoot)
foreach($suite in @('pack-review-evidence','run-all-tests','doc-script-contract')){
    Write-Output "RUN: $suite"
    & pwsh -NoProfile -File (Join-Path $engine "scripts/tests/$suite.tests.ps1")
    if($LASTEXITCODE -ne 0){throw "FAILED: $suite exit=$LASTEXITCODE"}
}
Write-Output 'PASS: three delivery/scheduling contract suites'
