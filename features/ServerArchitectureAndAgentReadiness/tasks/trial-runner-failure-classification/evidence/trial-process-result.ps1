# 断言反例只接受自然退出的约定状态；先判运行器，再解释业务报告。
function Assert-TrialProcessResult {
    param($Handle, [ValidateSet('baseline','restored','early-proof','wrong-identity')][string]$Stage)
    if(-not $Handle.Completed -or -not $Handle.Disposed -or -not $Handle.ExitKnown -or
       $Handle.FailureCode -ne 0 -or -not [string]::IsNullOrEmpty($Handle.Diagnostic) -or
       -not $Handle.Cleanup -or -not $Handle.Cleanup.confirmed -or -not $Handle.Cleanup.exited -or
       -not [string]::IsNullOrEmpty($Handle.Cleanup.diagnostic)) {
        throw "TRIAL_RUNNER_FAILED: $Stage exit=$($Handle.ExitCode) diagnostic=$($Handle.Diagnostic)"
    }
    $expected=if($Stage -in @('baseline','restored')){0}else{1}
    if($Handle.ExitCode -ne $expected -or $Handle.RawExitCode -ne $expected -or $Handle.Cleanup.exitCode -ne $expected){
        throw "TRIAL_UNEXPECTED_EXIT: $Stage expected=$expected actual=$($Handle.ExitCode)"
    }
}
