param($Engine,$Root,[switch]$Warm)
$ErrorActionPreference='Stop'
foreach($key in @('AI_SOP_WORKFLOW_DEADLINE_MS','SERVER_NEW_WORKFLOW_TRANSACTION_DEADLINE_MS','AI_SOP_INVOCATION_SESSION_ID')){Remove-Item "Env:$key" -ErrorAction SilentlyContinue}
foreach($kind in @('OWNER','SESSION','COMMAND_GRANT','TRANSACTION')){[Environment]::SetEnvironmentVariable("AI_SOP_${kind}_REGISTRY",(Join-Path $Root $kind))}
$entry=Join-Path $Engine scripts/workflow-state.ps1
if($Warm){. (Join-Path $Engine scripts/task-context.ps1)}
$script:events=[Collections.Generic.List[object]]::new()
$breaks=@(foreach($line in @(139,143,864)){Set-PSBreakpoint -Script $entry -Line $line -Action {$script:events.Add(@{line=$PSDebugContext.InvocationInfo.ScriptLineNumber;utc=[DateTimeOffset]::UtcNow.ToString('o');deadline=[string]$MutationDeadlineUtc;budget=$mutationDeadlineMs})}})
$failure=$null
try{& $entry -Operation Status -Path (Join-Path $Root missing.json)}catch{$failure=$_.Exception.Message}finally{$breaks|Remove-PSBreakpoint}
@{warm=[bool]$Warm;events=$script:events.ToArray();failure=$failure}|ConvertTo-Json -Depth 6|Set-Content (Join-Path $Root result.json)
