[CmdletBinding()]
param(
    [string]$OutputDirectory = (Join-Path $env:LOCALAPPDATA 'SmoothQuotaBridge'),
    [string]$AntigravityDirectory,
    [string]$DraculaboDirectory,
    [string]$LbjlaqDirectory,
    [ValidateSet('Auto','Draculabo','Lbjlaq')][string]$AntigravityMode = 'Auto',
    [string[]]$CindyDirectories,
    [switch]$AllowLegacyModelQuota,
    [int]$StaleMinutes = 10,
    [int]$MaximumAgeMinutes = 1440
)
$ErrorActionPreference = 'Stop'
$now = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
$notes = New-Object 'System.Collections.Generic.List[string]'
$plans = @{}
$discovered = 0
$sources = [ordered]@{Draculabo=@{detected=$false;discovered=0;usable=0;displayed=0};Lbjlaq=@{detected=$false;discovered=0;usable=0;displayed=0};Cindy=@{detected=$false;discovered=0;usable=0;displayed=0}}
$duplicateSnapshots=0
$planSources=@{}
$planLabels=@{}
function Note([string]$s) { $notes.Add($s) }
function Read-Json([string]$path) {
    for($i=0;$i -lt 3;$i++) {
        try { return (Get-Content -LiteralPath $path -Raw -Encoding UTF8 | ConvertFrom-Json -ErrorAction Stop) }
        catch { if($i -eq 2) { throw 'JSON cache unreadable' }; Start-Sleep -Milliseconds 120 }
    }
}
function Hash([string]$s) {
    $sha=[Security.Cryptography.SHA256]::Create()
    try { return ([BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($s)))).Replace('-','').ToLowerInvariant() }
    finally { $sha.Dispose() }
}
function Epoch($value) {
    if($null -eq $value -or "$value" -eq '') { return 0L }
    if($value -is [datetime] -or $value -is [DateTimeOffset]) { return ([DateTimeOffset]$value).ToUnixTimeSeconds() }
    if($value -is [ValueType] -and $value -isnot [datetime] -and $value -isnot [bool]) {
        $n=[double]$value; if($n -gt 100000000000) { $n/=1000 }
        if($n -gt 0 -and $n -lt 100000000000) { return [long][Math]::Floor($n) }; return 0L
    }
    $d=[DateTimeOffset]::MinValue
    if([DateTimeOffset]::TryParse([string]$value,[Globalization.CultureInfo]::InvariantCulture,[Globalization.DateTimeStyles]::AssumeUniversal,[ref]$d)) { return $d.ToUnixTimeSeconds() }
    return 0L
}
function Numeric($v) { return ($null -ne $v -and $v -is [ValueType] -and $v -isnot [bool] -and $v -isnot [datetime] -and -not [double]::IsNaN([double]$v) -and -not [double]::IsInfinity([double]$v)) }
function Window($label,$used,$reset,$minutes,$observed) {
    if(-not (Numeric $used) -or $used -lt 0 -or $used -gt 100) { return }
    $at=Epoch $observed; $until=Epoch $reset
    if($at -le 0 -or $at -gt ($now+60) -or $now-$at -gt $MaximumAgeMinutes*60 -or ($until -gt 0 -and $until -le $now)) { return }
    $title=[string]$label
    if($title.Length -gt 100) { $title=$title.Substring(0,100) }
    if($now-$at -gt $StaleMinutes*60) { $title+=' (cached)' }
    $w=[ordered]@{label=$title;used=[Math]::Round([double]$used,2)}
    if($until -gt 0) { $w.resets_at=$until }
    if((Numeric $minutes) -and $minutes -gt 0) { $w.minutes=[double]$minutes }
    return $w
}
function Mask-Email([string]$identity) {
    $identity=$identity.Trim().ToLowerInvariant()
    if($identity -notmatch '^[a-z0-9.!#$%&*+/=?^_`{|}~-]{1,64}@[a-z0-9.-]{1,100}\.[a-z]{2,24}$'){return ''}
    $parts=$identity.Split('@')
    $local=$parts[0]
    $n=[Math]::Min(4,[Math]::Max(0,$local.Length-1))
    return ($local.Substring(0,$n)+'***@'+$parts[1])
}
function Add-Plan($key,$prefix,$seen,$windows,$source,$identity='',$service='') {
    $windows=@($windows | Where-Object { $null -ne $_ })
    if($windows.Count -eq 0) { return }
    $seen=Epoch $seen
    $id=(Hash $key).Substring(0,10)
    # Preserve the v3.1 identity internally. Masked email is presentation only.
    if(!$service){$service=$prefix}
    $masked=Mask-Email $identity
    if(!$planLabels.ContainsKey($key) -or $masked){
        $planLabels[$key]=@{id=$id;service=$service;masked=$masked;old_name="$prefix $id"}
    }
    $sources[$source].usable++
    if($plans.ContainsKey($key)){ $script:duplicateSnapshots++ }
    # Prefer latest usable account snapshot; on a tie prefer more valid windows.
    # For equal timestamps and window counts the fixed adapter order is deterministic.
    if(-not $plans.ContainsKey($key) -or $seen -gt $plans[$key].seen -or
       ($seen -eq $plans[$key].seen -and $windows.Count -gt $plans[$key].windows.Count)) {
        $plans[$key]=[ordered]@{name="$prefix $id";seen=$seen;windows=$windows}
        $planSources[$key]=$source
    }
}
function Get-AgRoot {
    if($LbjlaqDirectory) { return $LbjlaqDirectory }
    if($AntigravityDirectory) { return $AntigravityDirectory }
    if($env:ABV_DATA_DIR) { return $env:ABV_DATA_DIR.Trim().Trim('"') }
    $pointer=$env:ABV_DATA_DIR_POINTER_FILE
    if(-not $pointer) { $pointer=Join-Path $env:USERPROFILE '.antigravity_tools_location' }
    if(Test-Path -LiteralPath $pointer -PathType Leaf) {
        $p=(Get-Content -LiteralPath $pointer -Raw -Encoding UTF8).Trim().Trim('"')
        if($p) { return $p }
    }
    return (Join-Path $env:USERPROFILE '.antigravity_tools')
}
function Read-LegacyAntigravity {
    $root=Get-AgRoot
    if(-not (Test-Path -LiteralPath (Join-Path $root 'accounts.json') -PathType Leaf)) { return }
    $sources.Lbjlaq.detected=$true
    try { $index=Read-Json (Join-Path $root 'accounts.json') } catch { Note 'Antigravity index unreadable'; return }
    if($null -eq $index.PSObject.Properties['accounts']) { Note 'Antigravity index schema unsupported'; return }
    foreach($entry in @($index.accounts)) {
        if($null -eq $entry) { continue }
        $script:discovered++
        $sources.Lbjlaq.discovered++
        $id=[string]$entry.id
        if($id -notmatch '^[A-Za-z0-9_-]{1,128}$') { Note 'Antigravity invalid account id'; continue }
        try { $a=Read-Json (Join-Path (Join-Path $root 'accounts') "$id.json") } catch { Note 'Antigravity account cache unreadable'; continue }
        if($a.id -ne $id -or $a.disabled -eq $true -or $a.quota.is_forbidden -eq $true) { Note 'Antigravity disabled, forbidden or mismatched account omitted'; continue }
        $q=$a.quota; if(-not $q) { Note 'Antigravity account has no quota';continue }
        $windows=@(); $seen=Epoch $q.last_updated; $bucketSeen=@{}
        foreach($g in @($q.quota_groups)) {
            foreach($b in @($g.buckets)) {
                if(-not $b.bucket_id -or -not (Numeric $b.remaining_fraction) -or $b.remaining_fraction -lt 0 -or $b.remaining_fraction -gt 1) { continue }
                $at=$b.observed_at; if(-not $at){$at=$q.last_updated}
                $k=[string]$b.bucket_id; $t=Epoch $at
                $minutes=0; if($b.window -eq '5h'){$minutes=300}; if($b.window -eq 'weekly'){$minutes=10080}
                $w=Window "$($g.display_name) - $($b.window)" (100*(1-[double]$b.remaining_fraction)) $b.reset_time $minutes $at
                if($w -and (-not $bucketSeen.ContainsKey($k) -or $t -gt $bucketSeen[$k].at)) { $bucketSeen[$k]=@{at=$t;window=$w} }
            }
        }
        if($bucketSeen.Count) { $windows=@($bucketSeen.GetEnumerator() | Sort-Object Name | ForEach-Object {$_.Value.window}); $seen=($bucketSeen.Values | ForEach-Object {$_.at} | Measure-Object -Maximum).Maximum }
        elseif($AllowLegacyModelQuota -and @($q.quota_groups | Where-Object {$_}).Count -eq 0) {
            $ids=@{};foreach($m in @($q.models)) {
                if(!$m.name -or $ids.ContainsKey([string]$m.name) -or -not (Numeric $m.percentage) -or $m.percentage -lt 0 -or $m.percentage -gt 100){continue}
                $ids[[string]$m.name]=$true; $label=$m.display_name; if(-not $label){$label=$m.name}
                $windows+=@(Window "$label (legacy)" (100-[double]$m.percentage) $m.reset_time 0 $q.last_updated)
            }
        }
        else { Note 'Antigravity no usable group quotas; legacy fallback disabled or expired' }
        $identity=([string]$a.email).Trim().ToLowerInvariant()
        $key="ag:$identity"; if(!$identity){$key="ag:lbjlaq-id:$id"}
        Add-Plan $key 'AG' $seen $windows 'Lbjlaq' $identity 'Gemini'
    }
}
function Read-Draculabo {
    $root=$DraculaboDirectory
    if(!$root){$root=$AntigravityDirectory}
    if(!$root){$root=Join-Path $env:USERPROFILE '.antigravity-agent'}
    $db=Join-Path $root 'cloud_accounts.db'
    if(!(Test-Path -LiteralPath $db -PathType Leaf)){return}
    $sources.Draculabo.detected=$true
    try {
        if(-not ('QuotaSqlite' -as [type])){Add-Type -Path (Join-Path $PSScriptRoot 'SQLiteReadOnly.cs')}
        $rows=[QuotaSqlite]::ReadAg($db)
    } catch {Note 'Draculabo read-only quota database unavailable';return}
    foreach($row in $rows){
        $script:discovered++
        $sources.Draculabo.discovered++
        if($row.Status -eq 'expired'){Note 'Draculabo expired account omitted';continue}
        if($row.Provider -notin @('google','anthropic')){Note 'Draculabo unknown provider omitted';continue}
        if(!$row.Snapshot){Note 'Draculabo account has no usable quota cache';continue}
        try{$q=$row.Snapshot | ConvertFrom-Json -ErrorAction Stop}catch{Note 'Draculabo quota unreadable or encrypted';continue}
        if($q.is_forbidden -eq $true -or $q.isForbidden -eq $true){continue}
        $groups=$q.quota_groups;if(!$groups){$groups=$q.quotaGroups}
        $bucketSeen=@{}
        foreach($g in @($groups)){
            $label=$g.display_name;if(!$label){$label=$g.displayName}
            foreach($b in @($g.buckets)){
                $k=$b.bucket_id;if(!$k){$k=$b.bucketId};if(!$k){continue}
                $fraction=$b.remaining_fraction;if($null -eq $fraction){$fraction=$b.remainingFraction}
                if(!(Numeric $fraction) -or $fraction -lt 0 -or $fraction -gt 1){continue}
                $at=$b.observed_at;if(!$at){$at=$b.observedAt}
                $reset=$b.reset_time;if(!$reset){$reset=$b.resetTime}
                if((Epoch $reset) -le $now){continue}
                $minutes=0;if($b.window -eq '5h'){$minutes=300};if($b.window -eq 'weekly'){$minutes=10080}
                $w=Window "$label - $($b.window)" (100*(1-[double]$fraction)) $reset $minutes $at
                $t=Epoch $at
                if($w -and (!$bucketSeen.ContainsKey($k) -or $t -gt $bucketSeen[$k].at)){$bucketSeen[$k]=@{at=$t;window=$w}}
            }
        }
        if(!$bucketSeen.Count){Note 'Draculabo account has no current timestamped group quotas';continue}
        $windows=@($bucketSeen.GetEnumerator() | Sort-Object Name | ForEach-Object {$_.Value.window})
        $seen=($bucketSeen.Values | ForEach-Object {$_.at} | Measure-Object -Maximum).Maximum
        $identity=([string]$row.Email).Trim().ToLowerInvariant()
        $key="ag:$identity"
        if($row.Provider -eq 'anthropic'){$key="ag:anthropic:$identity"}
        if(!$identity){$key="ag:draculabo-id:$($row.Provider):$($row.Id)"}
        $service='Gemini';if($row.Provider -eq 'anthropic'){$service='AG Claude'}
        Add-Plan $key 'AG' $seen $windows 'Draculabo' $identity $service
    }
}
function Codex-Label($bucket,$kind,$minutes) {
    $duration=$kind
    if($minutes -eq 300){$duration='5-hour limit'}
    elseif($minutes -eq 10080){$duration='Weekly limit'}
    if($bucket -eq 'codex' -or !$bucket){return $duration}
    return "$bucket - $duration"
}
function Codex-Windows($raw) {
    $out=@(); $table=$raw.appServerBuckets
    if($table) {
        foreach($p in $table.PSObject.Properties) {
            $b=$p.Value; $at=$b.updatedAt
            if(!$at){continue}
            foreach($kind in @('primary','secondary')) {
                $w=$b.$kind; if(!$w){continue}
                $m=$w.windowMinutes; if(!$m){$m=$w.windowDurationMins}
                $label=$b.limitName;if(!$label){$label=$p.Name}
                $out+=@(Window (Codex-Label $label $kind $m) $w.usedPercent $w.resetsAt $m $at)
            }
        }
    } elseif($raw.source -ne 'openai-web' -and ($raw.primary -or $raw.secondary)) {
        foreach($kind in @('primary','secondary')) { $w=$raw.$kind; if($w){$m=$w.windowMinutes;if(!$m){$m=$w.windowDurationMins};$out+=@(Window (Codex-Label "codex" $kind $m) $w.usedPercent $w.resetsAt $m $raw.updatedAt)} }
    }
    # Native appServer and web can describe the same entitlement. Only use web if no native snapshot was present.
    if(!$table -and !($raw.primary -or $raw.secondary) -and $raw.webSnapshot) {
        $b=$raw.webSnapshot;foreach($kind in @('primary','secondary')){ $w=$b.$kind;if($w){$m=$w.windowMinutes;if(!$m){$m=$w.windowDurationMins};$out+=@(Window (Codex-Label "Web" $kind $m) $w.usedPercent $w.resetsAt $m $b.updatedAt)} }
    } elseif(!$table -and $raw.source -eq 'openai-web') {
        foreach($kind in @('primary','secondary')){ $w=$raw.$kind;if($w){$m=$w.windowMinutes;if(!$m){$m=$w.windowDurationMins};$out+=@(Window (Codex-Label "Web" $kind $m) $w.usedPercent $w.resetsAt $m $raw.updatedAt)} }
    }
    return $out
}
function Claude-Windows($raw) {
    $out=@()
    foreach($kind in @('fiveHour','sevenDay')) {
        $w=$raw.$kind;if(!$w){continue}
        $at=$w.updatedAt;if(!$at){$at=$raw.updatedAt}
        $m=300;$label='5h';if($kind -eq 'sevenDay'){$m=10080;$label='Weekly'}
        $out+=@(Window $label $w.utilization $w.resetsAt $m $at)
    }
    foreach($w in @($raw.scoped)) {
        if(!$w.modelDisplayName -and !$w.modelId){continue}
        $at=$w.updatedAt;if(!$at){$at=$raw.updatedAt};$name=$w.modelDisplayName;if(!$name){$name=$w.modelId}
        $out+=@(Window "$name weekly" $w.utilization $w.resetsAt 10080 $at)
    }
    return $out
}
function Read-Cindy {
    $roots=$CindyDirectories
    if(!$roots) { $roots=@((Join-Path $env:APPDATA 'CindyGlobal'),(Join-Path $env:APPDATA 'Cindy')) }
    $roots=@($roots | Select-Object -Unique | Where-Object {Test-Path -LiteralPath $_ -PathType Container})
    if(!$roots.Count){Note 'Cindy data directories not found';return}
    $sources.Cindy.detected=$true
    try { if(-not ('QuotaSqlite' -as [type])){Add-Type -Path (Join-Path $PSScriptRoot 'SQLiteReadOnly.cs')} } catch {Note 'Windows native SQLite adapter unavailable';return}
    foreach($root in $roots) {
        foreach($db in @(Get-ChildItem -LiteralPath $root -File -Filter 'cindy-*.db')) {
            $owner=$db.BaseName.Substring(6)
            $ownerKey=(Hash $owner).Substring(0,20)
            $rosterPath=Join-Path (Join-Path (Join-Path $root 'owners') $ownerKey) 'subscription-accounts.json'
            if(!(Test-Path -LiteralPath $rosterPath -PathType Leaf)){Note 'Cindy owner roster absent; database skipped';continue}
            try{$roster=Read-Json $rosterPath;$rows=[QuotaSqlite]::Read($db.FullName)}catch{Note 'Cindy read-only quota cache unavailable';continue}
            $byKey=@{};foreach($row in $rows){$byKey[$row.Key]=$row}
            foreach($provider in @('openai','anthropic')){
                $pool=$roster.pools.$provider
                $stem='codex';$prefix='Cindy Codex';if($provider -eq 'anthropic'){$stem='claude-code';$prefix='Cindy Claude'}
                foreach($a in @($pool.accounts)){
                    if(!$a.id -or [string]$a.id -notmatch '^(default|cindy-[a-f0-9]{12}-[a-f0-9-]{36})$'){continue};$script:discovered++;$sources.Cindy.discovered++
                    $key="${stem}:$($a.id)"
                    if(!$byKey.ContainsKey($key)){Note 'Cindy account has no saved quota';continue}
                    if($a.reloginIdentity){Note 'Cindy account pending relogin; omitted';continue}
                    $row=$byKey[$key]
                    try{$raw=$row.Snapshot | ConvertFrom-Json -ErrorAction Stop}catch{Note 'Cindy snapshot malformed';continue}
                    $fp=[string]$raw.accountFingerprint
                    if($fp -notmatch '^[a-fA-F0-9]{16,64}$'){Note 'Cindy quota identity unverified; omitted';continue}
                    # For linked accounts, verify the roster identity against Cindy's fingerprint contract.
                    if($a.linkedLogin) {
                        $expected=[string]$a.linkedLogin.accountKey
                        if($provider -eq 'anthropic' -and $a.linkedLogin.identity){$expected=(Hash ('claude-usage:'+[string]$a.linkedLogin.identity)).Substring(0,16)}
                        if(!$expected -or $fp -ne $expected){Note 'Cindy roster fingerprint mismatch; omitted';continue}
                    }
                    if($a.lastConfirmedIdentity -and $provider -eq 'anthropic') {
                        $expected=(Hash ('claude-usage:'+[string]$a.lastConfirmedIdentity)).Substring(0,16)
                        if($fp -ne $expected){Note 'Cindy last confirmed identity mismatch; omitted';continue}
                    }
                    if($provider -eq 'openai'){$windows=@(Codex-Windows $raw)}else{$windows=@(Claude-Windows $raw)}
                    # Only identities already verified against the saved quota fingerprint.
                    $identity=''
                    if($a.linkedLogin){$identity=[string]$a.linkedLogin.identity}
                    if(!$identity -and $provider -eq 'anthropic'){$identity=[string]$a.lastConfirmedIdentity}
                    $service='Codex';if($provider -eq 'anthropic'){$service='Claude'}
                    Add-Plan ("cindy:${provider}:$fp") $prefix $row.UpdatedAt $windows 'Cindy' $identity $service
                }
            }
        }
    }
}
function Write-Atomic($path,$data) {
    # Windows PowerShell 5.1 can marshal $null to an empty string for File.Replace.
    # Supply a real, unique backup path on the same volume instead.
    $path=[IO.Path]::GetFullPath($path)
    $suffix="$PID."+[Guid]::NewGuid().ToString('N')
    $tmp="$path.$suffix.tmp"
    $backup="$path.$suffix.bak"
    try{
        [IO.File]::WriteAllText($tmp,($data | ConvertTo-Json -Depth 12), (New-Object Text.UTF8Encoding($false)))
        for($attempt=0;$attempt -lt 4;$attempt++){
            try{
                if([IO.File]::Exists($path)){[IO.File]::Replace($tmp,$path,$backup)}else{[IO.File]::Move($tmp,$path)}
                break
            }catch{
                if($attempt -eq 3){throw}
                Start-Sleep -Milliseconds (100*($attempt+1))
            }
        }
    }finally{
        if([IO.File]::Exists($tmp)){try{[IO.File]::Delete($tmp)}catch{}}
        # Only discard the backup when the destination is present.
        if([IO.File]::Exists($backup) -and [IO.File]::Exists($path)){try{[IO.File]::Delete($backup)}catch{}}
    }
}
function Apply-AccountNames {
    $indexPath=Join-Path $OutputDirectory 'account-labels.json'
    $nickPath=Join-Path $OutputDirectory 'nicknames.json'
    $registry=@{};$max=@{};$nick=@{}
    if(Test-Path -LiteralPath $indexPath -PathType Leaf){
        try{
            $old=Read-Json $indexPath
            foreach($r in @($old.accounts)){
                if($r.id -notmatch '^[a-f0-9]{10}$' -or $r.service -notin @('Gemini','AG Claude','Codex','Claude') -or $r.number -lt 1){continue}
                $registry[[string]$r.id]=[ordered]@{id=[string]$r.id;service=[string]$r.service;number=[int]$r.number;masked_email=[string]$r.masked_email;old_name=[string]$r.old_name;name=[string]$r.name;active=$false}
                if(!$max.ContainsKey($r.service) -or $r.number -gt $max[$r.service]){$max[$r.service]=[int]$r.number}
            }
        }catch{throw 'Account label registry unreadable. Keep account-labels.json and restore a valid copy.'}
    }
    if(Test-Path -LiteralPath $nickPath -PathType Leaf){
        try{
            $stored=Read-Json $nickPath
            foreach($p in $stored.nicknames.PSObject.Properties){
                if($p.Name -match '^[a-f0-9]{10}$' -and $p.Value -is [string] -and $p.Value.Trim().Length -in (1..48) -and $p.Value -notmatch '[\x00-\x1f\x7f]'){$nick[$p.Name]=$p.Value.Trim()}
            }
        }catch{Note 'Nickname file unreadable; automatic names used for this run'}
    }
    $candidate=@{}
    foreach($key in @($plans.Keys | Sort-Object)){
        $meta=$planLabels[$key];$id=$meta.id;$service=$meta.service
        if(!$registry.ContainsKey($id)){
            if(!$max.ContainsKey($service)){$max[$service]=0}
            $max[$service]++
            $registry[$id]=[ordered]@{id=$id;service=$service;number=$max[$service];masked_email='';old_name=$meta.old_name;name='';active=$true}
        }
        $r=$registry[$id];$r.active=$true
        if($meta.masked){$r.masked_email=$meta.masked}
        $label="Account $($r.number)"
        if($r.masked_email){$label=$r.masked_email}
        if($nick.ContainsKey($id)){$label=$nick[$id]}
        $candidate[$key]="$service - $label"
    }
    # Names are Smooth's service identity. Ensure even duplicate nicknames cannot collapse accounts.
    $usedNames=@{}
    foreach($key in @($plans.Keys | Sort-Object)){
        $meta=$planLabels[$key];$r=$registry[$meta.id];$name=$candidate[$key]
        if($usedNames.ContainsKey($name)){$name="$name (#$($r.number))"}
        $baseName=$name;$counter=1
        while($usedNames.ContainsKey($name)){$name="$baseName [$($r.id)-$counter]";$counter++}
        $usedNames[$name]=$true
        $r.name=$name;$plans[$key].name=$name
    }
    Write-Atomic $indexPath @{accounts=@($registry.Values | Sort-Object {$_.service},{$_.number})}
}

