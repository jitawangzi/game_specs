#requires -Version 7.0
param([Parameter(Mandatory)][ValidateSet('Game','Database')][string]$Suite)
$ErrorActionPreference='Stop'
$repoRoot=(Get-Location).Path
$runtime=Join-Path $repoRoot '.ai-workspace/.runtime/payment-evidence-private'
$originalConfig=$env:S2_DB_CONFIG
$configPath=Join-Path $runtime 'review-jdbc.properties'
$rawLog=Join-Path $runtime ('review-'+$Suite+'-'+[Guid]::NewGuid().ToString('N')+'.log')
$expected=if($Suite -eq 'Game'){'game/src/test/resources/payment-evidence-expected.json'}else{'game/src/test/resources/payment-evidence-database-expected.json'}
$selector=if($Suite -eq 'Game'){'PaymentEvidenceTest,PaymentIdempotencyTest,PaymentCompletionTest,PaymentFailureResponseTest,PaymentDeliveryLifecycleTest,PaymentOrderPublisherTest,PlayerSaveRiskTest'}else{'PlayerSaveDatabaseIT#agedPaymentEvidenceSurvivesColdCleanupAndReadOnlyCli+completedPaymentColdReloadDeduplicatesWithoutReplaying+offlineDeliveryCommitsBeforeReplyAndCleanup'}
$started=[DateTime]::UtcNow
try {
    if($Suite -eq 'Database') {
        $lines=[System.Collections.Generic.List[string]]::new()
        foreach($entry in @(@{prefix='';app='game'},@{prefix='login.';app='login'})) {
            $config=(Invoke-RestMethod -Uri ('http://test:9888/configs/'+$entry.app+'/default/jdbc') -NoProxy -TimeoutSec 5).configurations
            foreach($key in @('dburl','dbuser','dbpass','driverClassName')) {
                $value=[string]$config.$key
                if([string]::IsNullOrEmpty($value)){throw 'MISSING_REQUIRED_CONFIG'}
                $escaped=($value.ToCharArray() | ForEach-Object {'\u{0:x4}' -f [int]$_}) -join ''
                $lines.Add($entry.prefix+$key+'='+$escaped)
            }
        }
        [System.IO.File]::WriteAllLines($configPath,$lines,[System.Text.Encoding]::ASCII)
        $env:S2_DB_CONFIG=$configPath
    }
    $env:MAVEN_OPTS += ' -Dexec.skip=true'
    $env:JAVA_TOOL_OPTIONS='-Dlog4j.configurationFile=file:///'+($repoRoot.Replace('\','/')+'/.ai-workspace/.runtime/payment-evidence-private/review-log4j2.xml')
    & ./.ai-workspace/scripts/run-java-tests.ps1 -Project game -Test $selector -ExpectedTestsFile $expected *> $rawLog
    $code=$LASTEXITCODE
    $fresh=@(Get-ChildItem game/target/surefire-reports/TEST-*.xml | Where-Object {$_.LastWriteTimeUtc -ge $started})
    $cases=@(); $reports=@()
    foreach($file in $fresh) {
        [xml]$xml=Get-Content -LiteralPath $file.FullName -Raw
        $reports+=@{path=$file.FullName;sha256=(Get-FileHash -LiteralPath $file.FullName).Hash;tests=[int]$xml.testsuite.tests;failures=[int]$xml.testsuite.failures;errors=[int]$xml.testsuite.errors;skipped=[int]$xml.testsuite.skipped}
        foreach($case in $xml.testsuite.testcase) {
            $cases+=@{class=[string]$case.classname;method=[string]$case.name;seconds=[string]$case.time;passed=($null -eq $case.failure -and $null -eq $case.error -and $null -eq $case.skipped)}
        }
    }
    $passLines=@(Select-String -LiteralPath $rawLog -Pattern '^JAVA_TESTS_PASS:' | ForEach-Object {$_.Line})
    $expectedMethods=@(Get-Content -LiteralPath $expected -Raw | ConvertFrom-Json)
    $summary=[ordered]@{suite=$Suite;exitCode=$code;startedAt=$started.ToString('o');endedAt=[DateTime]::UtcNow.ToString('o');expectedFile=$expected;expectedMethods=$expectedMethods.Count;executed=$cases.Count;reports=$reports;testcases=$cases;gate=$passLines;rawLog=$rawLog;rawLogSha256=(Get-FileHash -LiteralPath $rawLog).Hash}
    if($Suite -eq 'Database') {
        $cleanups=@(Select-String -LiteralPath $rawLog -Pattern '数据库测试清理完成' | ForEach-Object {$_.Line})
        $summary.fixtureCleanupRecords=$cleanups
        $summary.coldEmptyAssertion='PlayerSaveDatabaseIT.java:364 Assertions.assertNull(selectByPrimaryKey(id)); each selected test returns successfully only after DatabaseFixture.clean() performs this fresh-session read.'
        $summary.fixtureColdEmptyProven=($code -eq 0 -and $cleanups.Count -eq 5 -and $cases.Count -eq 3 -and @($cases | Where-Object {-not $_.passed}).Count -eq 0)
    }
    $outFile=Join-Path $PSScriptRoot ($Suite.ToLowerInvariant()+'-results.json')
    $summary | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $outFile -Encoding utf8
    Write-Output ('REVIEW_ARTIFACT: '+$outFile)
    Write-Output ('COUNTS: suite='+$Suite+' executed='+$cases.Count+' expected='+$expectedMethods.Count+' reports='+$fresh.Count+' failures='+@($cases | Where-Object {-not $_.passed}).Count)
    $passLines | Write-Output
    if($Suite -eq 'Database') {
        foreach($case in $cases){Write-Output ('DATABASE_CASE: '+$case.class+'#'+$case.method+' passed='+$case.passed)}
        Write-Output ('FIXTURE_COLD_EMPTY: '+$summary.fixtureColdEmptyProven+' exactCleanupRecords='+$cleanups.Count)
        if(-not $summary.fixtureColdEmptyProven){throw 'FIXTURE_COLD_EMPTY_NOT_PROVEN'}
    }
    if($code -ne 0 -or $passLines.Count -ne 1 -or $cases.Count -ne $expectedMethods.Count){throw 'REVIEW_TEST_GATE_FAILED'}
} finally {
    $env:S2_DB_CONFIG=$originalConfig
    if(Test-Path -LiteralPath $configPath){Remove-Item -LiteralPath $configPath -Force}
    Write-Output ('TEMP_CONFIG_REMOVED: '+(-not (Test-Path -LiteralPath $configPath)))
}
