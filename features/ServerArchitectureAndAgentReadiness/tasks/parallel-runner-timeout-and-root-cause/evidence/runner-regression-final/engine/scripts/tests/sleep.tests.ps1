@{id=$PID;startedTicks=(Get-Process -Id $PID).StartTime.ToUniversalTime().Ticks}|ConvertTo-Json|Set-Content (Join-Path $PSScriptRoot sleeper.json)
Start-Sleep 60
