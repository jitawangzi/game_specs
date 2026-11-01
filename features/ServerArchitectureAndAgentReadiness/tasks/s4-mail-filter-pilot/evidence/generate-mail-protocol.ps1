#requires -Version 7.0
<# 仅在独有输出中生成邮件Java和描述符，不覆盖人工Handler。 #>
[CmdletBinding()]
param()
$ErrorActionPreference='Stop'
$root=$PSScriptRoot
while(-not(Test-Path -LiteralPath (Join-Path $root 'ai-sop.ps1'))){$root=Split-Path $root -Parent;if(-not $root){throw 'ROOT_NOT_FOUND'}}
$output=Join-Path $root ('.ai-workspace/.runtime/mail-protocol-check/'+[guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $output -Force | Out-Null
Push-Location $root
try {
    $version=(& protoc --version).Trim();if($LASTEXITCODE -ne 0 -or $version -ne 'libprotoc 3.12.1'){throw 'PROTOC_VERSION_MISMATCH'}
    & protoc -I protocol/src/main/proto "--java_out=$output" "--descriptor_set_out=$output/MailMsg.desc" --include_imports --experimental_allow_proto3_optional protocol/src/main/proto/MailMsg.proto
    if($LASTEXITCODE -ne 0){throw 'MAIL_PROTOCOL_GENERATION_FAILED'}
    foreach($pair in @(@{generated='cn/game/protocol/protobuf/MailMsg.java';stored='protocol/src/main/java/cn/game/protocol/protobuf/MailMsg.java'},@{generated='MailMsg.desc';stored=(Join-Path $PSScriptRoot 'MailMsg.desc')})){
        if((Get-FileHash -LiteralPath (Join-Path $output $pair.generated)).Hash -cne (Get-FileHash -LiteralPath $pair.stored).Hash){throw 'GENERATED_ARTIFACT_MISMATCH'}
    }
    [ordered]@{status='PASSED';protoc=$version;runtime='protobuf-java:3.12.2';output=$output;protocSha256=(Get-FileHash (Get-Command protoc).Source).Hash;protoSha256=(Get-FileHash protocol/src/main/proto/MailMsg.proto).Hash;javaSha256=(Get-FileHash protocol/src/main/java/cn/game/protocol/protobuf/MailMsg.java).Hash;descriptorSha256=(Get-FileHash (Join-Path $PSScriptRoot 'MailMsg.desc')).Hash;generatorSourceSha256=(Get-FileHash protocol/src/main/java/cn/game/protocol/tool/PbProtocolGenerator.java).Hash} | ConvertTo-Json -Compress
} finally {Pop-Location}
