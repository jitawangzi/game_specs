param([string]$Engine='D:/work-all/game/server/.ai-sop',[string]$Workspace='D:/work-all/game/server')
$ErrorActionPreference='Stop'
$out='D:/work-all/.tmp/efficiency-probes'
$source=@{}; foreach($f in @('verification-inputs.ps1','path-identity.ps1','workflow-transaction.ps1')){$source[$f]=(Get-FileHash -LiteralPath "$Engine/scripts/$f").Hash.ToLowerInvariant()}
$load=[Diagnostics.Stopwatch]::StartNew()
. "$Engine/scripts/workflow-transaction.ps1"
. "$Engine/scripts/verification-inputs.ps1"
$load.Stop()
$results=[Collections.Generic.List[object]]::new()
for($i=1;$i -le 3;$i++){
 $sw=[Diagnostics.Stopwatch]::StartNew(); $errorMessage=$null;$snapshot=$null
 try{$snapshot=Get-AiSopInputSnapshot $Workspace -BudgetMilliseconds 500 -MaxBytes 8MB}catch{$errorMessage=$_.Exception.Message}
 $sw.Stop();$results.Add(@{mode='original-bounded';iteration=$i;ms=$sw.Elapsed.TotalMilliseconds;success=($null -ne $snapshot);error=$errorMessage})
}
$full=$null
for($i=1;$i -le 2;$i++){
 $sw=[Diagnostics.Stopwatch]::StartNew(); $full=Get-AiSopInputSnapshot $Workspace; $sw.Stop()
 $results.Add(@{mode='original-default-unbounded-diagnostic-only';iteration=$i;ms=$sw.Elapsed.TotalMilliseconds;files=$full.files.Count;digest=$full.digest})
}
$root=Resolve-PhysicalPathIdentity $Workspace
$paths=@($full.files.Keys | ForEach-Object { [IO.Path]::Combine($root,$_) })
$totalBytes=[long]0;foreach($path in $paths){$totalBytes+=([IO.FileInfo]::new($path)).Length}
$rootPrefix=$root.TrimEnd('\','/')+[IO.Path]::DirectorySeparatorChar
foreach($mode in @('workspace-child-original','canonical-root-original-file-resolver','canonical-root-native-existing-file-resolver','content-hash-only')) {
 $sw=[Diagnostics.Stopwatch]::StartNew();$processed=0
 foreach($rel in $full.files.Keys){
  $p=[IO.Path]::Combine($root,$rel)
  switch($mode){
   'workspace-child-original' { $resolved=Resolve-AiSopWorkspaceChild $root $rel }
   'canonical-root-original-file-resolver' { $resolved=Resolve-PhysicalPathIdentity $p; if(-not $resolved.StartsWith($rootPrefix,[StringComparison]::OrdinalIgnoreCase)){throw 'escape'} }
   'canonical-root-native-existing-file-resolver' { $resolved=[AiSop.PhysicalPath]::Resolve($p); if(-not $resolved.StartsWith($rootPrefix,[StringComparison]::OrdinalIgnoreCase)){throw 'escape'} }
   'content-hash-only' { $stream=[IO.File]::Open($p,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read);try{$sha=[Security.Cryptography.SHA256]::HashData($stream)}finally{$stream.Dispose()} }
  }
  $processed++
 }
 $sw.Stop();$results.Add(@{mode=$mode;ms=$sw.Elapsed.TotalMilliseconds;files=$processed})
}
$sw=[Diagnostics.Stopwatch]::StartNew();$policy=Get-AiSopInputPolicy $root;$sw.Stop();$results.Add(@{mode='policy-only-warm';ms=$sw.Elapsed.TotalMilliseconds})
$sourceAfter=@{};foreach($f in $source.Keys){$sourceAfter[$f]=(Get-FileHash -LiteralPath "$Engine/scripts/$f").Hash.ToLowerInvariant()}
$record=@{generatedAt=[DateTimeOffset]::UtcNow.ToString('o');engine=$Engine;workspace=$Workspace;source=$source;sourceAfter=$sourceAfter;loadMs=$load.Elapsed.TotalMilliseconds;inputBytes=$totalBytes;inputFiles=$full.files.Count;results=$results;notes=@('Only original bounded calls use production 500ms/8MB budget; unbounded default captures and separate path/hash passes are diagnostics, not Start acceptance.','File selection remains original; optimized variants are isolated read-only cost probes, not validated production changes.','No task/registry or source writes; results saved only in probe directory.')}
$json=$record|ConvertTo-Json -Depth 10
[IO.File]::WriteAllText("$out/baseline.json",$json)
$json