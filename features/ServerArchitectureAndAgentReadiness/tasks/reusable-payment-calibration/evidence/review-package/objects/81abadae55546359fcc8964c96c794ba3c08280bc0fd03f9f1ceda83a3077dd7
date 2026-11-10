param([string]$Source,[string]$Report,[int]$Code,[switch]$Hang)
$ErrorActionPreference='Stop'
Copy-Item -LiteralPath $Source -Destination $Report
if($Hang){Start-Sleep -Seconds 30}
exit $Code
