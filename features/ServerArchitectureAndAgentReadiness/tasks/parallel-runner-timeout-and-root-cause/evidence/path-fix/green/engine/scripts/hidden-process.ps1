$script:fixtureRoot=$PSScriptRoot;$script:count=0
function Start-AiSopHiddenProcess {
 $script:count++
 if('timeout-cleanup' -eq 'start' -and $script:count -eq 2){throw 'INJECTED_START_FAILURE'}
 $h=[pscustomobject]@{Id=$script:count;PollCount=0;ExitCode=0;Completed=$false;Disposed=$false;Cleanup=@{confirmed=$false};Diagnostic='';Root=$script:fixtureRoot}
 $h|Add-Member ScriptMethod Poll {if('timeout-cleanup' -eq 'poll' -and $this.Id -eq 1){throw 'INJECTED_POLL_FAILURE'};if('timeout-cleanup' -eq 'mixed' -and $this.Id -eq 2){$this.PollCount++;if($this.PollCount -eq 1){return $false};throw 'INJECTED_SECOND_POLL_FAILURE'};$this.Completed=$true;$this.Cleanup.confirmed=$true;return $true}
 $h|Add-Member ScriptMethod Dispose {
  Add-Content (Join-Path $this.Root disposed.txt) $this.Id
  if('timeout-cleanup' -eq 'mixed' -and $this.Id -ne 2){$this.Disposed=$true;return}
  $this.Disposed=$true;$this.Completed=$true;$this.ExitCode=125;$this.Cleanup.confirmed=$false;$this.Diagnostic='INJECTED_CLEANUP_FAILURE'
  if('timeout-cleanup' -eq 'timeout-cleanup'){$this.ExitCode=124;$this.Diagnostic='PROCESS_TIMED_OUT';throw 'INJECTED_DISPOSE_THROW'}
  if('timeout-cleanup' -eq 'throw' -and $this.Id -eq 1){throw 'INJECTED_DISPOSE_THROW'}
  if('timeout-cleanup' -eq 'getter' -and $this.Id -eq 1){$this|Add-Member ScriptProperty ExitCode {throw 'INJECTED_RESULT_FAILURE'} -Force}
 }
 return $h
}
