#requires -Version 7.0
[CmdletBinding()]
param([ValidateSet('Basic','Runtime','All')][string]$Mode = 'All')

# 使用已安装的官方实现验证精确固定版本；日志保留在本任务私有运行目录。
$ErrorActionPreference = 'Stop'
$workspace = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../../../../../..'))
$engine = Join-Path $workspace '.ai-sop'
$expected = '78658f0eb68752edd9322a0f890ea9077ea746b6'
$runRoot = Join-Path $workspace '.ai-workspace/.runtime/sop-finish-runtime-pin'
$logs = Join-Path $runRoot ([guid]::NewGuid().ToString('N'))
[IO.Directory]::CreateDirectory($logs) | Out-Null
$result = [ordered]@{ mode=$Mode; status='FAILED'; expectedCommit=$expected; checks=0; officialVerify=$null; finishSuite=$null; dispatcher=$null; logs=$logs }
$exitCode = 1

function Assert-Condition([bool]$Condition, [string]$Code) {
    if (-not $Condition) { throw $Code }
    $script:result.checks++
}

function Read-LocalGit([string]$Repo, [string[]]$GitArguments) {
    $output = & git --no-optional-locks -C $Repo @GitArguments 2>> (Join-Path $logs 'git.stderr.log')
    $code = $LASTEXITCODE
    Assert-Condition ($code -eq 0) 'GIT_READ_FAILED'
    return ($output -join "`n")
}

function Assert-PreservedState($Before) {
    Assert-Condition ((Get-FileHash (Join-Path $workspace '.git/index')).Hash -ceq $Before.parentIndexSha256) 'PARENT_INDEX_CHANGED'
    Assert-Condition ((Read-LocalGit $workspace @('rev-parse','HEAD')) -ceq $Before.parentHead) 'PARENT_HEAD_CHANGED'
    Assert-Condition ((Read-LocalGit $workspace @('ls-files','--stage','--','.ai-sop')) -ceq $Before.stagedSopGitlink) 'STAGED_GITLINK_CHANGED'
    foreach ($file in @($Before.projections) + @($Before.frozen) + @($Before.instructions)) {
        Assert-Condition ((Get-FileHash -LiteralPath $file.path).Hash -ieq $file.sha256) 'FROZEN_OR_PROJECTION_CHANGED'
    }
    Assert-Condition ((Read-LocalGit $engine @('remote','get-url','origin')) -ceq $Before.installedOrigin) 'ORIGIN_CHANGED'
}

