$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot legacy.ps1)
$child=Start-AiSopHiddenProcess -FilePath (Get-Process -Id $PID).Path -ArgumentList @('-NoProfile','-Command','Start-Sleep 120') -PassThru
try{
    . D:/work-all/agent-sop-quality/scripts/hidden-process.ps1
    $errorText='';try{$child.Dispose()}catch{$errorText=$_.Exception.Message}
    $aliveAfterFirst=-not $child.Inner.HasExited
    $child.Dispose()
    $result=@{error=$errorText;disposed=$child.Disposed;aliveAfterFirst=$aliveAfterFirst;aliveAfterRetry=(-not $child.Inner.HasExited);legacyArities=@([AiSop.ProcessCleanup].GetMethods()|Where-Object Name -eq Begin|ForEach-Object {$_.GetParameters().Count})}
    $result|ConvertTo-Json -Depth 4|Set-Content (Join-Path $PSScriptRoot red.json)
    if(-not $errorText -or -not $aliveAfterFirst -or -not $result.aliveAfterRetry){throw 'Expected upgrade failure not reproduced'}
}finally{
    if(-not $child.Inner.HasExited){$child.Inner.Kill($true);if(-not $child.Inner.WaitForExit(3000)){throw 'Probe rescue did not exit'}}
    $child.Inner.Dispose()
}
Write-Output 'REPRODUCED: cleanup overload error; repeated Dispose skipped live owned child; probe rescue completed'
