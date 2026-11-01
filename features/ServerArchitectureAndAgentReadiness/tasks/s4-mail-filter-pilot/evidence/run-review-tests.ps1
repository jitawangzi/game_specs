#requires -Version 7.0
<# 独立执行真实六模块编译、完整逐方法回归和隔离两库验收；每轮私有目录，不复用旧证据或配置。 #>
[CmdletBinding()]
param([ValidateSet('All','Compile','Test','Database','Benchmark','Metrics','MailTest','E2E')][string]$Mode = 'All')
$ErrorActionPreference = 'Stop'
$root = $PSScriptRoot
while (-not (Test-Path -LiteralPath (Join-Path $root 'ai-sop.ps1'))) {
    $parent = Split-Path -Parent $root
    if (-not $parent -or $parent -eq $root) { throw 'REVIEW_ROOT_NOT_FOUND' }
    $root = $parent
}
$baselineEvidence = Join-Path (Split-Path (Split-Path $PSScriptRoot -Parent) -Parent) 's4-request-timing-baseline/evidence'
$runtime = Join-Path $root ('.ai-workspace/.runtime/mail-filter-pilot/' + [guid]::NewGuid().ToString('N'))
$oldEnvironment = @{}
foreach ($name in @('MAVEN_OPTS','JAVA_TOOL_OPTIONS','S2_DB_CONFIG','S3_ARCHIVE_TEST_ROOT','S4_BENCHMARK_ROOT')) { $oldEnvironment[$name] = [Environment]::GetEnvironmentVariable($name) }
$configPath = Join-Path $runtime 'jdbc.properties'
$exitCode = 1
$summary = [ordered]@{ status='FAILED'; mode=$Mode; runtime=$runtime; compile='NOT_RUN'; suites=@(); configRemoved=$false; fixtureColdEmpty=$false; problems=@() }

function Read-Expected([string[]]$Paths) {
    $methods = @()
    foreach ($path in $Paths) {
        $resolved = if ([IO.Path]::IsPathRooted($path)) { $path } else { Join-Path $root $path }; $entries = Get-Content -LiteralPath $resolved -Raw | ConvertFrom-Json -NoEnumerate
        if ($entries -isnot [array] -or $entries.Count -eq 0) { throw 'EXPECTED_LIST_EMPTY' }
        foreach ($entry in $entries) {
            if ($entry -isnot [string] -or $entry -notmatch '^[\w.$]+#[\w]+$') { throw 'EXPECTED_METHOD_INVALID' }
            $methods += $entry
        }
    }
    if (@($methods | Sort-Object -Unique).Count -ne $methods.Count) { throw 'EXPECTED_METHOD_DUPLICATE' }
    return $methods
}

