param([string]$EngineRoot)
$ErrorActionPreference='Stop'
$files=@(Get-ChildItem -LiteralPath (Join-Path $EngineRoot scripts) -Recurse -Filter *.ps1)
foreach($file in $files){$tokens=$null;$errors=$null;[void][Management.Automation.Language.Parser]::ParseFile($file.FullName,[ref]$tokens,[ref]$errors);if($errors.Count){throw ($errors|Out-String)}}
foreach($name in @('hook-process.test.mjs','bounded-map.test.mjs','fixtures/bounded-map.mjs','hook-command.test.mjs','fixtures/hook-command.mjs','run-hook-process.mjs')){& node --check (Join-Path $EngineRoot "scripts/tests/$name");if($LASTEXITCODE -ne 0){throw "NODE_SYNTAX_FAILED:$name"}}
Write-Output "PASS: $($files.Count) PowerShell files and 6 JavaScript files parsed"
