$ErrorActionPreference='Stop'
$checkout='D:/work-all/.tmp/clean-build-doc-retry-20261108-r2/checkout'
$generated='D:/work-all/.tmp/datachecker-installed-20261108/full-app/Server'
if((& git -C $checkout rev-parse HEAD).Trim() -cne '3a46d3398d0507fc7ebfb5e8bf1cd78ae6a160af'){throw '服务端隔离源码版本不符'}
if((& git -C "$checkout/protocol" rev-parse HEAD).Trim() -cne 'dd038dd7b90207879ef39405924516d371669790'){throw '协议隔离源码版本不符'}
$results=Get-Content D:/work-all/.tmp/datachecker-installed-20261108/results.json -Raw|ConvertFrom-Json
if(@($results.results).Count -ne 4 -or @($results.results|Where-Object {-not $_.passed}).Count){throw '已安装工具未通过退出和完整生成检查'}
$env:metafolder=$generated.Replace('/','\')
$env:workspace=$checkout.Replace('/','\')
$env:copytotarget='0'
Set-Location $checkout
& cmd /d /c "$checkout/game/tool/copy.bat"
if($LASTEXITCODE -ne 0){throw '复制生成物失败'}
if((Get-FileHash "$generated/output/java/init/ManagerHelper.java").Hash -ne (Get-FileHash "$checkout/protocol/src/main/java/cn/game/protocol/generated/helper/ManagerHelper.java").Hash){throw '本轮初始化生成物未正确复制'}
& mvn -B clean package '-DskipTests'
if($LASTEXITCODE -ne 0){throw '生成物兼容构建失败'}
Write-Output 'PASS: 本轮实际安装工具生成物完成复制及六模块干净打包；未执行JUnit或启动服务。'
