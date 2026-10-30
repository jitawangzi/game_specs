#requires -Version 7.0
[CmdletBinding()]
param()

# 将已批准的本地提交与锁在同一维护进程中更新；失败时只回退本操作的 checkout 和锁。
$ErrorActionPreference = 'Stop'
$workspace = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../../../../../..'))
$engine = Join-Path $workspace '.ai-sop'
$target = '78658f0eb68752edd9322a0f890ea9077ea746b6'
$old = '69181cf3a2315711bd9b1a97b27d76b855da7542'
$runRoot = Join-Path $workspace '.ai-workspace/.runtime/sop-finish-runtime-pin'
$logs = Join-Path $runRoot ('apply-' + [guid]::NewGuid().ToString('N'))
[IO.Directory]::CreateDirectory($logs) | Out-Null
$before = Get-Content (Join-Path $runRoot 'before.json') -Raw | ConvertFrom-Json
$lockPath = Join-Path $workspace 'tools/ai-sop/ai-sop.lock.json'
$checkoutAttempted = $false
$result = [ordered]@{ status='FAILED';target=$target;old=$old;commands=@();rollback=$null;logs=$logs }
$exitCode = 1

function Invoke-LocalGit([string[]]$GitArguments, [string]$Label) {
    $output = & git --no-optional-locks -C $engine @GitArguments 2> (Join-Path $logs ($Label + '.stderr.log'))
    $code = $LASTEXITCODE
    $output | Set-Content (Join-Path $logs ($Label + '.stdout.log')) -Encoding utf8
    $script:result.commands += @{arguments=$GitArguments;exitCode=$code;label=$Label}
    if ($code -ne 0) { throw "GIT_FAILED:$Label exit=$code" }
    return ($output -join "`n")
}

function Assert-Frozen {
    if ((Get-FileHash (Join-Path $workspace '.git/index')).Hash -cne $before.parentIndexSha256) { throw 'PARENT_INDEX_DRIFT' }
    foreach ($file in @($before.projections) + @($before.frozen) + @($before.instructions)) {
        if ((Get-FileHash -LiteralPath $file.path).Hash -ine $file.sha256) { throw "FROZEN_DRIFT:$($file.path)" }
    }
}

try {
    $taskPath = Join-Path $PSScriptRoot '../task.json'
    $task = Get-Content $taskPath -Raw | ConvertFrom-Json
    if ($task.status -cne 'ACTIVE' -or $task.taskId -cne 's4-sop-finish-runtime-pin' -or $task.tier -cne 'T2') { throw 'ACTIVE_T2_TASK_REQUIRED' }
    if ($env:CODEX_SESSION_ID -cne $before.nativeSessionId) { throw 'ORIGINAL_NATIVE_SESSION_REQUIRED' }
    Assert-Frozen
    if ((Get-FileHash $lockPath).Hash -cne $before.lockSha256) { throw 'OLD_LOCK_DRIFT' }
    if ((Invoke-LocalGit @('rev-parse','HEAD') 'before-head') -cne $old) { throw 'OLD_HEAD_REQUIRED' }
    if (Invoke-LocalGit @('status','--porcelain=v1') 'before-status') { throw 'CLEAN_CHECKOUT_REQUIRED' }
    $origin = Invoke-LocalGit @('remote','get-url','origin') 'before-origin'
    if ($origin -cne $before.installedOrigin) { throw 'ORIGIN_DRIFT' }

    [void](Invoke-LocalGit @('fetch','--no-tags','D:/work-all/agent-sop',$target) 'fetch')
    if (Invoke-LocalGit @('diff','--name-only',$old,$target,'--','distribution/templates','skills','agents') 'projection-source-diff') { throw 'PROJECTION_SOURCE_CHANGED' }
    $checkoutAttempted = $true
    [void](Invoke-LocalGit @('checkout','--detach',$target) 'checkout')
    if ((Invoke-LocalGit @('rev-parse','HEAD') 'new-head') -cne $target) { throw 'TARGET_CHECKOUT_FAILED' }

    . (Join-Path $engine 'distribution/install-ai-sop-core.ps1')
    $lock = Get-Content $lockPath -Raw | ConvertFrom-Json
    $lock.commit = $target
    foreach ($name in @('manifest','core','bootstrap','certification')) {
        $lock.$name.blobSha256 = Get-AiSopSha256 -Path (Join-Path $engine $lock.$name.path)
    }
    $candidate = Join-Path $logs 'candidate-lock.json'
    $lock | ConvertTo-Json -Depth 20 | Set-Content $candidate -Encoding utf8NoBOM
    if (-not (Test-AiSopLock -Path $candidate)) { throw 'CANDIDATE_LOCK_SCHEMA_INVALID' }
    [IO.File]::WriteAllBytes($lockPath, [IO.File]::ReadAllBytes($candidate))
    if (-not (Test-AiSopLock -Path $lockPath)) { throw 'WRITTEN_LOCK_SCHEMA_INVALID' }

    $verifyOutput = & pwsh -NoProfile -File (Join-Path $workspace 'tools/ai-sop/install-ai-sop.ps1') -Mode Git -Action Verify -WorkspaceRoot $workspace -OutputFormat Json 2> (Join-Path $logs 'verify.stderr.log')
    $verifyExit = $LASTEXITCODE
    $verifyOutput | Set-Content (Join-Path $logs 'verify.stdout.json') -Encoding utf8
    $verify = ($verifyOutput -join "`n") | ConvertFrom-Json
    $result.officialVerify = @{exitCode=$verifyExit;result=$verify.result;commit=$verify.commit}
    if ($verifyExit -ne 0 -or $verify.result -cne 'VERIFIED' -or $verify.commit -cne $target) { throw 'OFFICIAL_TARGET_VERIFY_FAILED' }
    Assert-Frozen
    if (Invoke-LocalGit @('status','--porcelain=v1') 'after-status') { throw 'NEW_CHECKOUT_DIRTY' }
    if ((Invoke-LocalGit @('remote','get-url','origin') 'after-origin') -cne $origin) { throw 'ORIGIN_CHANGED' }
    $result.status = 'APPLIED'
    $result.newLockSha256 = (Get-FileHash $lockPath).Hash
    $exitCode = 0
} catch {
    Write-Warning ('安装维护失败，保留诊断并仅回退本次安装变更：' + $_.Exception.Message)
    $_ | Format-List * -Force | Out-String | Set-Content (Join-Path $logs 'failure.log') -Encoding utf8
    $result.reason = $_.Exception.Message
    if ($checkoutAttempted) {
        try {
            [void](Invoke-LocalGit @('checkout','--detach',$old) 'rollback-checkout')
            [IO.File]::WriteAllBytes($lockPath, [IO.File]::ReadAllBytes((Join-Path $runRoot 'lock.before.json')))
            Assert-Frozen
            $result.rollback = 'OWN_CHECKOUT_AND_LOCK_RESTORED'
        } catch {
            Write-Warning ('安装回退失败，必须保留现场：' + $_.Exception.Message)
            $_ | Format-List * -Force | Out-String | Set-Content (Join-Path $logs 'rollback-failure.log') -Encoding utf8
            $result.rollback = 'FAILED_REQUIRES_INSPECTION'
        }
    }
} finally {
    $result | ConvertTo-Json -Depth 15 | Set-Content (Join-Path $logs 'result.json') -Encoding utf8
    $result | ConvertTo-Json -Depth 15 -Compress
}
exit $exitCode
