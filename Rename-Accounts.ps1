[CmdletBinding()]
param(
    [string]$OutputDirectory=(Join-Path $env:LOCALAPPDATA 'SmoothQuotaBridge'),
    [string]$Id,
    [string]$Nickname,
    [switch]$Clear,
    [switch]$NoRefresh
)
$ErrorActionPreference='Stop'
$index=Join-Path $OutputDirectory 'account-labels.json'
$nickFile=Join-Path $OutputDirectory 'nicknames.json'
if(!(Test-Path -LiteralPath $index -PathType Leaf)){throw 'Install v3.2 and run the bridge first.'}
$items=@((Get-Content -LiteralPath $index -Raw -Encoding UTF8 | ConvertFrom-Json).accounts | Where-Object {$_.active} | Sort-Object service,number)
if(!$items.Count){throw 'No accounts with usable quota snapshots. Refresh the source apps first.'}
$nick=@{}
if(Test-Path -LiteralPath $nickFile -PathType Leaf){
    $saved=Get-Content -LiteralPath $nickFile -Raw -Encoding UTF8 | ConvertFrom-Json
    foreach($p in $saved.nicknames.PSObject.Properties){if($p.Name -match '^[a-f0-9]{10}$' -and $p.Value -is [string]){$nick[$p.Name]=$p.Value}}
}
if(!$Id){
    $quota=@{}
    $quotaPath=Join-Path $OutputDirectory 'ai-limits.json'
    if(Test-Path -LiteralPath $quotaPath){
        foreach($a in (Get-Content -LiteralPath $quotaPath -Raw -Encoding UTF8 | ConvertFrom-Json).accounts){$quota[$a.name]=$a}
    }
    for($i=0;$i -lt $items.Count;$i++){
        $r=$items[$i]
        Write-Host "$($i+1). $($r.name)  [previous: $($r.old_name)]"
        if($quota.ContainsKey($r.name)){
            $parts=@($quota[$r.name].windows | ForEach-Object { "$($_.label): $([Math]::Round(100-[double]$_.used,2))% left" })
            Write-Host ('    '+($parts -join ' | '))
        }
    }
    $choice=Read-Host 'Select account number (Enter to exit)'
    if(!$choice){return}
    $n=0
    if(![int]::TryParse($choice,[ref]$n) -or $n -lt 1 -or $n -gt $items.Count){throw 'Invalid selection'}
    $Id=$items[$n-1].id
    $Nickname=Read-Host 'Enter nickname (or /clear to restore automatic name)'
    if($Nickname -eq '/clear'){$Clear=$true}
    elseif(!$Nickname){return}
}
if($Id -notmatch '^[a-f0-9]{10}$' -or (@($items | Where-Object {$_.id -eq $Id}).Count -eq 0)){throw 'Unknown active account ID'}
if($Clear){$nick.Remove($Id)}
else{
    if(!$Nickname -or !$Nickname.Trim() -or $Nickname.Trim().Length -gt 48 -or $Nickname -match '[\x00-\x1f\x7f]'){throw 'Nickname must contain 1-48 printable characters.'}
    $nick[$Id]=$Nickname.Trim()
}
$tmp="$nickFile.$PID.tmp";$backup="$nickFile.$PID.bak"
try{
    [IO.File]::WriteAllText($tmp,(@{nicknames=$nick}|ConvertTo-Json -Depth 4),(New-Object Text.UTF8Encoding($false)))
    if([IO.File]::Exists($nickFile)){[IO.File]::Replace($tmp,$nickFile,$backup)}else{[IO.File]::Move($tmp,$nickFile)}
}finally{
    if([IO.File]::Exists($tmp)){[IO.File]::Delete($tmp)}
    if([IO.File]::Exists($backup) -and [IO.File]::Exists($nickFile)){[IO.File]::Delete($backup)}
}
Write-Host 'Nickname saved locally. Run again to rename another account.'
$runner=Join-Path $OutputDirectory 'Run.ps1'
if(!$NoRefresh -and (Test-Path -LiteralPath $runner)){& $runner}
