param([string]$EngineRoot='.ai-sop')
$ErrorActionPreference='Stop'
$engine=$ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($EngineRoot)
foreach($name in @('review-finalization','review-quality','doc-script-contract')){
    Write-Output "RUN: $name"
    & pwsh -NoProfile -File (Join-Path $engine "scripts/tests/$name.tests.ps1")
    if($LASTEXITCODE -ne 0){throw "FAILED: $name"}
}
Write-Output 'PASS: finalization, export compatibility and document contracts'
