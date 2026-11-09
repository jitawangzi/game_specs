param($Engine,$Root,$Id,$Go)
. (Join-Path $Engine scripts/workflow-transaction.ps1)
$limit=[DateTimeOffset]::UtcNow.AddSeconds(10)
while(-not [IO.File]::Exists($Go)){if([DateTimeOffset]::UtcNow -gt $limit){throw 'GO_TIMEOUT'};Start-Sleep -Milliseconds 10}
foreach($i in 1..100){Write-AiSopWorkflowTextAtomic (Join-Path $Root "shared-$i.json") '{"published":true}'}
