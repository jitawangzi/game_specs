param([string]$EngineRoot='.ai-sop')
$ErrorActionPreference='Stop'
$engine=$ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($EngineRoot)
foreach($name in @('review-finalization','review-quality','native-types','hook-dispatcher','doc-script-contract')){
    Write-Output "RUN: $name"
    # 复用标准运行器的会话隔离，父任务身份不能覆盖每套夹具自建的身份。
    & pwsh -NoProfile -File (Join-Path $engine 'scripts/run-all-tests.ps1') -Suite "$name.tests.ps1"
    if($LASTEXITCODE -ne 0){throw "FAILED: $name"}
}
Write-Output 'PASS: equivalent links, coverage export, literal native loading, Hook recovery and document contracts'
