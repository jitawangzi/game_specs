$info=[Diagnostics.ProcessStartInfo]::new((Get-Process -Id $PID).Path)
$info.UseShellExecute=$false;$info.CreateNoWindow=$true
foreach($a in @('-NoProfile','-Command','Write-Output "held-output"; Start-Sleep 12')){$info.ArgumentList.Add($a)}
$p=[Diagnostics.Process]::Start($info)
@{id=$p.Id;startedTicks=$p.StartTime.ToUniversalTime().Ticks}|ConvertTo-Json|Set-Content (Join-Path $PSScriptRoot descendant.json)
exit 0
