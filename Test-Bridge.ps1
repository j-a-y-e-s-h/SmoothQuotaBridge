# Tests against synthetic fixtures, never your real accounts.
$ErrorActionPreference='Stop'
$root=Join-Path ([IO.Path]::GetTempPath()) ('SmoothQuotaTest-'+[Guid]::NewGuid().ToString('N'))
$ag=Join-Path $root 'ag';$cindy=Join-Path $root 'empty-cindy';$out=Join-Path $root 'out'
try {
    New-Item -ItemType Directory -Path (Join-Path $ag 'accounts'),$cindy -Force | Out-Null
    $now=[DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
    $future=[DateTimeOffset]::UtcNow.AddHours(3).ToString('o')
    $past=[DateTimeOffset]::UtcNow.AddHours(-1).ToString('o')
    $index=@{accounts=@(@{id='one'},@{id='two'},@{id='deleted-duplicate'})}
    $index|ConvertTo-Json -Depth 10|Set-Content (Join-Path $ag 'accounts.json')
    $a=@{id='one';email='fixture@example.test';token=@{refresh_token='NEVER_EXPORT_SECRET'};quota=@{last_updated=$now;quota_groups=@(@{display_name='Gemini';buckets=@(@{bucket_id='gemini-5h';window='5h';remaining_fraction=0.75;reset_time=$future},@{bucket_id='gemini-weekly';window='weekly';remaining_fraction=0.0;reset_time=$future},@{bucket_id='expired';window='5h';remaining_fraction=0.2;reset_time=$past})})}}
    $a|ConvertTo-Json -Depth 10|Set-Content (Join-Path (Join-Path $ag 'accounts') 'one.json')
    $a.id='two';$a|ConvertTo-Json -Depth 10|Set-Content (Join-Path (Join-Path $ag 'accounts') 'two.json')
    & (Join-Path $PSScriptRoot 'Update-Quota.ps1') -AntigravityDirectory $ag -CindyDirectories @($cindy) -OutputDirectory $out
    $text=Get-Content -LiteralPath (Join-Path $out 'ai-limits.json') -Raw
    $data=$text|ConvertFrom-Json
    if(@($data.accounts).Count -ne 1){throw 'Expected one deduplicated account'}
    if(@($data.accounts[0].windows).Count -ne 2){throw 'Expected two valid windows only'}
    if(($data.accounts[0].windows | Where-Object {$_.minutes -eq 300}).used -ne 25){throw 'Remaining-to-used conversion wrong'}
    if(($data.accounts[0].windows | Where-Object {$_.minutes -eq 10080}).used -ne 100){throw 'Zero remaining conversion wrong'}
    if($text -match 'NEVER_EXPORT_SECRET|fixture@example.test|expired'){throw 'Secret, identity or expired quota leaked'}
    Write-Host 'PASS: group windows, zero remaining, deduplication, expiry, privacy.'
    # Explicit regression: the second run replaces both pre-existing JSON files.
    & (Join-Path $PSScriptRoot 'Update-Quota.ps1') -AntigravityDirectory $ag -CindyDirectories @($cindy) -OutputDirectory $out
    $repeat=Get-Content -LiteralPath (Join-Path $out 'ai-limits.json') -Raw | ConvertFrom-Json
    $repeatStatus=Get-Content -LiteralPath (Join-Path $out 'status.json') -Raw | ConvertFrom-Json
    if(@($repeat.accounts).Count -ne 1 -or $repeatStatus.bridge_release -ne '3.2.1'){throw 'Existing output replacement failed'}
    if(@(Get-ChildItem -LiteralPath $out -File | Where-Object {$_.Extension -in @('.tmp','.bak')}).Count){throw 'Temporary output files not cleaned up'}
    Write-Host 'PASS: repeated atomic replacement of both existing JSON files.'
    $labels=Get-Content (Join-Path $out 'account-labels.json') -Raw|ConvertFrom-Json
    if($repeat.accounts[0].name -ne 'Gemini - fixt***@example.test'){throw 'Expected masked email name'}
    $labelId=$labels.accounts[0].id
    & (Join-Path $PSScriptRoot 'Rename-Accounts.ps1') -OutputDirectory $out -Id $labelId -Nickname 'Personal' -NoRefresh
    & (Join-Path $PSScriptRoot 'Update-Quota.ps1') -AntigravityDirectory $ag -CindyDirectories @($cindy) -OutputDirectory $out
    $named=Get-Content (Join-Path $out 'ai-limits.json') -Raw|ConvertFrom-Json
    if($named.accounts[0].name -ne 'Gemini - Personal'){throw 'Nickname did not persist'}
    & (Join-Path $PSScriptRoot 'Rename-Accounts.ps1') -OutputDirectory $out -Id $labelId -Clear -NoRefresh
    Write-Host 'PASS: masked email, persistent nickname, reset to automatic name.' 
    if($env:OS -eq 'Windows_NT'){
      & (Join-Path $PSScriptRoot 'Test-Cindy.ps1') -Root $root
      $new=Join-Path $root 'draculabo';New-Item -ItemType Directory -Path $new | Out-Null
      $q=@{quota_groups=@(@{display_name='Gemini';buckets=@(@{bucket_id='one';window='5h';remaining_fraction=0.25;reset_time=$future;observed_at=($now+1)*1000},@{bucket_id='two';window='weekly';remaining_fraction=0;reset_time=$future;observed_at=($now+1)*1000},@{bucket_id='expired';window='5h';remaining_fraction=0.5;reset_time=$past;observed_at=$now*1000})})}
      $json=($q|ConvertTo-Json -Depth 10 -Compress).Replace("'","''")
      $sql="CREATE TABLE accounts(id TEXT,provider TEXT,email TEXT,quota_json TEXT,token_json TEXT,status TEXT); INSERT INTO accounts VALUES ('one','google','fixture@example.test','$json','NEVER_EXPORT_SECRET','active'); INSERT INTO accounts VALUES ('two','google','fixture@example.test','$json','NEVER_EXPORT_SECRET','active');"
      [QuotaTestDb]::Create((Join-Path $new 'cloud_accounts.db'),$sql)
      & (Join-Path $PSScriptRoot 'Update-Quota.ps1') -AntigravityDirectory $new -CindyDirectories @($cindy) -OutputDirectory $out
      $text=Get-Content (Join-Path $out 'ai-limits.json') -Raw;$d=$text|ConvertFrom-Json
      if(@($d.accounts).Count -ne 1 -or @($d.accounts[0].windows).Count -ne 2){throw 'Draculabo deduplication or expiry failed'}
      if(($d.accounts[0].windows|Where-Object {$_.minutes -eq 300}).used -ne 75){throw 'Draculabo conversion failed'}
      if($text -match 'NEVER_EXPORT_SECRET|fixture@example.test|expired'){throw 'Draculabo privacy failed'}
      Write-Host 'PASS: Draculabo SQLite adapter, deduplication, expiry, privacy.'
      # Both real path conventions beneath a temporary profile, no real account data.
      $profile=Join-Path $root 'profile'
      New-Item -ItemType Directory -Path $profile | Out-Null
      Copy-Item -LiteralPath $ag -Destination (Join-Path $profile '.antigravity_tools') -Recurse
      Copy-Item -LiteralPath $new -Destination (Join-Path $profile '.antigravity-agent') -Recurse
      $legacy=Join-Path $profile '.antigravity_tools'
      # One distinct legacy Google account; same email in the two Draculabo rows
      # is deduplicated even with surrounding whitespace/casing in legacy.
      $a.id='three';$a.email='unique@example.test'
      $a|ConvertTo-Json -Depth 10|Set-Content (Join-Path (Join-Path $legacy 'accounts') 'three.json')
      $a.id='two';$a.email=' FIXTURE@EXAMPLE.TEST '
      $a|ConvertTo-Json -Depth 10|Set-Content (Join-Path (Join-Path $legacy 'accounts') 'two.json')
      $index.accounts+=@{id='three'}
      $index|ConvertTo-Json -Depth 10|Set-Content (Join-Path $legacy 'accounts.json')
      $oldProfile=$env:USERPROFILE;$oldData=$env:ABV_DATA_DIR;$oldPointer=$env:ABV_DATA_DIR_POINTER_FILE
      try {
        $env:USERPROFILE=$profile
        Remove-Item Env:ABV_DATA_DIR,Env:ABV_DATA_DIR_POINTER_FILE -ErrorAction SilentlyContinue
        & (Join-Path $PSScriptRoot 'Update-Quota.ps1') -CindyDirectories @($cindy) -OutputDirectory $out
        $text=Get-Content (Join-Path $out 'ai-limits.json') -Raw;$d=$text|ConvertFrom-Json
        $status=Get-Content (Join-Path $out 'status.json') -Raw|ConvertFrom-Json
        if(@($d.accounts).Count -ne 2){throw 'Both-manager auto-discovery or cross-manager deduplication failed'}
        if(!$status.sources.Draculabo.detected -or !$status.sources.Lbjlaq.detected -or $status.duplicate_snapshots -ne 3){throw 'Manager detection/duplicate diagnostics incorrect'}
        if($status.sources.Draculabo.displayed -ne 1 -or $status.sources.Lbjlaq.displayed -ne 1){throw 'Source attribution incorrect'}
        if(@($d.accounts | Where-Object { @($_.windows | Where-Object {$_.minutes -eq 300 -and $_.used -eq 75}).Count -eq 1 }).Count -ne 1){throw 'Newest usable snapshot did not win'}
        if($text -match 'NEVER_EXPORT_SECRET|fixture@example.test|unique@example.test'){throw 'Cross-manager privacy failed'}
        # Verify both managers and Cindy can coexist in the same output.
        & (Join-Path $PSScriptRoot 'Update-Quota.ps1') -CindyDirectories @((Join-Path $root 'fixture-cindy')) -OutputDirectory $out
        $status=Get-Content (Join-Path $out 'status.json') -Raw|ConvertFrom-Json
        if($status.displayed -ne 4 -or $status.sources.Cindy.displayed -ne 2){throw 'Both managers plus Cindy integration failed'}
        # An explicit pin is useful when an uninstalled manager left old cache data.
        & (Join-Path $PSScriptRoot 'Update-Quota.ps1') -AntigravityMode Lbjlaq -CindyDirectories @($cindy) -OutputDirectory $out
        $status=Get-Content (Join-Path $out 'status.json') -Raw|ConvertFrom-Json
        if($status.sources.Draculabo.detected -or $status.displayed -ne 2){throw 'Source mode filter failed'}
        # If one manager is removed, Auto still works without reinstalling.
        Remove-Item -LiteralPath (Join-Path $profile '.antigravity_tools') -Recurse -Force
        & (Join-Path $PSScriptRoot 'Update-Quota.ps1') -CindyDirectories @($cindy) -OutputDirectory $out
        $status=Get-Content (Join-Path $out 'status.json') -Raw|ConvertFrom-Json
        if($status.sources.Lbjlaq.detected -or $status.displayed -ne 1){throw 'Automatic source removal detection failed'}
        Write-Host 'PASS: both-manager automatic discovery, normalized Google deduplication, newest snapshot, source filter, source removal, privacy.'
      } finally {
        $env:USERPROFILE=$oldProfile;$env:ABV_DATA_DIR=$oldData;$env:ABV_DATA_DIR_POINTER_FILE=$oldPointer
      } 
    }
}finally{if(Test-Path -LiteralPath $root){Remove-Item -LiteralPath $root -Recurse -Force}}