function Invoke-MethodSuite([string]$Name, [string]$Module, [string[]]$ExpectedFiles, [switch]$SelectMethods) {
    $expected = @(Read-Expected $ExpectedFiles)
    $classes = @($expected | ForEach-Object { ($_ -split '#')[0] } | Sort-Object -Unique)
    $reports = @()
    foreach ($class in $classes) {
        $report = Join-Path $root "$Module/target/surefire-reports/TEST-$class.xml"
        if (Test-Path -LiteralPath $report) { Remove-Item -LiteralPath $report }
        $reports += $report
    }
    $selector = if ($SelectMethods) {
        ($classes | ForEach-Object { $class=$_; (($class -split '\.')[-1]) + '#' + (($expected | Where-Object { ($_ -split '#')[0] -ceq $class } | ForEach-Object { ($_ -split '#')[1] }) -join '+') }) -join ','
    } else { ($classes | ForEach-Object { ($_ -split '\.')[-1] }) -join ',' }
    $started = [DateTime]::UtcNow
    $rawLog = Join-Path $runtime "$Name.log"
    & mvn -B -pl $Module -am '-DskipTests=false' '-Dmaven.test.skip=false' '-Dsurefire.failIfNoSpecifiedTests=false' "-Dtest=$selector" '-DargLine=-Xmx512m' test-compile org.apache.maven.plugins:maven-surefire-plugin:3.5.2:test *> $rawLog
    $mavenExit = $LASTEXITCODE
    $actual = @(); $problems = [Collections.Generic.List[string]]::new(); $artifacts = @()
    $reportDirectory = Join-Path $runtime "$Name-reports"
    New-Item -ItemType Directory -Path $reportDirectory | Out-Null
    foreach ($report in $reports) {
        if (-not (Test-Path -LiteralPath $report)) { $problems.Add('MISSING_REPORT:' + [IO.Path]::GetFileName($report)); continue }
        if ((Get-Item -LiteralPath $report).LastWriteTimeUtc -lt $started) { $problems.Add('STALE_REPORT:' + [IO.Path]::GetFileName($report)); continue }
        [xml]$xml = Get-Content -LiteralPath $report -Raw
        $copy = Join-Path $reportDirectory ([IO.Path]::GetFileName($report))
        Copy-Item -LiteralPath $report -Destination $copy
        $artifacts += [ordered]@{ path=$copy; sha256=(Get-FileHash -LiteralPath $copy).Hash }
        foreach ($suite in $xml.SelectNodes('//testsuite')) {
            if ([int]$suite.tests -ne @($suite.SelectNodes('testcase')).Count) { $problems.Add('SUITE_COUNT_MISMATCH:' + $suite.name) }
            if ([int]$suite.failures -gt 0 -or [int]$suite.errors -gt 0 -or [int]$suite.skipped -gt 0) { $problems.Add('SUITE_NOT_PASS:' + $suite.name) }
        }
        foreach ($case in $xml.SelectNodes('//testcase')) {
            $method = $case.GetAttribute('classname') + '#' + ($case.GetAttribute('name') -replace '\(\)$','')
            $actual += $method
            if ($case.SelectSingleNode('skipped|failure|error')) { $problems.Add('CASE_NOT_PASS:' + $method) }
        }
    }
    foreach ($method in $expected) { if (@($actual | Where-Object { $_ -ceq $method }).Count -ne 1) { $problems.Add('METHOD_COUNT_NOT_ONE:' + $method) } }
    foreach ($method in $actual) { if ($method -cnotin $expected) { $problems.Add('UNEXPECTED_METHOD:' + $method) } }
    if ($actual.Count -ne $expected.Count) { $problems.Add('TOTAL_COUNT_MISMATCH') }
    $suiteResult = [ordered]@{ suite=$Name; module=$Module; expected=$expected.Count; executed=$actual.Count; mavenExit=$mavenExit; problems=@($problems); methods=$actual; reports=$artifacts; log=$rawLog }
    $summary.suites += $suiteResult
    if ($mavenExit -ne 0 -or $problems.Count -gt 0) { throw 'FRESH_METHOD_TEST_GATE_FAILED' }
}

function Invoke-OwnedJvm([string]$Phase,[string]$Classpath,[string]$Manifest) {
    $info=[Diagnostics.ProcessStartInfo]::new(); $info.FileName=(Get-Command java).Source
    $info.UseShellExecute=$false; $info.CreateNoWindow=$true; $info.RedirectStandardOutput=$true; $info.RedirectStandardError=$true
    foreach($argument in @('-Xmx512m','-cp',$Classpath,'cn.game.games.net.game.module.mail.MailFilterColdJvm',$Phase,$Manifest)){ $info.ArgumentList.Add($argument) }
    $process=[Diagnostics.Process]::new();$process.StartInfo=$info
    try {
        if(-not $process.Start()){ throw 'MAIL_JVM_START_FAILED' }
        $stdout=$process.StandardOutput.ReadToEndAsync();$stderr=$process.StandardError.ReadToEndAsync()
        $timedOut=-not $process.WaitForExit(60000)
        if($timedOut) { $process.Kill();$process.WaitForExit() }
        [IO.File]::WriteAllText((Join-Path $runtime ('mail-'+$Phase+'.stdout.log')),$stdout.GetAwaiter().GetResult())
        [IO.File]::WriteAllText((Join-Path $runtime ('mail-'+$Phase+'.stderr.log')),$stderr.GetAwaiter().GetResult())
        if($timedOut){throw 'MAIL_JVM_TIMEOUT'}
        if($process.ExitCode -ne 0){throw ('MAIL_JVM_FAILED_'+$Phase)}
        return [ordered]@{phase=$Phase;pid=$process.Id;exitCode=$process.ExitCode}
    } finally {$process.Dispose()}
}

