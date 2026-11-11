param([string]$EngineRoot='D:/work-all/agent-sop-quality')
$ErrorActionPreference='Stop'
$root=Join-Path ([IO.Path]::GetTempPath()) ('retained-copy-measure-'+[guid]::NewGuid().ToString('N'))
[IO.Directory]::CreateDirectory($root)|Out-Null
$results=[Collections.Generic.List[object]]::new()
try{
foreach($round in 1..5){
 $order=if($round%2){@('full','selected')}else{@('selected','full')}
 foreach($mode in $order){
  $copy=Join-Path $root "$round-$mode";[IO.Directory]::CreateDirectory($copy)|Out-Null
  $clock=[Diagnostics.Stopwatch]::StartNew()
  if($mode -eq 'full'){
   Copy-Item -LiteralPath (Join-Path $EngineRoot scripts) -Destination $copy -Recurse
   Copy-Item -LiteralPath (Join-Path $EngineRoot schemas) -Destination $copy -Recurse
  }else{
   [IO.Directory]::CreateDirectory((Join-Path $copy 'scripts/tests'))|Out-Null
   Get-ChildItem (Join-Path $EngineRoot scripts) -Force|Where-Object Name -ne tests|ForEach-Object {Copy-Item -LiteralPath $_.FullName -Destination (Join-Path $copy scripts) -Recurse}
   Copy-Item -LiteralPath (Join-Path $EngineRoot schemas) -Destination $copy -Recurse
   Copy-Item -LiteralPath (Join-Path $EngineRoot 'scripts/tests/fixtures') -Destination (Join-Path $copy 'scripts/tests') -Recurse
   Copy-Item -LiteralPath (Join-Path $EngineRoot 'scripts/tests/workflow-evidence-safety.tests.ps1') -Destination (Join-Path $copy 'scripts/tests')
  }
  $clock.Stop();$files=@(Get-ChildItem $copy -File -Recurse)
  foreach($file in $files){$relative=[IO.Path]::GetRelativePath($copy,$file.FullName);if((Get-FileHash -LiteralPath $file.FullName).Hash -cne (Get-FileHash -LiteralPath (Join-Path $EngineRoot $relative)).Hash){throw "COPY_MISMATCH:$relative"}}
  $results.Add(@{round=$round;mode=$mode;milliseconds=$clock.ElapsedMilliseconds;files=$files.Count;bytes=($files|Measure-Object Length -Sum).Sum})
 }
}
@{samples=@($results.ToArray());scope='Copy preparation only; alternating order; same current source; all copied bytes checked; not whole-suite causal speedup';platform=$PSVersionTable.OS}|ConvertTo-Json -Depth 6
}finally{
 $resolved=[IO.Path]::GetFullPath($root);$temp=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd([IO.Path]::DirectorySeparatorChar)+[IO.Path]::DirectorySeparatorChar
 if(-not $resolved.StartsWith($temp,[StringComparison]::OrdinalIgnoreCase) -or [IO.Path]::GetFileName($resolved) -notlike 'retained-copy-measure-*'){throw 'UNSAFE_MEASUREMENT_CLEANUP'}
 Remove-Item -LiteralPath $resolved -Recurse -Force
}
