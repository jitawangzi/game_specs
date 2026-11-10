param([string]$EngineRoot='.ai-sop')
$ErrorActionPreference='Stop'
$engine=$ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($EngineRoot)
foreach($name in @('review-delivery-batch','review-delivery','review-finalization','review-quality','pack-review-evidence','review-incremental','doc-script-contract')){
    Write-Output "RUN: $name"
    & pwsh -NoProfile -File (Join-Path $engine "scripts/tests/$name.tests.ps1")
    if($LASTEXITCODE -ne 0){throw "FAILED: $name"}
}
Write-Output 'PASS: seven delivery/finalization and compatibility suites'
