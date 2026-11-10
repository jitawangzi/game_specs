param([string]$Workspace='D:/work-all/game/server')
$ErrorActionPreference='Stop'
. (Join-Path $Workspace '.ai-sop/scripts/hidden-process.ps1')
. (Join-Path $PSScriptRoot 'trial-process-result.ps1')
$snapshot=Get-Content -LiteralPath (Join-Path $PSScriptRoot 'trial-inputs.json') -Raw|ConvertFrom-Json
$root=$snapshot.root
$source=Join-Path $root 'game/src/main/java/cn/game/games/net/game/module/recharge/PayItem.java'
$original=[IO.File]::ReadAllBytes($source)
$text=[Text.Encoding]::UTF8.GetString($original)
$runs=[Collections.Generic.List[object]]::new()
foreach($input in $snapshot.files){if((Get-FileHash -LiteralPath (Join-Path $root $input.path)).Hash.ToLowerInvariant() -cne $input.sha256){throw "TRIAL_INPUT_DRIFT: $($input.path)"}}
try {
    foreach($stage in @('baseline','early-proof','wrong-identity','restored')) {
        $modified=$text
        if($stage -eq 'early-proof'){$modified=$text.Replace('!proofAwaitingCommit && isFinish','isFinish')}
        if($stage -eq 'wrong-identity'){$modified=$text.Replace('&& completionProof.equals(proofFor(playerId))','&& true')}
        if($stage -in @('early-proof','wrong-identity') -and $modified -ceq $text){throw 'MUTATION_NOT_APPLIED'}
        [IO.File]::WriteAllText($source,$modified,[Text.UTF8Encoding]::new($false))
        $out=Join-Path $PSScriptRoot $stage
        [IO.Directory]::CreateDirectory($out)|Out-Null
        Copy-Item -LiteralPath $source -Destination (Join-Path $out 'PayItem.java')
        $report=Join-Path $root 'game/target/surefire-reports/TEST-cn.game.games.net.game.helper.PaymentIdempotencyTest.xml'
        # 只删除隔离副本中这个报告，确保本轮失败不能误用旧报告。
        if([IO.File]::Exists($report)){[IO.File]::Delete($report)}
        $child=Start-AiSopHiddenProcess -FilePath (Get-Process -Id $PID).Path -ArgumentList @('-NoProfile','-File',(Join-Path $root '.ai-workspace/scripts/run-java-tests.ps1'),'-Project','game','-Test','PaymentIdempotencyTest','-ExpectedTestsFile',(Join-Path $PSScriptRoot 'payment-expected.json')) -Environment @{AI_SOP_INVOCATION_SESSION_ID=$null} -RedirectStandardOutput (Join-Path $out 'stdout.log') -RedirectStandardError (Join-Path $out 'stderr.log') -TimeoutSeconds 1800 -HeartbeatSeconds 30 -Label $stage -CloseStandardInput -PassThru
        try{$child.WaitForExit()}finally{$child.Dispose()}
        $code=$child.ExitCode
        @{exitCode=$code;rawExitCode=$child.RawExitCode;failureCode=$child.FailureCode;diagnostic=$child.Diagnostic;completed=$child.Completed;disposed=$child.Disposed;exitKnown=$child.ExitKnown;cleanup=@{confirmed=$child.Cleanup.confirmed;exited=$child.Cleanup.exited;exitCode=$child.Cleanup.exitCode;diagnostic=$child.Cleanup.diagnostic}}|ConvertTo-Json -Depth 5|Set-Content -LiteralPath (Join-Path $out 'process.json')
        Assert-TrialProcessResult -Handle $child -Stage $stage
        if(-not [IO.File]::Exists($report)){throw "NO_FRESH_REPORT: $stage exit=$code"}
        Copy-Item -LiteralPath $report -Destination (Join-Path $out 'junit.xml')
        [xml]$xml=[IO.File]::ReadAllText($report)
        $cases=@($xml.testsuite.testcase)
        $failures=@($cases|Where-Object {$_.SelectSingleNode('failure')})
        $errors=@($cases|Where-Object {$_.SelectSingleNode('error') -or $_.SelectSingleNode('skipped')})
        if($cases.Count -ne 5 -or $errors.Count){throw "INVALID_EXECUTION: $stage"}
        $expected=if($stage -eq 'early-proof'){'concurrentAndRepeatedNotificationsSucceedOnlyAfterCommit'}else{'proofRejectsIdentityProductAndAmountMismatch'}
        if($stage -in @('baseline','restored')){if($code -ne 0 -or $failures.Count){throw "BASELINE_FAILED: $stage"}}
        else {
            $target=@($failures|Where-Object {$_.name -ceq $expected -and $_.failure.type -eq 'org.opentest4j.AssertionFailedError' -and $_.failure.message -like '*expected: <false> but was: <true>*'})
            if($code -ne 1 -or $target.Count -ne 1){throw "MUTATION_NOT_DETECTED_BY_TARGET_ASSERTION: $stage"}
            $allowed=@($expected,'versionedProofRoundTripAndOldJsonCompatibility')
            if($failures.Count -ne 2 -or @($failures|Where-Object {$_.name -notin $allowed -or $_.failure.type -ne 'org.opentest4j.AssertionFailedError' -or $_.failure.message -notlike '*expected: <false> but was: <true>*'}).Count){throw "UNEXPECTED_FAILURE: $stage"}
        }
        $runs.Add(@{stage=$stage;exitCode=$code;tests=$cases.Count;failedMethods=@($failures|ForEach-Object {$_.name});sourceSha256=(Get-FileHash -LiteralPath $source).Hash.ToLowerInvariant();outcome='EXPECTED_RESULT'})
        ConvertTo-Json -InputObject @($runs.ToArray()) -Depth 6|Set-Content -LiteralPath (Join-Path $PSScriptRoot 'trial-results.json')
        Write-Output "TRIAL_PASS $stage exit=$code methods=$($cases.Count)"
    }
} finally {[IO.File]::WriteAllBytes($source,$original)}
foreach($input in $snapshot.files){if((Get-FileHash -LiteralPath (Join-Path $root $input.path)).Hash.ToLowerInvariant() -cne $input.sha256){throw "TRIAL_INPUT_DRIFT_AFTER: $($input.path)"}}
