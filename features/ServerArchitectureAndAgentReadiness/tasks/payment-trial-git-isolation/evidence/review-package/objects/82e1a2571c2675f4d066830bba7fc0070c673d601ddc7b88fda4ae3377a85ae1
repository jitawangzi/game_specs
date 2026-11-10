param([string]$Workspace,[string]$OtherRepository,[string]$OutputPath)
$ErrorActionPreference='Stop'
$saved=@{}
foreach($entry in Get-ChildItem Env:|Where-Object Name -like 'GIT_*'){$saved[$entry.Name]=$entry.Value;Remove-Item -LiteralPath ('Env:'+$entry.Name)}
try {
    $before=& git -C $OtherRepository rev-parse HEAD
    if($LASTEXITCODE){throw 'ACCEPTANCE_OTHER_REPOSITORY_INVALID'}
    $index=(Get-FileHash -LiteralPath (Join-Path $OtherRepository '.git/index')).Hash
    $tracked=(Get-FileHash -LiteralPath (Join-Path $OtherRepository tracked.txt)).Hash
    $staged=(Get-FileHash -LiteralPath (Join-Path $OtherRepository staged.txt)).Hash
    $env:GIT_DIR=Join-Path $OtherRepository '.git';$env:GIT_WORK_TREE=$OtherRepository
    $env:GIT_COMMON_DIR=Join-Path $OtherRepository '.git';$env:GIT_INDEX_FILE=Join-Path $OtherRepository '.git/index'
    $env:GIT_OBJECT_DIRECTORY=Join-Path $OtherRepository '.git/objects'
    $env:GIT_CONFIG_COUNT='1';$env:GIT_CONFIG_KEY_0='core.worktree';$env:GIT_CONFIG_VALUE_0=$OtherRepository
    $callerBefore=@(Get-ChildItem Env:|Where-Object Name -like 'GIT_*'|Sort-Object Name|Select-Object Name,Value)|ConvertTo-Json -Compress
    try { & (Join-Path $Workspace '.ai-workspace/scripts/run-payment-sensitivity.ps1') -Workspace $Workspace -OutputPath $OutputPath }
    finally {
        $callerAfter=@(Get-ChildItem Env:|Where-Object Name -like 'GIT_*'|Sort-Object Name|Select-Object Name,Value)|ConvertTo-Json -Compress
        foreach($entry in Get-ChildItem Env:|Where-Object Name -like 'GIT_*'){Remove-Item -LiteralPath ('Env:'+$entry.Name)}
        $after=& git -C $OtherRepository rev-parse HEAD
        if($LASTEXITCODE){throw 'ACCEPTANCE_OTHER_REPOSITORY_LOST'}
        $indexAfter=(Get-FileHash -LiteralPath (Join-Path $OtherRepository '.git/index')).Hash
        $trackedAfter=(Get-FileHash -LiteralPath (Join-Path $OtherRepository tracked.txt)).Hash
        $stagedAfter=(Get-FileHash -LiteralPath (Join-Path $OtherRepository staged.txt)).Hash
        $ok=$before -ceq $after -and $index -ceq $indexAfter -and $tracked -ceq $trackedAfter -and $staged -ceq $stagedAfter -and $callerBefore -ceq $callerAfter
        @{headBefore=$before;headAfter=$after;indexBefore=$index;indexAfter=$indexAfter;trackedBefore=$tracked;trackedAfter=$trackedAfter;stagedBefore=$staged;stagedAfter=$stagedAfter;callerEnvironmentUnchanged=($callerBefore -ceq $callerAfter);externalUnchanged=$ok}|ConvertTo-Json|Set-Content -LiteralPath (Join-Path $PSScriptRoot 'real-external-repository.json')
        if(-not $ok){throw 'ACCEPTANCE_EXTERNAL_REPOSITORY_CHANGED'}
    }
} finally {
    foreach($entry in Get-ChildItem Env:|Where-Object Name -like 'GIT_*'){Remove-Item -LiteralPath ('Env:'+$entry.Name)}
    foreach($name in $saved.Keys){Set-Item -LiteralPath ('Env:'+$name) -Value $saved[$name]}
}
