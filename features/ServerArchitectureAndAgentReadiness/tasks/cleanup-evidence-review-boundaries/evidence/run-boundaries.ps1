#requires -Version 7.0
param([string]$EngineRoot='.ai-sop')
$ErrorActionPreference='Stop'
$engine=$ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($EngineRoot)
foreach($suite in @('owned-process','owned-process-drain','pack-review-evidence','hidden-process-upgrade')){
    Write-Output "RUN: $suite"
    & pwsh -NoProfile -File (Join-Path $engine "scripts/tests/$suite.tests.ps1")
    if($LASTEXITCODE -ne 0){throw "FAILED: $suite exit=$LASTEXITCODE"}
}
Write-Output 'PASS: 4 installed/clean-checkout boundary suites'
