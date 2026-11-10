$ErrorActionPreference='Stop'
$engine='D:/work-all/agent-sop-quality'
$files=@('scripts/write-finding.ps1','scripts/workflow-transaction.ps1','scripts/review-finalization.ps1','scripts/export-review.ps1','scripts/tests/finding-writer.tests.ps1','scripts/tests/review-quality.tests.ps1')
foreach($file in $files){$tokens=$null;$errors=$null;[void][Management.Automation.Language.Parser]::ParseFile((Join-Path $engine $file),[ref]$tokens,[ref]$errors);if($errors.Count){throw ($errors|Out-String)}}
foreach($file in @('schemas/workflow-transaction.schema.json','schemas/finding.schema.json')){[void](Get-Content (Join-Path $engine $file) -Raw|ConvertFrom-Json)}
Write-Host 'PASS engine syntax: 6 PowerShell scripts and 2 JSON schemas'