param($Engine,$Lock,$Ready)
. (Join-Path $Engine scripts/workflow-transaction.ps1)
$held=Enter-AiSopWorkflowFileLock $Lock
[IO.File]::WriteAllText($Ready,'ready')
Start-Sleep 60