function Invoke-MailColdJvm {
    & mvn -B -pl game -am '-Dexec.skip=true' dependency:build-classpath '-Dmdep.outputFile=target/mail-e2e-classpath.txt' *> (Join-Path $runtime 'mail-classpath.log')
    if($LASTEXITCODE -ne 0){throw 'MAIL_CLASSPATH_FAILED'}
    $classpath=((@('util','protocol','core','game','login','simulationclient') | ForEach-Object {Join-Path $root "$_/target/classes"}) + @((Join-Path $root 'game/target/test-classes'),(Get-Content -Raw -LiteralPath (Join-Path $root 'game/target/mail-e2e-classpath.txt')).Trim())) -join [IO.Path]::PathSeparator
    $manifest=Join-Path $runtime 'mail-fixtures.properties'
    $summary.mailCold=[ordered]@{phases=@();fixtureColdEmpty=$false;scope='owned loopback; explicit authenticated session fixture, no full Login/Game cluster'}
    try {
        foreach($phase in @('A','B')){$summary.mailCold.phases+=Invoke-OwnedJvm $phase $classpath $manifest}
        $a=Get-Content -LiteralPath (Join-Path $runtime 'phase-A.json') -Raw | ConvertFrom-Json
        $b=Get-Content -LiteralPath (Join-Path $runtime 'phase-B.json') -Raw | ConvertFrom-Json
        if($a.pid -eq $b.pid -or -not $a.rowBytesUnchanged -or -not $b.rowBytesUnchanged -or $a.all -ne 13 -or $b.all -ne 13 -or $a.unread -ne 11 -or $b.unread -ne 11 -or $a.claimable -ne 4 -or $b.claimable -ne 4){throw 'MAIL_COLD_ASSERTION_FAILED'}
        $summary.mailCold.results=@($a,$b)
    } finally {
        # 即使A或B失败，清理仅凭已落盘的归属清单，逐行验证标记；不进行泛化删除。
        if(Test-Path -LiteralPath $manifest){$summary.mailCold.phases+=Invoke-OwnedJvm 'Cleanup' $classpath $manifest}
        $empty=Get-Content -LiteralPath (Join-Path $runtime 'cold-empty.json') -Raw | ConvertFrom-Json
        if(-not $empty.fixtureColdEmpty -or -not $empty.newConnections){throw 'MAIL_FIXTURE_NOT_EMPTY'}
        $summary.mailCold.fixtureColdEmpty=$true
    }
    $summary.fixtureColdEmpty=$summary.mailCold.fixtureColdEmpty -and ($Mode -eq 'E2E' -or $summary.fixtureColdEmpty)
}

