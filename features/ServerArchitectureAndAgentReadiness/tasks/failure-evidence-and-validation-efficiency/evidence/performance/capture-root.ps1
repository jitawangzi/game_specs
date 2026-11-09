$ErrorActionPreference='Stop'
$Engine='D:/work-all/game/server/.ai-sop';$Workspace='D:/work-all/game/server';$out='D:/work-all/.tmp/efficiency-probes'
. "$Engine/scripts/workflow-transaction.ps1"
. "$Engine/scripts/verification-inputs.ps1"
$original=(Get-Command Invoke-AiSopInputTraversal).ScriptBlock
$old='$physical = Resolve-AiSopWorkspaceChild $root $rel'
$new=@"
`$physical = Resolve-PhysicalPathIdentity `$item.FullName
            if (-not `$physical.StartsWith(`$captureRootPrefix, `$captureComparison)) { throw "WORKSPACE_PATH_ESCAPE: `$rel" }
"@
$body=$original.ToString()
if(-not $body.Contains($old)){throw 'Probe target changed'}
$body=$body.Replace('$policy = Get-AiSopInputPolicy $root -PolicyPath $PolicyPath',@"
`$captureRootPrefix=`$root.TrimEnd('\','/') + [IO.Path]::DirectorySeparatorChar
    `$captureComparison=if ([OperatingSystem]::IsWindows()) { [StringComparison]::OrdinalIgnoreCase } else { [StringComparison]::Ordinal }
    `$policy = Get-AiSopInputPolicy `$root -PolicyPath `$PolicyPath
"@).Replace($old,$new)
$variant=[scriptblock]::Create($body)
$results=[Collections.Generic.List[object]]::new()
$expectedDigest=$null
foreach($mode in @('original','capture-root-reused','original','capture-root-reused')){
 Set-Item Function:Invoke-AiSopInputTraversal -Value $(if($mode -eq 'original'){$original}else{$variant})
 $sw=[Diagnostics.Stopwatch]::StartNew();$snapshot=Get-AiSopInputSnapshot $Workspace;$sw.Stop()
 if($null -eq $expectedDigest){$expectedDigest=$snapshot.digest}
 $results.Add(@{mode=$mode;ms=$sw.Elapsed.TotalMilliseconds;digest=$snapshot.digest;files=$snapshot.files.Count;matchesOriginal=($snapshot.digest -ceq $expectedDigest)})
}
$sw=[Diagnostics.Stopwatch]::StartNew();$reason=$null
try{$bounded=Get-AiSopInputSnapshot $Workspace -BudgetMilliseconds 500 -MaxBytes 8MB}catch{$reason=$_.Exception.Message};$sw.Stop()
$record=@{generatedAt=[DateTimeOffset]::UtcNow.ToString('o');sourceHash=(Get-FileHash "$Engine/scripts/verification-inputs.ps1").Hash.ToLowerInvariant();results=$results;variantBounded=@{ms=$sw.Elapsed.TotalMilliseconds;reason=$reason};notes=@('Variant modifies only an in-memory copy in this probe process; all policy, file selection, per-file physical resolution, source reads, hashes, and budget checks are unchanged.','Capture root is canonicalized once, prefix/OS comparison computed once, and each enumerated file still calls original Resolve-PhysicalPathIdentity before hashing.','Normal default full capture timings are diagnostic only, not Start acceptance; variant has no security regression-test claim.')}
$json=$record|ConvertTo-Json -Depth 8;[IO.File]::WriteAllText("$out/capture-root.json",$json);$json