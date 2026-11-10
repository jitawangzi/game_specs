param([string]$EngineRoot='D:/work-all/agent-sop-quality')
$ErrorActionPreference='Stop'
$measurements=[Collections.Generic.List[object]]::new()
$script:lookups=[Collections.Generic.List[object]]::new()
function Get-Command {
    [CmdletBinding()]
    param([Parameter(Position=0)][string[]]$Name,[switch]$ListImported)
    $watch=[Diagnostics.Stopwatch]::StartNew()
    try{Microsoft.PowerShell.Core\Get-Command @PSBoundParameters}
    finally{$script:lookups.Add(@{name=$Name;milliseconds=$watch.Elapsed.TotalMilliseconds})}
}
foreach($name in @('hook-event-normalizer.ps1','hook-dedup.ps1','workflow-transaction.ps1','workflow-session.ps1','workflow-command-grant.ps1','task-entry-command.ps1','read-only-shell.ps1','task-execution.ps1','guard-production-edit.ps1')){
    $watch=[Diagnostics.Stopwatch]::StartNew()
    . (Join-Path $EngineRoot ('scripts/'+$name))
    $measurements.Add(@{dependency=$name;milliseconds=$watch.Elapsed.TotalMilliseconds})
}
$dependencyLookups=$script:lookups.ToArray()
$discovery=@()
foreach($mode in @('normal','function-provider','normal','function-provider')){
    $watch=[Diagnostics.Stopwatch]::StartNew()
    for($i=0;$i -lt 20;$i++){
        if($mode -eq 'normal'){$null=Get-Command AiSopProfilingMissingFunction -ErrorAction SilentlyContinue}
        else{$null=Test-Path Function:\AiSopProfilingMissingFunction}
    }
    $discovery+=@{mode=$mode;count=20;milliseconds=$watch.Elapsed.TotalMilliseconds}
}
@{dependencies=$measurements.ToArray();dependencyLookups=$dependencyLookups;discovery=$discovery}|ConvertTo-Json -Depth 6
