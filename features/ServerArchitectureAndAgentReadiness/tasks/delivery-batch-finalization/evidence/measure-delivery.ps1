param([string]$EngineRoot='D:/work-all/agent-sop-quality',[string]$Workspace='D:/work-all/game/server')
$ErrorActionPreference='Stop'
. (Join-Path $EngineRoot scripts/task-context.ps1)
. (Join-Path $EngineRoot scripts/review-paths.ps1)
$baseline='3f35220cdc419fb03f89bf93b58664b03e59ef96'
$oldSource=(& git -C $EngineRoot show "${baseline}:scripts/review-delivery.ps1") -join "`n"
if($LASTEXITCODE -ne 0){throw 'Baseline source missing'}
$hidden=(Join-Path $EngineRoot scripts/hidden-process.ps1).Replace("'","''")
$oldSource=$oldSource.Replace('. (Join-Path $PSScriptRoot ''hidden-process.ps1'')',". '$hidden'")
$manifest='.ai-workspace/specs/features/ServerArchitectureAndAgentReadiness/tasks/boundary-incremental-slow-tests/evidence-checksums.json'
function Measure-Version([string]$Mode){
    if($Mode -eq 'baseline'){. ([scriptblock]::Create($oldSource))}else{. (Join-Path $EngineRoot scripts/review-delivery.ps1)}
    $clock=[Diagnostics.Stopwatch]::StartNew()
    $report=Get-AiSopDeliveryReview $Workspace $manifest
    $elapsed=$clock.ElapsedMilliseconds
    if($report.coverage -ne 'COMPLETE' -or $report.items.Count -ne 276 -or @($report.items|Where-Object status -ne COMMITTED).Count){throw 'Measurement did not verify all bytes'}
    return @{mode=$Mode;elapsedMs=$elapsed;report=$report}
}
$samples=@();$first=$null
foreach($mode in @('baseline','batch','batch','baseline')){
    $sample=Measure-Version $mode
    if($null -eq $first){$first=$sample.report}
    for($i=0;$i -lt $first.items.Count;$i++){
        $a=$first.items[$i];$b=$sample.report.items[$i]
        foreach($field in @('path','declaredSha256','status')){if($a[$field] -cne $b[$field]){throw 'Observation differs'}}
        foreach($field in @('repository','commit','blobOid','sha256','status')){if($a.git[$field] -cne $b.git[$field]){throw 'Git facts differ'}}
    }
    $samples+=@{mode=$mode;elapsedMs=$sample.elapsedMs;files=$sample.report.items.Count;coverage=$sample.report.coverage}
}
@{baseline=$baseline;manifest=$manifest;samples=$samples;observationsEqual=$true;limits='Same local committed materials, alternating order; not a whole-suite performance claim.'}|ConvertTo-Json -Depth 6
