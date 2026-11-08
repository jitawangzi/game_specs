$ErrorActionPreference='Stop'
$root='D:/work-all/.tmp/clean-build-doc-retry-20261108-r2'
$source='D:/work-all/game/configs'
$config=Join-Path $root 'configs'
$tool=Join-Path $config 'Server/dic_generate'
[IO.Directory]::CreateDirectory($tool)|Out-Null
# 只快照原始表和部署工具，不复制旧 output 或工程 target。
$files=@(Get-ChildItem (Join-Path $source 'Excels') -Filter '*.xlsx' -File|Where-Object Name -notlike '~$*')
$files+=Get-Item (Join-Path $source 'Server/ExcelMeta.xlsx'),(Join-Path $source 'Server/DataChecker.xlsx'),(Join-Path $source 'Server/dic_generate/Gen.jar')
$files+=Get-ChildItem (Join-Path $source 'Server/dic_generate/bin'),(Join-Path $source 'Server/dic_generate/lib') -Recurse -File
$inputs=@(foreach($file in $files){
    $relative=[IO.Path]::GetRelativePath($source,$file.FullName)
    $target=Join-Path $config $relative
    [IO.Directory]::CreateDirectory((Split-Path $target -Parent))|Out-Null
    $hash=(Get-FileHash $file.FullName).Hash
    Copy-Item -LiteralPath $file.FullName -Destination $target
    if((Get-FileHash $target).Hash -cne $hash){throw '配置输入复制期间变化'}
    @{path=$relative;sha256=$hash.ToLowerInvariant()}
})
[IO.File]::WriteAllText((Join-Path $root 'evidence/config-inputs.json'),($inputs|ConvertTo-Json -Depth 6))
$env:metafolder=Join-Path $config 'Server'
$env:workspace=Join-Path $root 'checkout'
$env:copytotarget='0'
Push-Location $tool
try {
    & ./bin/java.exe ('-Dmetafolder='+$env:metafolder) '-Dfast=false' '-DcontinueOnError=true' '-DprettyFormat=false' '-DgenTempBranch=clean_build_doc_retry_20261108' -cp '.;lib/*;Gen.jar' x.dic.App
    if($LASTEXITCODE -ne 0){throw ('配置生成失败，exit='+$LASTEXITCODE)}
} finally {Pop-Location}
# 预建目标目录，避免 xcopy 在全新检出时等待文件/目录选择。
foreach($dir in @('protocol/src/main/java/cn/game/protocol/generated/config','protocol/src/main/java/cn/game/protocol/generated/enume','protocol/src/main/java/cn/game/protocol/generated/helper','protocol/src/main/java/cn/game/protocol/generated/manager','game/src/main/resources/xml','login/src/main/resources/xml')){[IO.Directory]::CreateDirectory((Join-Path $env:workspace $dir))|Out-Null}
& (Join-Path $env:workspace 'game/tool/copy.bat')
if($LASTEXITCODE -ne 0){throw '生成物复制失败'}
Push-Location $env:workspace
try { & mvn -B clean package '-DskipTests'; exit $LASTEXITCODE } finally {Pop-Location}