if($MaximumAgeMinutes -lt $StaleMinutes -or $StaleMinutes -lt 1){throw 'Invalid cache age settings'}
[IO.Directory]::CreateDirectory($OutputDirectory)|Out-Null
if($AntigravityMode -ne 'Lbjlaq'){try{Read-Draculabo}catch{Note 'Draculabo adapter failed'}}
if($AntigravityMode -ne 'Draculabo'){try{Read-LegacyAntigravity}catch{Note 'Lbjlaq adapter failed'}}
if(!$sources.Draculabo.detected -and !$sources.Lbjlaq.detected){Note 'No supported Antigravity quota store found'}
try{Read-Cindy}catch{Note 'Cindy adapter failed'}
Apply-AccountNames
$accounts=@($plans.Values | Sort-Object {$_.name})
foreach($source in $planSources.Values){$sources[$source].displayed++}
Write-Atomic (Join-Path $OutputDirectory 'ai-limits.json') @{accounts=$accounts}
Write-Atomic (Join-Path $OutputDirectory 'status.json') @{bridge_version=3;bridge_release='3.2.1';updated_at=$now;discovered=$discovered;displayed=$accounts.Count;duplicate_snapshots=$duplicateSnapshots;antigravity_mode=$AntigravityMode;sources=$sources;notes=@($notes.ToArray())}
Write-Host "Quota bridge: $($accounts.Count) accounts displayed, $discovered discovered."
Write-Host (Join-Path $OutputDirectory 'ai-limits.json')