try {
    . (Join-Path $engine 'distribution/install-ai-sop-core.ps1')
    $lockPath = Join-Path $workspace 'tools/ai-sop/ai-sop.lock.json'
    $lock = Get-Content -LiteralPath $lockPath -Raw | ConvertFrom-Json
    $manifestPath = Join-Path $engine 'distribution/project-manifest.json'
    Assert-Condition (Test-AiSopLock -Path $lockPath) 'LOCK_SCHEMA_INVALID'
    Assert-Condition (Test-AiSopManifest -Path $manifestPath) 'MANIFEST_SCHEMA_INVALID'
    if ($Mode -in @('Basic','All')) {
        $scripts = @((Join-Path $workspace 'ai-sop.ps1'), (Join-Path $workspace 'tools/ai-sop/install-ai-sop.ps1'))
        $scripts += @(Get-ChildItem $PSScriptRoot -File -Filter '*.ps1' | Select-Object -ExpandProperty FullName)
        $scripts += @(Get-ChildItem (Join-Path $engine 'scripts') -File -Filter '*.ps1' | Select-Object -ExpandProperty FullName)
        foreach ($file in $scripts) {
            $tokens=$null; $parseErrors=$null
            [void][Management.Automation.Language.Parser]::ParseFile($file, [ref]$tokens, [ref]$parseErrors)
            Assert-Condition (@($parseErrors).Count -eq 0) 'POWERSHELL_AST_INVALID'
        }
        $policy = Join-Path $engine 'config/hook-tool-policy.json'
        Assert-Condition (Test-Json -Json (Get-Content $policy -Raw) -SchemaFile (Join-Path $engine 'schemas/hook-tool-policy.schema.json')) 'POLICY_SCHEMA_INVALID'
    }
    if ($Mode -in @('Runtime','All')) {
        $before = Get-Content (Join-Path $runRoot 'before.json') -Raw | ConvertFrom-Json
        Assert-PreservedState $before
        $verifyOutput = & pwsh -NoProfile -File (Join-Path $workspace 'tools/ai-sop/install-ai-sop.ps1') -Mode Git -Action Verify -WorkspaceRoot $workspace -OutputFormat Json 2> (Join-Path $logs 'verify.stderr.log')
        $verifyExit = $LASTEXITCODE
        $verifyOutput | Set-Content (Join-Path $logs 'verify.stdout.json') -Encoding utf8
        $verified = ($verifyOutput -join "`n") | ConvertFrom-Json
        $result.officialVerify = @{exitCode=$verifyExit;result=$verified.result;commit=$verified.commit}
        Assert-Condition ($verifyExit -eq 0 -and $verified.result -ceq 'VERIFIED') 'OFFICIAL_VERIFY_FAILED'
        Assert-Condition ($expected -cmatch '^[0-9a-f]{40}$' -and $lock.commit -ceq $expected) 'TARGET_PIN_MISMATCH'
        Assert-Condition ((Read-LocalGit $engine @('rev-parse','HEAD')) -ceq $expected -and $verified.commit -ceq $expected) 'INSTALLED_TARGET_MISMATCH'
        Assert-Condition ([string]::IsNullOrEmpty((Read-LocalGit $engine @('status','--porcelain=v1')))) 'INSTALLED_CHECKOUT_DIRTY'
        $oldLock = Get-Content (Join-Path $runRoot 'lock.before.json') -Raw | ConvertFrom-Json
        Assert-Condition ($lock.sourceUrl -ceq $oldLock.sourceUrl) 'SOURCE_URL_CHANGED'
        foreach ($name in @('manifest','core','bootstrap','certification')) {
            Assert-Condition ((Get-AiSopSha256 -Path (Join-Path $engine $lock.$name.path)) -ceq $lock.$name.blobSha256) 'OFFICIAL_DIGEST_MISMATCH'
        }
        $manifest = Get-Content $manifestPath -Raw | ConvertFrom-Json
        foreach ($name in @('toolPolicy','certification')) {
            Assert-Condition ((Get-AiSopSha256 -Path (Join-Path $engine $manifest.$name.path)) -ceq $manifest.$name.blobSha256) 'MANIFEST_DIGEST_MISMATCH'
        }
        $suite = Join-Path $engine 'scripts/tests/antigravity-finish.tests.ps1'
        Assert-Condition (Test-Path -LiteralPath $suite -PathType Leaf) 'INSTALLED_FINISH_SUITE_MISSING'
        Assert-Condition ((Get-FileHash $suite).Hash -ieq '2a4b411098daf43dfde2617fd011edd85704493fc70bec311e6f5eda03c049c0') 'APPROVED_FINISH_SUITE_HASH_MISMATCH'
        & pwsh -NoProfile -File $suite > (Join-Path $logs 'finish-suite.stdout.log') 2> (Join-Path $logs 'finish-suite.stderr.log')
        $suiteExit = $LASTEXITCODE
        $result.finishSuite = @{exitCode=$suiteExit;script=$suite;sha256=(Get-FileHash $suite).Hash}
        Assert-Condition ($suiteExit -eq 0) 'INSTALLED_FINISH_SUITE_FAILED'
        $suiteLines = @(Get-Content (Join-Path $logs 'finish-suite.stdout.log'))
        Assert-Condition (@($suiteLines | Where-Object { $_ -cmatch '^All Antigravity finish tests passed \(69 assertions\)\.$' }).Count -eq 1) 'FINISH_ASSERTION_COUNT_MISSING'
        $result.finishSuite.assertions = 69

        # 调用实际安装路径的 dispatcher；测试会话只传递结果，不启动生命周期。
        . (Join-Path $engine 'scripts/hook-dispatcher.ps1')
        $payload = Get-Content (Join-Path $engine 'scripts/tests/fixtures/hooks/antigravity-pre-tool-finish.json') -Raw | ConvertFrom-Json
        $payload.workspacePaths = @($workspace)
        $payload.conversationId = 'runtime-pin-fixture-' + [guid]::NewGuid().ToString('N')
        $registryRoots = @(
            (Get-AiSopWorkflowOwnerRegistryRoot -WorkspacePath $workspace),
            (Get-AiSopWorkflowSessionRegistryRoot -WorkspacePath $workspace),
            (Get-AiSopWorkflowCommandGrantRegistryRoot -WorkspacePath $workspace),
            (Get-AiSopWorkflowTransactionRegistryRoot -WorkspacePath $workspace),
            (Get-AiSopHookDedupRegistryRoot),
            (Get-AiSopCorrelationRoot),
            (Join-Path $workspace '.ai-workspace/specs/features/ServerArchitectureAndAgentReadiness')
        ) | Sort-Object -Unique
        function Read-LifecycleSnapshot {
            @(foreach ($registry in $registryRoots) {
                if (Test-Path -LiteralPath $registry -PathType Container) {
                    $registry + ':EXISTS'
                    Get-ChildItem -LiteralPath $registry -Recurse -File | Sort-Object FullName | ForEach-Object { $_.FullName + ':' + (Get-FileHash -LiteralPath $_.FullName).Hash }
                } else { $registry + ':ABSENT' }
            }) -join "`n"
        }
        $lifecycleBefore = Read-LifecycleSnapshot
        $payload | ConvertTo-Json -Depth 50 | & pwsh -NoProfile -File (Join-Path $engine 'scripts/hook-dispatcher.ps1') -EventHint PRE_TOOL_USE -AgentHint ANTIGRAVITY > (Join-Path $logs 'dispatcher.stdout.json') 2> (Join-Path $logs 'dispatcher.stderr.log')
        $dispatchExit = $LASTEXITCODE
        $native = Get-Content (Join-Path $logs 'dispatcher.stdout.json') -Raw | ConvertFrom-Json
        $result.dispatcher = @{exitCode=$dispatchExit;decision=$native.decision;lifecycleUnchanged=((Read-LifecycleSnapshot) -ceq $lifecycleBefore)}
        Assert-Condition ($dispatchExit -eq 0 -and $native.decision -ceq 'allow') 'ACTUAL_DISPATCHER_DENIED'
        Assert-Condition $result.dispatcher.lifecycleUnchanged 'FINISH_MUTATED_LIFECYCLE'
        Assert-PreservedState $before
    }
    $result.status = 'PASSED'
    $exitCode = 0
} catch {
    Write-Warning ('运行时验证失败，保留完整日志：' + $_.Exception.Message)
    $_ | Format-List * -Force | Out-String | Set-Content (Join-Path $logs 'failure.log') -Encoding utf8
    $result.reason = $_.Exception.Message
} finally {
    $result | ConvertTo-Json -Depth 12 | Set-Content (Join-Path $logs 'result.json') -Encoding utf8
    $result | ConvertTo-Json -Depth 12 -Compress
}
exit $exitCode
