$ErrorActionPreference='Stop'
if(-not [OperatingSystem]::IsWindows()){throw 'This original defect probe requires Windows'}
$source=[IO.File]::ReadAllText((Join-Path $PSScriptRoot original-PhysicalPath.cs)).Replace('namespace AiSop','namespace OriginalPathProbe').Replace('public static string Resolve(string path)','public static Action OnOpened; public static string Resolve(string path)')
$anchor='uint capacity = 512;'
if($source.Split($anchor).Count -ne 2){throw 'PROBE_ANCHOR_CHANGED'}
Add-Type -TypeDefinition $source.Replace($anchor,'if (OnOpened != null) OnOpened(); '+$anchor)
Add-Type -TypeDefinition ([IO.File]::ReadAllText((Join-Path $PSScriptRoot original-AtomicFile.cs)).Replace('namespace AiSop','namespace OriginalPathProbe'))
$root=Join-Path ([IO.Path]::GetTempPath()) ('physical-original-proof-'+[guid]::NewGuid().ToString('N'));[IO.Directory]::CreateDirectory($root)|Out-Null
$target=Join-Path $root task.json;$next=Join-Path $root next.json
[IO.File]::WriteAllText($target,'old')
$before=[OriginalPathProbe.PhysicalPath]::Resolve($target)
try{
 [OriginalPathProbe.PhysicalPath]::OnOpened=[Action]{[IO.File]::WriteAllText($next,'new');[OriginalPathProbe.AtomicFile]::Publish($next,$target)}
 $during=[OriginalPathProbe.PhysicalPath]::Resolve($target)
}finally{[OriginalPathProbe.PhysicalPath]::OnOpened=$null}
$after=[OriginalPathProbe.PhysicalPath]::Resolve($target)
if($before -ne $target -or $after -ne $target -or $during -eq $target){throw 'ORIGINAL_DEFECT_NOT_REPRODUCED'}
@{sourceCommit='c2aae7573732dc4012a46144c82ecd38df82d4bf';before=$before;during=$during;after=$after;content=[IO.File]::ReadAllText($target);fixture=$root;result='ORIGINAL_DEFECT_REPRODUCED';limits='Callback inserted after old handle opened; actual original AtomicFile.Publish; Windows only'}|ConvertTo-Json
