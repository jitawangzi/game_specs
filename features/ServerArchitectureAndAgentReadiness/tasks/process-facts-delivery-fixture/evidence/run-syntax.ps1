param([Parameter(Mandatory)][string]$EngineRoot)
$ErrorActionPreference='Stop'
$root=$ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($EngineRoot)
$files=@(Get-ChildItem (Join-Path $root scripts) -Recurse -File -Filter *.ps1)
foreach($file in $files){
    $tokens=$null;$errors=$null
    $null=[Management.Automation.Language.Parser]::ParseFile($file.FullName,[ref]$tokens,[ref]$errors)
    if($errors.Count){throw ($file.FullName+': '+($errors.Message -join '; '))}
}
Write-Output "PASS: $($files.Count) engine PowerShell files parsed"

. (Join-Path $root scripts/native-types.ps1)
Initialize-AiSopNativeTypes
Write-Output "PASS: platform native helpers initialized from current source"
