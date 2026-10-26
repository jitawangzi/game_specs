#requires -Version 7.0
$ErrorActionPreference = 'Stop'
$baseline = Get-Content (Join-Path $PSScriptRoot 'scope-baseline.json') -Raw | ConvertFrom-Json
$docPath = 'doc/01_系统架构设计全景文档.md'
$doc = [System.IO.File]::ReadAllText((Join-Path (Get-Location).Path $docPath))
$old = '孤儿订单、10 天记录清理边界和跨节点接管仍未完成。'
$new = '十天日龄删除证据风险已由 S3B 保守保留策略阻断；可信归档/容量治理、孤儿订单恢复及跨节点接管仍待后续。'
if ($doc.Contains($old) -or ([regex]::Matches($doc, [regex]::Escape($new))).Count -ne 1) {
    throw 'DOC_SENTENCE_MISMATCH'
}
# 反向替换必须逐字节还原本轮起点，排除顺手修改其他段落。
$restored = $doc.Replace($new, $old)
$hash = [Convert]::ToHexString([System.Security.Cryptography.SHA256]::HashData([System.Text.Encoding]::UTF8.GetBytes($restored)))
$expected = @($baseline.files | Where-Object path -eq $docPath)[0].sha256
if ($hash -cne $expected) { throw 'DOC_CHANGE_EXCEEDS_APPROVED_SENTENCE' }
$s3b = $doc.Substring($doc.IndexOf('### S3B：证据保留与有界离线核对'))
foreach ($required in @('不再按 finish 和十天日龄删除 PayItem', '全部订单保守保留', '未实现自动补偿、孤儿重放、跨节点接管或全平台真实性对账', '没有自动淘汰、硬数量限额或容量告警')) {
    if (-not $s3b.Contains($required)) { throw "S3B_BOUNDARY_MISSING: $required" }
}
$source = Get-Content 'game/src/main/java/cn/game/games/net/game/module/player/PlayerModule.java' -Raw
if ($source -notmatch '(?s)public void initFromDbAfter\(\)\s*\{\s*// finish.*?// 因而保留.*?// 容量.*?\s*\};') {
    throw 'RETENTION_SOURCE_REQUIRES_REVIEW'
}
foreach ($entry in @($baseline.files | Where-Object path -ne $docPath) + @($baseline.protected)) {
    if ((Get-FileHash -LiteralPath $entry.path -Algorithm SHA256).Hash -cne $entry.sha256) {
        throw "PROTECTED_FILE_CHANGED: $($entry.path)"
    }
}
if ((Get-FileHash .git/index -Algorithm SHA256).Hash -cne $baseline.rootIndexSha256) { throw 'ROOT_STAGING_CHANGED' }
$line = ($doc -split "`n")[491].TrimEnd("`r")
$expectedDiff = (@('--- a/doc/01_系统架构设计全景文档.md', '+++ b/doc/01_系统架构设计全景文档.md', '@@ -492 +492 @@', ('-' + $line.Replace($new, $old)), ('+' + $line)) -join "`n") + "`n"
$diff = [System.IO.File]::ReadAllText((Join-Path $PSScriptRoot 'docs.diff.txt')).Replace("`r`n", "`n")
if ($diff -cne $expectedDiff) { throw 'TASK_LOCAL_DIFF_MISMATCH' }
Write-Output ('DOC_ALIGNMENT_PASS: sentence=1 sourceAndOtherBatchFilesUnchanged=9 protectedOriginalFiles=' + $baseline.protected.Count + ' rootIndexUnchanged=true taskLocalDiffVerified=true')
