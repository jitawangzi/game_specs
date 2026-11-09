param($Path,$Ready,$Release)
& {
    param([string]$Path)
    $stream=[IO.File]::Open($Path,[IO.FileMode]::Open,[IO.FileAccess]::Read,([IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete))
    $reader=$null;[IO.File]::WriteAllText($Ready,"ready");$limit=[DateTimeOffset]::UtcNow.AddSeconds(35);while(-not [IO.File]::Exists($Release)){if([DateTimeOffset]::UtcNow -gt $limit){$stream.Dispose();throw "READER_RELEASE_TIMEOUT"};Start-Sleep -Milliseconds 20}
    try {$reader=[IO.StreamReader]::new($stream);return $reader.ReadToEnd()}
    finally {if($reader){$reader.Dispose()}else{$stream.Dispose()}}
} $Path
