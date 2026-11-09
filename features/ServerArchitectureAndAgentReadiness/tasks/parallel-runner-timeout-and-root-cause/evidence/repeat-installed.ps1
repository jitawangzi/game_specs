param([int]$Rounds=3,[int]$TimeoutSeconds=900)
$savedPath=$env:PATH
try {
$env:PATH='D:/work-all/.tmp/sop-svn-1.15.0/tools/bin;'+$env:PATH
& D:/work-all/game/server/.ai-workspace/scripts/run-sop-repeat.ps1 -EngineRoot 'D:/work-all/game/server/.ai-sop' -Rounds $Rounds -TimeoutSeconds $TimeoutSeconds
exit $LASTEXITCODE
} finally {$env:PATH=$savedPath}
