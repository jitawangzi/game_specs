$script:fixtureRoot=$PSScriptRoot;$script:count=0
function Start-AiSopHiddenProcess {
 $script:count++
 if('getter' -eq 'start' -and $script:count -eq 2){throw 'INJECTED_START_FAILURE'}
 $h=[pscustomobject]@{Id=$script:count;ExitCode=0;Completed=$false;Disposed=$false;Cleanup=@{confirmed=$false};Diagnostic='';Root=$script:fixtureRoot}
 $h|Add-Member ScriptMethod Poll {if('getter' -eq 'poll' -and $this.Id -eq 1){throw 'INJECTED_POLL_FAILURE'};$this.Completed=$true;$this.Cleanup.confirmed=$true;return $true}
 $h|Add-Member ScriptMethod Dispose {
  Add-Content (Join-Path $this.Root disposed.txt) $this.Id
  $this.Disposed=$true;$this.Completed=$true;$this.ExitCode=125;$this.Cleanup.confirmed=$false;$this.Diagnostic='INJECTED_CLEANUP_FAILURE'
  if('getter' -eq 'throw' -and $this.Id -eq 1){throw 'INJECTED_DISPOSE_THROW'}
  if('getter' -eq 'getter' -and $this.Id -eq 1){$this|Add-Member ScriptProperty ExitCode {throw 'INJECTED_RESULT_FAILURE'} -Force}
 }
 return $h
}
