param([string]$EngineRoot='D:/work-all/agent-sop-quality',[ValidateSet('Read','Edit')][string]$Tool='Read',[switch]$Instrument)
$ErrorActionPreference='Stop'
$root=Join-Path ([IO.Path]::GetTempPath()) ('hook-cost-'+[guid]::NewGuid().ToString('N'))
[IO.Directory]::CreateDirectory($root)|Out-Null
foreach($kind in @('OWNER','SESSION','COMMAND_GRANT','TRANSACTION')){[Environment]::SetEnvironmentVariable(('AI_SOP_'+$kind+'_REGISTRY'),(Join-Path $root $kind))}
$env:SERVER_NEW_HOOK_DEDUP_REGISTRY=Join-Path $root dedup
$env:SERVER_NEW_HOOK_CORRELATION_REGISTRY=Join-Path $root correlation
. (Join-Path $EngineRoot scripts/tests/fixtures/retained-fixture.ps1)
$ok=$false;$failure=''
try{
    $workspace=Join-Path $root workspace
    [IO.Directory]::CreateDirectory((Join-Path $workspace src))|Out-Null
    $file=Join-Path $workspace src/probe.txt
    'BEFORE'|Set-Content -LiteralPath $file
    $load=[Diagnostics.Stopwatch]::StartNew()
    . (Join-Path $EngineRoot scripts/hook-dispatcher.ps1)
    $load.Stop()
    $script:phaseRecords=[Collections.Generic.List[object]]::new()
    if($Instrument){foreach($name in @('ConvertFrom-AiSopJson','ConvertFrom-AiSopWorkflowJson','Resolve-PhysicalPathIdentity','Get-AiSopToolPolicy','ConvertTo-AiSopHookEvent','Invoke-AiSopWorkflowTransactionRecovery','Get-AiSopDispatcherPlan','Invoke-AiSopHookDedup')){
        $original=(Get-Command $name).ScriptBlock.Ast.Body
        $code=$original.ParamBlock.Extent.Text+"`n`$profilePhaseClock=[Diagnostics.Stopwatch]::StartNew();try {`n"+(($original.EndBlock.Statements | ForEach-Object {$_.Extent.Text}) -join "`n")+"`n} finally {`$script:phaseRecords.Add(@{name='$name';milliseconds=`$profilePhaseClock.Elapsed.TotalMilliseconds})}"
        Set-Item ('Function:'+ $name) ([scriptblock]::Create($code))
    }
    }
    $payload=@{conversation_id='cost-profile';session_id='cost-profile';generation_id='generation-1';tool_use_id='tool-1';hook_event_name='preToolUse';cursor_version='3.15.19';workspace_roots=@($workspace);tool_name=$Tool;tool_input=@{file_path=$file}}
    if($Tool -eq 'Edit'){$payload.tool_input.old_string='BEFORE';$payload.tool_input.new_string='AFTER'}
    $dispatch=[Diagnostics.Stopwatch]::StartNew()
    $result=Invoke-AiSopHookDispatcher -RawPayload ($payload|ConvertTo-Json -Depth 10 -Compress) -EventHint PRE_TOOL_USE -AgentHint CURSOR -TrustedWorkspaceRoot $workspace
    $dispatch.Stop()
    if(($Tool -eq 'Read' -and $result.Decision -ne 'ALLOW') -or ($Tool -eq 'Edit' -and $result.ReasonCode -ne 'OWNER_REQUIRED')){throw 'unexpected profile decision'}
    @{loadMs=$load.Elapsed.TotalMilliseconds;dispatchMs=$dispatch.Elapsed.TotalMilliseconds;tool=$Tool;decision=$result.Decision;reason=$result.ReasonCode;phases=$script:phaseRecords.ToArray();limits='Instrumented function timings overlap; not additive or an end-to-end benchmark'}|ConvertTo-Json -Depth 8
    $ok=$true
}catch{$failure=$_.ToString();throw}finally{Complete-AiSopTestFixture -Root $root -Prefix hook-cost- -Succeeded $ok -Failure $failure}
