$ErrorActionPreference='Stop'
$root='D:/work-all/.tmp/clean-build-doc-retry-20261108-r2'
$snapshot=Get-Content (Join-Path $root 'evidence/config-inputs.json') -Raw|ConvertFrom-Json
foreach($inputFile in $snapshot){
    $actual=(Get-FileHash (Join-Path (Join-Path $root configs) $inputFile.path)).Hash.ToLowerInvariant()
    if($actual -cne $inputFile.sha256){throw ('生成期间输入变化: '+$inputFile.path)}
}
$artifacts=@(foreach($module in @('util','protocol','core','game','login','simulationclient')){
    $jarName=if($module -in @('game','login')){$module+'.jar'}else{$module+'-1.0.jar'}
    $path=Join-Path $root ('checkout/'+$module+'/target/'+$jarName)
    $zip=[IO.Compression.ZipFile]::OpenRead($path)
    try {
        $count=@($zip.Entries|Where-Object FullName -like '*.class').Count
        if(-not $count){throw ('模块无编译类: '+$module)}
        if($module -eq 'protocol' -and -not $zip.GetEntry('cn/game/protocol/protobuf/PbProtocol.class')){throw '协议路由未入包'}
        if($module -in @('game','login') -and -not $zip.GetEntry('xml/GlobalConst.xml')){throw ('配置资源未入包: '+$module)}
        @{module=$module;classes=$count;sha256=(Get-FileHash $path).Hash.ToLowerInvariant()}
    } finally {$zip.Dispose()}
})
[IO.File]::WriteAllText((Join-Path $root 'evidence/artifacts.json'),($artifacts|ConvertTo-Json -Depth 5))
Write-Output ('PASS: '+$snapshot.Count+'份配置/工具输入未变化；六模块JAR含编译类、协议路由与配置资源，摘要已保存。')
