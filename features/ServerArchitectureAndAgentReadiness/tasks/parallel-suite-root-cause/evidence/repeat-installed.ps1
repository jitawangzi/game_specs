$ErrorActionPreference='Stop'
Remove-Item Env:AI_SOP_INVOCATION_SESSION_ID -ErrorAction SilentlyContinue
$env:PATH='D:/work-all/.tmp/sop-svn-1.15.0/tools/bin;'+$env:PATH
. D:/work-all/game/server/.ai-sop/scripts/hidden-process.ps1
$logRoot=Join-Path $PSScriptRoot ('runs-'+[guid]::NewGuid().ToString('N'))
[IO.Directory]::CreateDirectory($logRoot)|Out-Null
$results=@()
Write-Output "REPEAT_LOG_ROOT:$logRoot"
for($round=1;$round -le 3;$round++){
 $jobs=@()
 try {
  foreach($name in @('workflow-evidence-safety','workflow-task-scope','workflow-task-recovery')){
   $out=Join-Path $logRoot "$round-$name.stdout.log"; $err=Join-Path $logRoot "$round-$name.stderr.log"
   $p=Start-AiSopHiddenProcess -FilePath (Get-Process -Id $PID).Path -ArgumentList @('-NoProfile','-File',"D:/work-all/game/server/.ai-sop/scripts/tests/$name.tests.ps1") -RedirectStandardOutput $out -RedirectStandardError $err -TimeoutSeconds 900 -HeartbeatSeconds 30 -Label "$round-$name" -CloseStandardInput -PassThru
   $jobs+=@{name=$name;process=$p;out=$out;err=$err}
  }
  while(@($jobs|Where-Object {-not $_.process.HasExited}).Count){Start-Sleep -Milliseconds 200}
  foreach($job in $jobs){$result=@{round=$round;name=$job.name;exitCode=$job.process.ExitCode;stdout=$job.out;stderr=$job.err};$results+=,$result;Write-Output ($result|ConvertTo-Json -Compress)}
 }finally{foreach($job in $jobs){$job.process.Dispose()}}
 $results|ConvertTo-Json -Depth 5|Set-Content (Join-Path $logRoot results.json)
}
if(@($results|Where-Object exitCode -ne 0).Count){exit 1}
