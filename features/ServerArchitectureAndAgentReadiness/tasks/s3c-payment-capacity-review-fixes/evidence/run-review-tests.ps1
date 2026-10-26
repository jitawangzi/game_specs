#requires -Version 7.0
<# 每次创建当前执行者自己的临时目录，仅运行真实 Maven 构建/测试并核对本轮逐方法 XML，不读取数据库配置。 #>
[CmdletBinding()]
param([ValidateSet('All','Compile','Test')][string]$Mode = 'All')
$ErrorActionPreference = 'Stop'
$root = $PSScriptRoot
while (-not (Test-Path -LiteralPath (Join-Path $root 'ai-sop.ps1'))) {
    $parent = Split-Path -Parent $root
    if (-not $parent -or $parent -eq $root) { throw 'REVIEW_ROOT_NOT_FOUND' }
    $root = $parent
}
$runtime = Join-Path $root ('.ai-workspace/.runtime/payment-capacity-review-fixes/' + [guid]::NewGuid().ToString('N'))
$oldMavenOpts = $env:MAVEN_OPTS
$exitCode = 1
$summary = [ordered]@{ status = 'FAILED'; mode = $Mode; runtime = $runtime; database = 'NOT_USED'; compile = 'NOT_RUN'; tests = 'NOT_RUN'; problems = @() }
try {
    New-Item -ItemType Directory -Path $runtime | Out-Null
    if ($IsWindows) {
        # 仅设置本次新建目录，不改变其他执行者目录或已有 ACL。
        $identity = [Security.Principal.WindowsIdentity]::GetCurrent().User
        $acl = [Security.AccessControl.DirectorySecurity]::new()
        $acl.SetAccessRuleProtection($true, $false)
        $rule = [Security.AccessControl.FileSystemAccessRule]::new($identity, 'FullControl', 'ContainerInherit,ObjectInherit', 'None', 'Allow')
        $acl.AddAccessRule($rule)
        Set-Acl -LiteralPath $runtime -AclObject $acl
    }
    $javaRuntime = $runtime.Replace('\','/')
    $env:MAVEN_OPTS = "$oldMavenOpts -Xmx1024m -Dexec.skip=true -DSEVER_PATH=$javaRuntime/logs -DSEVER_PATH_CYLOG=$javaRuntime/cylog"
    Push-Location $root
    try {
        $inputPaths = @(
            'game/src/main/java/cn/game/games/net/game/helper/PaymentCapacityMonitor.java',
            'game/src/main/java/cn/game/games/net/game/helper/PlayerDataSnapshot.java',
            'game/src/main/java/cn/game/games/net/game/helper/PlayerSaveCoordinator.java',
            'game/src/main/java/cn/game/games/net/game/helper/PlayerSnapshotWriter.java',
            'game/src/main/java/cn/game/games/net/game/helper/PlayerHelper.java',
            'game/src/main/java/cn/game/games/net/game/module/player/PlayerModule.java',
            'game/src/main/java/cn/game/games/net/game/module/recharge/PayItem.java',
            'game/src/main/java/cn/game/games/diagnostics/PaymentEvidenceCli.java',
            'game/src/test/java/cn/game/testsupport/PaymentCapacityProbeModule.java',
            'game/src/test/resources/payment-capacity-expected.json',
            'game/src/test/resources/payment-evidence-expected.json',
            'login/src/test/resources/payment-idempotency-expected.json',
            'doc/01_系统架构设计全景文档.md', 'doc/02_开发流程与研发规范手册.md', $PSCommandPath
        )
        foreach ($manifest in @('game/src/test/resources/payment-capacity-expected.json','login/src/test/resources/payment-idempotency-expected.json')) {
            foreach ($class in @(Get-Content $manifest -Raw | ConvertFrom-Json | ForEach-Object { ($_ -split '#')[0] } | Sort-Object -Unique)) {
                $module = if ($class.StartsWith('cn.game.login.')) { 'login' } else { 'game' }
                $inputPaths += "$module/src/test/java/$($class.Replace('.','/')).java"
            }
        }
        $summary.inputs = [ordered]@{}
        foreach ($path in @($inputPaths | Sort-Object -Unique)) {
            $absolute = (Resolve-Path -LiteralPath $path).Path
            $summary.inputs[$absolute] = (Get-FileHash -LiteralPath $absolute -Algorithm SHA256).Hash
        }
        if ($Mode -in @('All','Compile')) {
            & mvn -B '-DskipTests' '-Dmaven.test.skip=false' test-compile *> (Join-Path $runtime 'compile.log')
            if ($LASTEXITCODE -ne 0) { throw "REAL_COMPILE_FAILED_EXIT_$LASTEXITCODE" }
            $summary.compile = 'PASS_ALL_SIX_MODULES_TEST_COMPILE'
        }
        if ($Mode -in @('All','Test')) {
            $expected = @()
            foreach ($path in @('game/src/test/resources/payment-capacity-expected.json', 'login/src/test/resources/payment-idempotency-expected.json')) {
                $entries = Get-Content -LiteralPath $path -Raw | ConvertFrom-Json -NoEnumerate
                if ($entries -isnot [array] -or $entries.Count -eq 0) { throw 'EXPECTED_LIST_EMPTY' }
                foreach ($entry in $entries) {
                    if ($entry -isnot [string] -or $entry -notmatch '^[\w.$]+#[\w]+$') { throw 'EXPECTED_METHOD_INVALID' }
                    $expected += $entry
                }
            }
            if (@($expected | Sort-Object -Unique).Count -ne $expected.Count) { throw 'EXPECTED_METHOD_DUPLICATE' }
            $classes = @($expected | ForEach-Object { ($_ -split '#')[0] } | Sort-Object -Unique)
            $reports = @()
            foreach ($class in $classes) {
                $module = if ($class.StartsWith('cn.game.login.')) { 'login' } else { 'game' }
                $report = Join-Path $root "$module/target/surefire-reports/TEST-$class.xml"
                # 仅移除明确选中类的生成报告；旧报告不可能满足本轮门禁。
                if (Test-Path -LiteralPath $report) { Remove-Item -LiteralPath $report }
                $reports += $report
            }
            $started = [DateTime]::UtcNow
            $selector = ($classes | ForEach-Object { ($_ -split '\.')[-1] }) -join ','
            $forkOptions = "-Xmx512m -DSEVER_PATH=$javaRuntime/logs -DSEVER_PATH_CYLOG=$javaRuntime/cylog"
            & mvn -B -pl game,login -am '-DskipTests=false' '-Dmaven.test.skip=false' '-Dsurefire.failIfNoSpecifiedTests=false' "-Dtest=$selector" "-DargLine=$forkOptions" test-compile org.apache.maven.plugins:maven-surefire-plugin:3.5.2:test *> (Join-Path $runtime 'test.log')
            $mavenExit = $LASTEXITCODE
            $actual = @()
            $problems = [Collections.Generic.List[string]]::new()
            $copiedReports = @()
            New-Item -ItemType Directory -Path (Join-Path $runtime 'reports') | Out-Null
            foreach ($report in $reports) {
                if (-not (Test-Path -LiteralPath $report)) { $problems.Add('MISSING_REPORT:' + [IO.Path]::GetFileName($report)); continue }
                if ((Get-Item -LiteralPath $report).LastWriteTimeUtc -lt $started) { $problems.Add('STALE_REPORT:' + [IO.Path]::GetFileName($report)); continue }
                [xml]$xml = Get-Content -LiteralPath $report -Raw
                $copy = Join-Path $runtime ('reports/' + [IO.Path]::GetFileName($report))
                Copy-Item -LiteralPath $report -Destination $copy
                $copiedReports += $copy
                $cases = @($xml.SelectNodes('//testcase'))
                foreach ($suite in $xml.SelectNodes('//testsuite')) {
                    if ([int]$suite.tests -ne @($suite.SelectNodes('testcase')).Count) { $problems.Add('SUITE_COUNT_MISMATCH:' + $suite.name) }
                    if ([int]$suite.failures -gt 0 -or [int]$suite.errors -gt 0 -or [int]$suite.skipped -gt 0) { $problems.Add('SUITE_NOT_PASS:' + $suite.name) }
                }
                foreach ($case in $cases) {
                    $key = $case.GetAttribute('classname') + '#' + ($case.GetAttribute('name') -replace '\(\)$','')
                    $actual += $key
                    if ($case.SelectSingleNode('skipped|failure|error')) { $problems.Add('CASE_NOT_PASS:' + $key) }
                }
            }
            foreach ($method in $expected) {
                if (@($actual | Where-Object { $_ -ceq $method }).Count -ne 1) { $problems.Add('METHOD_COUNT_NOT_ONE:' + $method) }
            }
            foreach ($method in $actual) { if ($method -cnotin $expected) { $problems.Add('UNEXPECTED_METHOD:' + $method) } }
            if ($actual.Count -ne $expected.Count) { $problems.Add('TOTAL_COUNT_MISMATCH') }
            $summary.expected = $expected.Count; $summary.executed = $actual.Count; $summary.reports = $copiedReports
            $summary.mavenExit = $mavenExit; $summary.problems = @($problems)
            if ($mavenExit -ne 0 -or $problems.Count -gt 0) { throw 'FRESH_METHOD_TEST_GATE_FAILED' }
            $summary.tests = 'PASS_FRESH_XML_EVERY_EXPECTED_METHOD_NO_SKIP'
        }
        foreach ($path in $summary.inputs.Keys) {
            if ((Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash -cne $summary.inputs[$path]) { throw 'INPUT_SNAPSHOT_CHANGED' }
        }
        $summary.status = 'PASSED'; $exitCode = 0
    } finally { Pop-Location }
} catch {
    # 不打印 Maven、JDBC、测试断言或环境配置正文；失败类型、完整问题清单及日志保留于本次私有目录。
    $summary.error = $_.Exception.GetType().Name
    $summary.reason = if ($_.Exception.Message -match '^(REAL_COMPILE_FAILED_EXIT_\d+|FRESH_METHOD_TEST_GATE_FAILED|EXPECTED_[A-Z_]+|INPUT_SNAPSHOT_CHANGED|REVIEW_ROOT_NOT_FOUND)$') { $_.Exception.Message } else { 'RUNNER_INFRASTRUCTURE_ERROR' }
} finally {
    $env:MAVEN_OPTS = $oldMavenOpts
    if (Test-Path -LiteralPath $runtime) { $summary | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath (Join-Path $runtime 'gate.json') -Encoding utf8 }
}
$out = [ordered]@{ status=$summary.status; mode=$Mode; compile=$summary.compile; tests=$summary.tests; expected=$summary.expected; executed=$summary.executed; reason=$summary.reason; problemCount=@($summary.problems).Count; problems=@($summary.problems | Select-Object -First 10); artifact=(Join-Path $runtime 'gate.json') }
$out | ConvertTo-Json -Depth 4 -Compress
exit $exitCode
