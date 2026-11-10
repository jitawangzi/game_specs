param([Parameter(Mandatory)][string]$EngineRoot)
$ErrorActionPreference='Stop'
foreach($file in @('scripts/review-finalization.ps1','scripts/tests/review-quality.tests.ps1')){
    $tokens=$null;$errors=$null
    [void][Management.Automation.Language.Parser]::ParseFile((Join-Path $EngineRoot $file),[ref]$tokens,[ref]$errors)
    if($errors.Count){throw ($errors|Out-String)}
}
Write-Host 'PASS engine syntax: 2 scripts'
