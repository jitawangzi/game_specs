param([Parameter(Mandatory)][string]$EngineRoot)
$ErrorActionPreference='Stop'
$errors=@();$count=0
Get-ChildItem (Join-Path $EngineRoot scripts) -Recurse -Filter '*.ps1' -File|ForEach-Object {
    $tokens=$null;$parseErrors=$null
    [void][Management.Automation.Language.Parser]::ParseFile($_.FullName,[ref]$tokens,[ref]$parseErrors)
    $errors+=@($parseErrors);$count++
}
if($errors.Count){$errors;exit 1}
Write-Output "PARSE_PASS: $count scripts"
