$ErrorActionPreference='Stop'
$out='D:/work-all/.tmp/efficiency-probes';$Workspace='D:/work-all/game/server'
$results=[Collections.Generic.List[object]]::new();$snapshots=@{}
foreach($entry in @(@{name='installed-baseline';root='D:/work-all/game/server/.ai-sop'},@{name='modified-source';root='D:/work-all/agent-sop-quality'})){
 $hashBefore=(Get-FileHash "$($entry.root)/scripts/verification-inputs.ps1").Hash.ToLowerInvariant()
 . "$($entry.root)/scripts/workflow-transaction.ps1"
 . "$($entry.root)/scripts/verification-inputs.ps1"
 $trace=@{};$sw=[Diagnostics.Stopwatch]::StartNew();$snapshot=Get-AiSopInputSnapshot $Workspace -Diagnostics $trace;$sw.Stop();$snapshots[$entry.name]=$snapshot
 $results.Add(@{mode=$entry.name;operation='full-with-diagnostics';ms=$sw.Elapsed.TotalMilliseconds;digest=$snapshot.digest;files=$snapshot.files.Count;readBytes=$trace.readBytes;scannedEntries=$trace.scannedEntries;hashedFiles=$trace.hashedFiles;pathResolutionMilliseconds=$trace.pathResolutionMilliseconds;hashMilliseconds=$trace.hashMilliseconds})
 if($entry.name -eq 'modified-source'){
  for($i=1;$i -le 3;$i++){
   $sw=[Diagnostics.Stopwatch]::StartNew();$reason=$null;$success=$false
   try{$b=Get-AiSopInputSnapshot $Workspace -BudgetMilliseconds 500 -MaxBytes 8MB;$success=$true}catch{$reason=$_.Exception.Message};$sw.Stop()
   $results.Add(@{mode=$entry.name;operation='bounded-production-budget';iteration=$i;ms=$sw.Elapsed.TotalMilliseconds;success=$success;reason=$reason})
  }
 }
 $hashAfter=(Get-FileHash "$($entry.root)/scripts/verification-inputs.ps1").Hash.ToLowerInvariant();$results.Add(@{mode=$entry.name;sourceHashBefore=$hashBefore;sourceHashAfter=$hashAfter;unchanged=($hashBefore -ceq $hashAfter)})
}
$before=$snapshots['installed-baseline'];$after=$snapshots['modified-source']
$changes=@(foreach($key in @($before.files.Keys)+@($after.files.Keys)|Sort-Object -Unique -CaseSensitive){if($before.files[$key] -cne $after.files[$key]){$key}})
$record=@{generatedAt=[DateTimeOffset]::UtcNow.ToString('o');results=$results;comparison=@{digestEqual=($before.digest -ceq $after.digest);policyEqual=($before.policyDigest -ceq $after.policyDigest);algorithmEqual=($before.algorithm -ceq $after.algorithm);changedFiles=$changes;changedCount=$changes.Count};notes=@('No source, task or registry writes; diagnostic probe output only.','Bounded production calls keep 500ms and 8MiB; full default diagnostic captures do not constitute Start acceptance.')}
$json=$record|ConvertTo-Json -Depth 8;[IO.File]::WriteAllText("$out/implemented-comparison.json",$json);$json