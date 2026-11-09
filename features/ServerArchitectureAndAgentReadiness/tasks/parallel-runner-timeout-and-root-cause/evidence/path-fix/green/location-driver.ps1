param($Runner,$Caller,$Native,$Logs)
Set-Location -LiteralPath $Caller
[Environment]::CurrentDirectory=$Native
& $Runner -EngineRoot './engine' -LogRoot $Logs -Suites @('location') -Rounds 1 -TimeoutSeconds 10
exit $LASTEXITCODE
