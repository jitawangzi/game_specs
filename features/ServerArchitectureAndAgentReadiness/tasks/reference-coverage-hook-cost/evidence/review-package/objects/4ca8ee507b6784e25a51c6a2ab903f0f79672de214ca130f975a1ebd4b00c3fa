param([string]$CandidateRoot='D:/work-all/agent-sop-quality',[string]$BaselineRoot='D:/work-all/.tmp/reference-hook-baseline-87a2445',[string]$Prefix='hook')
$ErrorActionPreference='Stop'
. (Join-Path $CandidateRoot scripts/hidden-process.ps1)
$rounds=[Collections.Generic.List[object]]::new();$index=0
foreach($kind in @('baseline','candidate','candidate','baseline')){
    $index++;$root=if($kind -eq 'baseline'){$BaselineRoot}else{$CandidateRoot}
    $out=Join-Path $PSScriptRoot "$Prefix-pair-$index.json";$err=Join-Path $PSScriptRoot "$Prefix-pair-$index.err.log"
    $clock=[Diagnostics.Stopwatch]::StartNew()
    $process=Start-AiSopHiddenProcess -FilePath (Get-Process -Id $PID).Path -ArgumentList @('-NoProfile','-File',(Join-Path $PSScriptRoot profile-hook-call.ps1),'-EngineRoot',$root) -RedirectStandardOutput $out -RedirectStandardError $err -FailurePath (Join-Path $PSScriptRoot "$Prefix-pair-$index.failure.json") -TimeoutSeconds 25 -CloseStandardInput -PassThru
    try{$process.WaitForExit();if($process.ExitCode -ne 0){throw "Failed measurement round $index"}}finally{$process.Dispose()}
    $clock.Stop();$result=Get-Content -LiteralPath $out -Raw|ConvertFrom-Json
    if($result.decision -ne 'ALLOW' -or $result.reason -ne 'SAFE_NON_EDIT'){throw 'Changed read decision'}
    $rounds.Add(@{kind=$kind;processElapsedMs=$clock.Elapsed.TotalMilliseconds;loadMs=$result.loadMs;dispatchMs=$result.dispatchMs;decision=$result.decision;reason=$result.reason;report=[IO.Path]::GetFileName($out)})
}
@{rounds=$rounds.ToArray();limits=@('Two alternating samples each; process includes fixture preparation and cleanup.','Instrumented baseline/candidate profiles explain call counts separately.','This is a synthetic stateless read, not a full suite speed guarantee.')}|ConvertTo-Json -Depth 8|Set-Content (Join-Path $PSScriptRoot ($Prefix+'-measurement.json'))
