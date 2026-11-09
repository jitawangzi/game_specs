#requires -Version 7.0
param([string]$Workspace,[string]$Legacy,[string]$ExpectedCommit,[string]$EvidenceRoot)
$ErrorActionPreference='Stop'
[IO.Directory]::CreateDirectory($EvidenceRoot)|Out-Null
. $Legacy
$before=$null;$rescue=$null;$installer=$null;$fresh=$null;$primary=''
$checks=[ordered]@{expectedCommit=$ExpectedCommit;controllerPid=$PID;legacyArityBefore=[AiSop.ProcessCleanup].GetMethod('Begin').GetParameters().Count}
$cleanupErrors=[Collections.Generic.List[string]]::new()
$rescues=[Collections.Generic.List[Diagnostics.Process]]::new()
function Hold-Probe($handle){
    $candidate=$null
    try{
        if($handle.Inner.HasExited){return $null}
        try{$candidate=[Diagnostics.Process]::GetProcessById($handle.Id);[void]$candidate.Handle}catch{if($handle.Inner.HasExited){return $null};throw}
        if($candidate.StartTime.ToUniversalTime().Ticks -ne $handle.Inner.StartTime.ToUniversalTime().Ticks){throw 'Probe identity mismatch'}
        $rescues.Add($candidate);$bound=$candidate;$candidate=$null;return $bound
    }catch{
        $registrationFailure=$_
        try{if(-not $handle.Inner.HasExited){$handle.Inner.Kill($true);if(-not $handle.Inner.WaitForExit(3000)){throw 'Unregistered probe rescue timed out'}}}catch{$cleanupErrors.Add('UNREGISTERED_RESCUE_FAILED: '+$_.ToString())}
        throw $registrationFailure
    }finally{if($candidate){try{$candidate.Dispose()}catch{$cleanupErrors.Add('CANDIDATE_DISPOSE_FAILED: '+$_.ToString())}}}
}
try{
    $before=Start-AiSopHiddenProcess -FilePath (Get-Process -Id $PID).Path -ArgumentList @('-NoProfile','-Command','Start-Sleep 120') -PassThru
    $rescue=Hold-Probe $before
    if(-not $rescue){throw 'Pre-upgrade probe exited before registration'}
    $checks.preUpgradeChild=$before.Id
    $bootstrap=Join-Path $Workspace '.ai-sop/distribution/bootstrap/install-ai-sop.ps1'
    $installer=Start-AiSopHiddenProcess -FilePath (Get-Process -Id $PID).Path -ArgumentList @('-NoProfile','-File',$bootstrap,'-Mode','Git','-Action','Install','-WorkspaceRoot',$Workspace,'-OutputFormat','Json') -RedirectStandardOutput (Join-Path $EvidenceRoot installer.stdout.log) -RedirectStandardError (Join-Path $EvidenceRoot installer.stderr.log) -TimeoutSeconds 300 -PassThru
    $null=Hold-Probe $installer
    $installer.WaitForExit()
    if($installer.ExitCode -ne 0 -or -not $installer.Cleanup.confirmed){throw 'Official installation failed'}
    $installer.Dispose()
    $installed=Get-Content (Join-Path $EvidenceRoot installer.stdout.log) -Raw|ConvertFrom-Json
    if($installed.result -ne 'VERIFIED' -or $installed.commit -ne $ExpectedCommit){throw 'Installed revision mismatch'}
    $checks.preUpgradeChildAliveAfterInstall=-not $rescue.HasExited
    if(-not $checks.preUpgradeChildAliveAfterInstall){throw 'Pre-upgrade child exited before cleanup test'}
    . (Join-Path $Workspace '.ai-sop/scripts/hidden-process.ps1')
    $before.Dispose();$before.Dispose()
    if(-not $before.Cleanup.confirmed -or -not $before.Cleanup.exited -or -not $rescue.HasExited){throw 'Pre-upgrade handle survived installation'}
    $checks.preUpgradeHandleCleaned=$true
    $checks.legacyArityAfter=[AiSop.ProcessCleanup].GetMethod('Begin').GetParameters().Count
    $checks.newArity=[AiSop.CleanupV2.ProcessCleanup].GetMethod('Begin').GetParameters().Count
    if($checks.legacyArityBefore -ne 6 -or $checks.legacyArityAfter -ne 6 -or $checks.newArity -ne 7){throw 'Type versions not isolated'}
    $fresh=Start-AiSopHiddenProcess -FilePath (Get-Process -Id $PID).Path -ArgumentList @('-NoProfile','-Command','Start-Sleep 120') -PassThru
    $freshRescue=Hold-Probe $fresh
    if(-not $freshRescue){throw 'Post-upgrade probe exited before registration'}
    $fresh.Dispose();$fresh.Dispose()
    if(-not $fresh.Cleanup.confirmed -or -not $fresh.Cleanup.exited -or -not $freshRescue.HasExited){throw 'Post-upgrade cleanup failed'}
    $checks.newHandleCleaned=$true
    $probe=Invoke-AiSopMetadataProbe -FilePath (Get-Process -Id $PID).Path -ArgumentList @('-NoProfile','-Command','Write-Output hot-upgrade-ok; exit 7')
    if($probe.exitCode -ne 7 -or $probe.output -notmatch 'hot-upgrade-ok'){throw 'Post-upgrade probe failed'}
    $checks.metadataProbeExitCode=$probe.exitCode
    & $bootstrap -Mode Git -Action Verify -WorkspaceRoot $Workspace -OutputFormat Json > (Join-Path $EvidenceRoot same-process-verify.json)
    if($LASTEXITCODE -ne 0){throw 'Same-process installation verification failed'}
    $verified=Get-Content (Join-Path $EvidenceRoot same-process-verify.json) -Raw|ConvertFrom-Json
    if($verified.result -ne 'VERIFIED' -or $verified.commit -ne $ExpectedCommit -or $verified.changedProjections.Count){throw 'Same-process projection verification mismatch'}
    $checks.sameProcessVerified=$true
}catch{$primary=$_.ToString();throw}
finally{
    $handleResults=[Collections.Generic.List[object]]::new()
    foreach($handle in @($installer,$fresh,$before)){
        if(-not $handle){continue}
        try{
            $handle.Dispose()
            $handleResults.Add(@{id=$handle.Id;confirmed=$handle.Cleanup.confirmed;exited=$handle.Cleanup.exited;failureCode=$handle.FailureCode;diagnostic=$handle.Diagnostic})
            if(-not $handle.Cleanup.confirmed -or -not $handle.Cleanup.exited -or ($handle.FailureCode -and $handle.Diagnostic -ne 'PROCESS_INTERRUPTED')){throw ('HOT_INSTALL_CLEANUP_UNCONFIRMED: '+$handle.Diagnostic)}
        }catch{$cleanupErrors.Add($_.ToString())}
    }
    foreach($process in $rescues){try{if(-not $process.HasExited){$process.Kill($true);if(-not $process.WaitForExit(3000)){throw 'Owned probe rescue timed out'}};$process.Dispose()}catch{$cleanupErrors.Add($_.ToString())}}
    $checks.handleResults=@($handleResults.ToArray());$checks.failure=$primary;$checks.cleanupConfirmed=($cleanupErrors.Count -eq 0);$checks.cleanupErrors=@($cleanupErrors.ToArray())
    try{$checks|ConvertTo-Json -Depth 5|Set-Content (Join-Path $EvidenceRoot result.json)}catch{$cleanupErrors.Add('HOT_INSTALL_REPORT_UNAVAILABLE: '+$_.ToString())}
    if($cleanupErrors.Count){Write-Warning ($cleanupErrors -join '; ');if(-not $primary){throw 'HOT_INSTALL_CLEANUP_FAILED'}}
}
Write-Output 'PASS: old six-argument type retained across actual installation; same controller cleans old/new handles and verifies installed engine'