try {
    New-Item -ItemType Directory -Path $runtime | Out-Null
    if ($IsWindows) {
        # 仅设置当前身份本轮新建目录，不改其他执行者目录或已有 ACL。
        $identity = [Security.Principal.WindowsIdentity]::GetCurrent().User
        $acl = [Security.AccessControl.DirectorySecurity]::new(); $acl.SetAccessRuleProtection($true, $false)
        $acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new($identity, 'FullControl', 'ContainerInherit,ObjectInherit', 'None', 'Allow'))
        Set-Acl -LiteralPath $runtime -AclObject $acl
    } else { & chmod 700 -- $runtime; if ($LASTEXITCODE -ne 0) { throw 'PRIVATE_RUNTIME_FAILED' } }
    $env:S3_ARCHIVE_TEST_ROOT = $runtime
    $env:S4_BENCHMARK_ROOT = $runtime
    $env:S2_DB_CONFIG = $null
    $env:MAVEN_OPTS = "$($oldEnvironment.MAVEN_OPTS) -Xmx1024m -Dexec.skip=true"
    $logConfig = Join-Path $runtime 'log4j2.xml'
    $logFile = (Join-Path $runtime 'private-java.log').Replace('\','/')
    $xmlPath = [Security.SecurityElement]::Escape($logFile)
    [IO.File]::WriteAllText($logConfig, ('<?xml version="1.0" encoding="UTF-8"?><Configuration status="OFF" shutdownHook="disable"><Appenders><File name="private" fileName="' + $xmlPath + '"><PatternLayout pattern="%level %msg%n%throwable"/></File></Appenders><Loggers><Root level="info"><AppenderRef ref="private"/></Root></Loggers></Configuration>'))
    $env:JAVA_TOOL_OPTIONS = '-Dlog4j.configurationFile=' + ([uri]$logConfig).AbsoluteUri
    Push-Location $root
    try {
        $paths = @('game/src/main/java/cn/game/games/net/game/helper/PaymentDedupStore.java',
            'game/src/main/java/cn/game/games/net/game/helper/PlayerDataSnapshot.java',
            'game/src/main/java/cn/game/games/net/game/helper/PlayerSnapshotWriter.java',
            'game/src/main/java/cn/game/games/net/game/helper/PlayerSaveCoordinator.java',
            'game/src/main/java/cn/game/games/net/game/handler/ServerHandler.java',
            'game/src/main/java/cn/game/games/net/game/module/player/PlayerModule.java',
            'util/src/main/java/cn/game/util/Config.java',
            'game/src/main/resources/db/migration/payment-durable-dedup-v1.sql',
            'game/src/test/java/cn/game/games/net/game/helper/PaymentDurableDedupTest.java',
            'game/src/test/java/cn/game/games/net/game/helper/PaymentDurableDedupDatabaseIT.java',
            'game/src/test/java/cn/game/games/net/game/helper/PaymentDeliveryLifecycleTest.java',
            'game/src/test/resources/payment-durable-dedup-expected.json',
            'game/src/test/resources/payment-durable-dedup-database-expected.json',
            'game/src/main/java/cn/game/games/diagnostics/PaymentArchiveEvidence.java','game/src/main/java/cn/game/games/diagnostics/PaymentArchiveStore.java',
            'game/src/main/java/cn/game/games/diagnostics/PaymentArchiveCli.java','game/src/main/java/cn/game/games/diagnostics/PaymentEvidenceCli.java',
            'game/src/test/java/cn/game/games/diagnostics/PaymentArchiveTest.java','game/src/test/java/cn/game/games/net/game/helper/PlayerSaveDatabaseIT.java',
            'login/src/test/java/cn/game/login/net/clientpacket/vertx/wechat/PaymentOrderDatabaseIT.java','payment-archive.ps1',
            'doc/01_系统架构设计全景文档.md','doc/02_开发流程与研发规范手册.md',$PSCommandPath,
            'game/src/test/resources/payment-capacity-expected.json','game/src/test/resources/payment-archive-expected.json',
            'game/src/test/resources/payment-archive-database-expected.json','login/src/test/resources/payment-idempotency-expected.json',
            'login/src/test/resources/payment-idempotency-database-expected.json')
        $summary.inputs = [ordered]@{}
        $paths += @('game/src/main/java/cn/game/games/diagnostics/PaymentCleanupCli.java','payment-cleanup-preflight.ps1',
            'game/src/test/java/cn/game/games/diagnostics/PaymentCleanupTest.java',
            'game/src/test/java/cn/game/games/net/game/helper/PaymentCleanupDurableTest.java',
            'game/src/test/java/cn/game/games/net/game/helper/PaymentCleanupDatabaseIT.java',
            'game/src/test/resources/payment-cleanup-expected.json','game/src/test/resources/payment-cleanup-database-expected.json',
            (Join-Path $baselineEvidence 'fixture-plan.json'))
        $paths += @('game/src/main/java/cn/game/games/net/game/helper/PaymentDedupSchema.java',
            'game/src/main/java/cn/game/games/diagnostics/PaymentEnablementCli.java','payment-enable-preflight.ps1',
            'game/src/test/java/cn/game/games/diagnostics/PaymentEnablementTest.java',
            'game/src/test/java/cn/game/games/net/game/helper/PaymentSchemaTest.java',
            'game/src/test/java/cn/game/games/net/game/helper/PaymentSchemaDatabaseIT.java',
            'game/src/test/resources/payment-schema-expected.json','game/src/test/resources/payment-schema-database-expected.json')
        # 所有Java/资源/构建输入进入快照，不只依赖开发者挑选的核心文件；不包含生成日志和target。
        $paths += @(Get-ChildItem util,protocol,core,game,login,simulationclient -Recurse -File | Where-Object { $_.FullName -notmatch '[\\/](target|\.git)[\\/]' -and ($_.FullName -match '[\\/]src[\\/]' -or $_.Name -eq 'pom.xml') } | ForEach-Object FullName)
        $paths += @('pom.xml','payment-legacy-inventory.ps1','game/src/test/resources/payment-database-timeout-expected.json','game/src/test/resources/payment-legacy-inventory-expected.json')
        $paths += @(Get-ChildItem -LiteralPath $baselineEvidence -File | ForEach-Object FullName)
        $paths += @((Join-Path (Split-Path $PSScriptRoot -Parent) 'acceptance.md'))
        $paths += @(Get-ChildItem -LiteralPath $PSScriptRoot -File | ForEach-Object FullName)
        foreach ($path in $paths) { $absolute=(Resolve-Path -LiteralPath $path).Path; $summary.inputs[$absolute]=(Get-FileHash -LiteralPath $absolute).Hash }
        if ($Mode -in @('All','Compile')) {
            $generated = & pwsh -NoProfile -File (Join-Path $PSScriptRoot 'generate-mail-protocol.ps1')
            if ($LASTEXITCODE -ne 0) { throw 'MAIL_PROTOCOL_GENERATION_FAILED' }
            $summary.generator = $generated | ConvertFrom-Json

            & mvn -B '-DskipTests' '-Dmaven.test.skip=false' clean test-compile *> (Join-Path $runtime 'compile.log')
            if ($LASTEXITCODE -ne 0) { throw 'REAL_SIX_MODULE_COMPILE_FAILED' }
            $summary.compile = 'PASS_ALL_SIX_MODULES_TEST_COMPILE'
        }
        if ($Mode -eq 'Metrics') {
            Invoke-MethodSuite 'Metrics' 'core' @((Join-Path $baselineEvidence 'metrics-expected.json')) -SelectMethods
            Invoke-MethodSuite 'Timing' 'game' @((Join-Path $baselineEvidence 'timing-expected.json')) -SelectMethods
        }
        if ($Mode -in @('All','Test','MailTest')) {
            Invoke-MethodSuite 'Mail' 'game' @((Join-Path $PSScriptRoot 'mail-expected.json'))
        }
        if ($Mode -in @('All','Test')) {
            Invoke-MethodSuite 'Core' 'core' @((Join-Path $baselineEvidence 'core-expected.json')) -SelectMethods
            Invoke-MethodSuite 'Timing' 'game' @((Join-Path $baselineEvidence 'timing-expected.json')) -SelectMethods
            Invoke-MethodSuite 'Game' 'game' @('game/src/test/resources/payment-capacity-expected.json','game/src/test/resources/payment-archive-expected.json','game/src/test/resources/payment-durable-dedup-expected.json','game/src/test/resources/payment-cleanup-expected.json','game/src/test/resources/payment-schema-expected.json','game/src/test/resources/payment-database-timeout-expected.json','game/src/test/resources/payment-legacy-inventory-expected.json')
            Invoke-MethodSuite 'Login' 'login' @('login/src/test/resources/payment-idempotency-expected.json')
        }
        if ($Mode -in @('All','Database','E2E')) {
            $lines = [Collections.Generic.List[string]]::new()
            foreach ($entry in @(@{prefix='';app='game'},@{prefix='login.';app='login'})) {
                $configuration = (Invoke-RestMethod -Uri ('http://test:9888/configs/'+$entry.app+'/default/jdbc') -NoProxy -TimeoutSec 5).configurations
                foreach ($name in @('dburl','dbuser','dbpass','driverClassName')) {
                    $value = [string]$configuration.$name
                    if ([string]::IsNullOrEmpty($value)) { throw 'MISSING_REQUIRED_CONFIG' }
                    # 每个字符都按 Java Properties unicode 形式转义，包括冒号、反斜杠及非 ASCII。
                    $escaped = ($value.ToCharArray() | ForEach-Object { '\u{0:x4}' -f [int]$_ }) -join ''
                    $lines.Add($entry.prefix + $name + '=' + $escaped)
                }
            }
            [IO.File]::WriteAllLines($configPath, $lines, [Text.Encoding]::ASCII)
            $env:S2_DB_CONFIG = $configPath
            if ($Mode -ne 'E2E') {
            $logStart = if (Test-Path -LiteralPath $logFile) { [IO.File]::ReadAllText($logFile).Length } else { 0 }
            Invoke-MethodSuite 'DatabaseGame' 'game' @('game/src/test/resources/payment-archive-database-expected.json','game/src/test/resources/payment-durable-dedup-database-expected.json','game/src/test/resources/payment-cleanup-database-expected.json','game/src/test/resources/payment-schema-database-expected.json','game/src/test/resources/payment-database-timeout-database-expected.json','game/src/test/resources/payment-legacy-inventory-database-expected.json',(Join-Path $baselineEvidence 'timing-database-expected.json')) -SelectMethods
            Invoke-MethodSuite 'DatabaseLogin' 'login' @('login/src/test/resources/payment-idempotency-database-expected.json') -SelectMethods
            $freshLog = [IO.File]::ReadAllText($logFile).Substring($logStart)
            $summary.fixtureColdReads = [ordered]@{
                game=([regex]::Matches($freshLog,'PAYMENT_GAME_FIXTURE_COLD_EMPTY')).Count
                login=([regex]::Matches($freshLog,'PAYMENT_LOGIN_FIXTURE_COLD_EMPTY')).Count
                archiveLogin=([regex]::Matches($freshLog,'TRUSTED_ARCHIVE_LOGIN_FIXTURE_COLD_EMPTY')).Count
                archiveBoth=([regex]::Matches($freshLog,'TRUSTED_ARCHIVE_FIXTURE_COLD_EMPTY game=1 login=1')).Count
                durable=([regex]::Matches($freshLog,'PAYMENT_DURABLE_FIXTURE_COLD_EMPTY game=1 tables=2')).Count
                cleanup=([regex]::Matches($freshLog,'PAYMENT_CLEANUP_FIXTURE_COLD_EMPTY suffix=[0-9a-f]{32} game=1 login=1 tables=2')).Count
                schema=([regex]::Matches($freshLog,'PAYMENT_SCHEMA_FIXTURE_COLD_EMPTY suffix=[0-9a-f]{32} game=1 tables=0')).Count
                inventory=([regex]::Matches($freshLog,'PAYMENT_INVENTORY_FIXTURE_COLD_EMPTY suffix=[0-9a-f]{32} game=1 login=1 tables=4')).Count
                timeout=([regex]::Matches($freshLog,'PAYMENT_TIMEOUT_FIXTURE_COLD_EMPTY suffix=[0-9a-f]{32}')).Count
            }
            # 按逐方法夹具结构清单求和，双事务/affectedRows循环算两组；不写死合计数。
            $plan = @(Get-Content -LiteralPath (Join-Path $baselineEvidence 'fixture-plan.json') -Raw | ConvertFrom-Json)
            $dbMethods = @($summary.suites | Where-Object { $_.suite -in @('DatabaseGame','DatabaseLogin') } | ForEach-Object methods)
            if ($plan.Count -ne $dbMethods.Count -or @($plan.method | Sort-Object -Unique).Count -ne $plan.Count) { throw 'FIXTURE_PLAN_INVALID' }
            $summary.fixtureExpected = [ordered]@{ game=0; login=0; archiveLogin=0; archiveBoth=0; durable=0; cleanup=0; schema=0; timeout=0; inventory=0 }
            foreach ($fixture in $plan) {
                if ($fixture.method -cnotin $dbMethods -or $fixture.runs -lt 1 -or -not $fixture.basis) { throw 'FIXTURE_PLAN_INVALID' }
                $source = [IO.File]::ReadAllText((Join-Path $root $fixture.source))
                if (-not $source.Contains(($fixture.method -split '#')[1] + '()')) { throw 'FIXTURE_PLAN_INVALID' }
                foreach ($marker in $fixture.markers) { $summary.fixtureExpected[$marker] += $fixture.runs }
            }
            $opened = @([regex]::Matches($freshLog,'PAYMENT_CLEANUP_FIXTURE_OPENED suffix=([0-9a-f]{32})') | ForEach-Object { $_.Groups[1].Value })
            $closed = @([regex]::Matches($freshLog,'PAYMENT_CLEANUP_FIXTURE_COLD_EMPTY suffix=([0-9a-f]{32})') | ForEach-Object { $_.Groups[1].Value })
            $summary.fixtureColdEmpty = $opened.Count -eq $summary.fixtureExpected.cleanup -and @($opened | Sort-Object -Unique).Count -eq $opened.Count -and @($closed | Sort-Object -Unique).Count -eq $closed.Count
            foreach ($suffix in $opened) { if (@($closed | Where-Object { $_ -ceq $suffix }).Count -ne 1) { $summary.fixtureColdEmpty=$false } }
            $schemaOpened = @([regex]::Matches($freshLog,'PAYMENT_SCHEMA_FIXTURE_OPENED suffix=([0-9a-f]{32})') | ForEach-Object { $_.Groups[1].Value })
            $schemaClosed = @([regex]::Matches($freshLog,'PAYMENT_SCHEMA_FIXTURE_COLD_EMPTY suffix=([0-9a-f]{32})') | ForEach-Object { $_.Groups[1].Value })
            if ($schemaOpened.Count -ne $summary.fixtureExpected.schema -or @($schemaOpened | Sort-Object -Unique).Count -ne $schemaOpened.Count -or @($schemaClosed | Sort-Object -Unique).Count -ne $schemaClosed.Count) { $summary.fixtureColdEmpty=$false }
            foreach ($suffix in $schemaOpened) { if (@($schemaClosed | Where-Object { $_ -ceq $suffix }).Count -ne 1) { $summary.fixtureColdEmpty=$false } }
            $timeoutOpened = @([regex]::Matches($freshLog,'PAYMENT_TIMEOUT_FIXTURE_OPENED suffix=([0-9a-f]{32})') | ForEach-Object { $_.Groups[1].Value })
            $timeoutClosed = @([regex]::Matches($freshLog,'PAYMENT_TIMEOUT_FIXTURE_COLD_EMPTY suffix=([0-9a-f]{32})') | ForEach-Object { $_.Groups[1].Value })
            if ($timeoutOpened.Count -ne $summary.fixtureExpected.timeout -or @($timeoutOpened | Sort-Object -Unique).Count -ne $timeoutOpened.Count -or @($timeoutClosed | Sort-Object -Unique).Count -ne $timeoutClosed.Count) { $summary.fixtureColdEmpty=$false }
            foreach ($suffix in $timeoutOpened) { if (@($timeoutClosed | Where-Object { $_ -ceq $suffix }).Count -ne 1) { $summary.fixtureColdEmpty=$false } }
            $inventoryOpened = @([regex]::Matches($freshLog,'PAYMENT_INVENTORY_FIXTURE_OPENED suffix=([0-9a-f]{32})') | ForEach-Object { $_.Groups[1].Value })
            $inventoryClosed = @([regex]::Matches($freshLog,'PAYMENT_INVENTORY_FIXTURE_COLD_EMPTY suffix=([0-9a-f]{32})') | ForEach-Object { $_.Groups[1].Value })
            if ($inventoryOpened.Count -ne $summary.fixtureExpected.inventory -or @($inventoryOpened | Sort-Object -Unique).Count -ne $inventoryOpened.Count -or @($inventoryClosed | Sort-Object -Unique).Count -ne $inventoryClosed.Count) { $summary.fixtureColdEmpty=$false }
            foreach ($suffix in $inventoryOpened) { if (@($inventoryClosed | Where-Object { $_ -ceq $suffix }).Count -ne 1) { $summary.fixtureColdEmpty=$false } }
            foreach ($marker in $summary.fixtureExpected.Keys) { if ($summary.fixtureColdReads[$marker] -ne $summary.fixtureExpected[$marker]) { $summary.fixtureColdEmpty=$false } }
            if (-not $summary.fixtureColdEmpty) { throw 'FIXTURE_COLD_EMPTY_NOT_PROVEN' }
            }
            Invoke-MailColdJvm
        }
        if ($Mode -in @('All','Benchmark')) {
            Invoke-MethodSuite 'Benchmark' 'game' @((Join-Path $baselineEvidence 'benchmark-expected.json')) -SelectMethods
            $benchmarkPath = Join-Path $runtime 'benchmark.json'
            $benchmark = Get-Content -LiteralPath $benchmarkPath -Raw | ConvertFrom-Json
            if ($benchmark.windows.Count -ne 24 -or -not $benchmark.resourcesClosed) { throw 'BENCHMARK_MEASUREMENT_INVALID' }
            $summary.benchmark = [ordered]@{ path=$benchmarkPath; sha256=(Get-FileHash $benchmarkPath).Hash; measurementScope=$benchmark.measurementScope; measured=@($benchmark.windows | Where-Object { $_.phase -eq 'measured' } | Select-Object instrumentation,concurrency,distribution,count,success,failure,reject,timeout,p50Nanos,p95Nanos,p99Nanos,over10ms,over10msDenominator,over10msProportion,telemetry) }
            $buildInputs = [ordered]@{}
            foreach ($module in @('util','protocol','core','game','login','simulationclient')) {
                foreach ($directory in @('classes','test-classes')) {
                    $classRoot = Join-Path $root "$module/target/$directory"
                    if (Test-Path $classRoot) { foreach ($file in Get-ChildItem $classRoot -Recurse -File | Sort-Object FullName) { $buildInputs[$file.FullName]=(Get-FileHash $file.FullName).Hash } }
                }
            }
            $summary.buildInputs=$buildInputs
            $summary.buildHash=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes(($buildInputs | ConvertTo-Json -Compress))))
        }
        $summary.sourceHash=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes(($summary.inputs | ConvertTo-Json -Compress))))
        foreach ($path in $summary.inputs.Keys) { if ((Get-FileHash -LiteralPath $path).Hash -cne $summary.inputs[$path]) { throw 'INPUT_SNAPSHOT_CHANGED' } }
        if ($Mode -eq 'All') {
            $baseline=@($summary.suites | Where-Object { $_.suite -ne 'Mail' });
            # 逐字典求和并展开方法数组，避免Measure-Object对字典键的属性适配差异。
            $baselineMethods=@($baseline | ForEach-Object { $_.methods } | ForEach-Object { $_ })
            $baselineCount=0;foreach($suite in $baseline){$baselineCount += [int]$suite.executed}
            if ($baselineCount -ne 330 -or $baselineMethods.Count -ne 330 -or @($baselineMethods | Sort-Object -Unique).Count -ne 330) { throw 'BASELINE_330_MISMATCH' }
        }
        $summary.status='PASSED'; $exitCode=0
    } finally { Pop-Location }
} catch {
    # 原始异常、Maven/JDBC日志留在私有runtime；stdout只给出固定失败码和精确门禁问题。
    $summary.privateError = $_.ToString() + [Environment]::NewLine + $_.ScriptStackTrace
    $summary.error = $_.Exception.GetType().Name
    $summary.reason = if ($_.Exception.Message -match '^(REAL_SIX_MODULE_COMPILE_FAILED|FRESH_METHOD_TEST_GATE_FAILED|EXPECTED_[A-Z_]+|INPUT_SNAPSHOT_CHANGED|MISSING_REQUIRED_CONFIG|FIXTURE_COLD_EMPTY_NOT_PROVEN|FIXTURE_PLAN_INVALID|PRIVATE_RUNTIME_FAILED|BENCHMARK_MEASUREMENT_INVALID)$') { $_.Exception.Message } else { 'RUNNER_INFRASTRUCTURE_ERROR' }
} finally {
    if (Test-Path -LiteralPath $configPath) { Remove-Item -LiteralPath $configPath -Force }
    $summary.configRemoved = -not (Test-Path -LiteralPath $configPath)
    if (-not $summary.configRemoved) { $summary.status='FAILED'; $exitCode=1; $summary.reason='TEMP_CONFIG_NOT_REMOVED' }
    foreach ($name in $oldEnvironment.Keys) { [Environment]::SetEnvironmentVariable($name,$oldEnvironment[$name]) }
    if (Test-Path -LiteralPath $runtime) { $summary | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath (Join-Path $runtime 'gate.json') -Encoding utf8 }
}
$out = [ordered]@{ status=$summary.status; mode=$Mode; compile=$summary.compile; suites=@($summary.suites | ForEach-Object { [ordered]@{ suite=$_.suite; expected=$_.expected; executed=$_.executed; mavenExit=$_.mavenExit; problems=@($_.problems | Select-Object -First 12) } }); benchmark=@($summary.benchmark.measured | Where-Object { $_.instrumentation } | Select-Object concurrency,distribution,count,p50Nanos,p95Nanos,p99Nanos,over10ms,over10msDenominator); mailCold=$summary.mailCold; sourceHash=$summary.sourceHash; buildHash=$summary.buildHash; fixtureColdEmpty=$summary.fixtureColdEmpty; fixtureColdReads=$summary.fixtureColdReads; fixtureExpected=$summary.fixtureExpected; configRemoved=$summary.configRemoved; reason=$summary.reason; artifact=(Join-Path $runtime 'gate.json') }
$out | ConvertTo-Json -Depth 6 -Compress
exit $exitCode
