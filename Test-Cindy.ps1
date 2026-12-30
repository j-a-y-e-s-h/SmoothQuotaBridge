param([Parameter(Mandatory=$true)][string]$Root)
$ErrorActionPreference='Stop'
# Writable SQLite code is confined to this test and accepts only its synthetic temp DB.
if(-not ('QuotaTestDb' -as [type])){
Add-Type -TypeDefinition @'
using System;
using System.Text;
using System.Runtime.InteropServices;
public static class QuotaTestDb {
 [DllImport("winsqlite3.dll", CallingConvention=CallingConvention.Cdecl)] static extern int sqlite3_open_v2(byte[] p,out IntPtr db,int flags,IntPtr vfs);
 [DllImport("winsqlite3.dll", CallingConvention=CallingConvention.Cdecl)] static extern int sqlite3_exec(IntPtr db,byte[] sql,IntPtr cb,IntPtr arg,IntPtr error);
 [DllImport("winsqlite3.dll", CallingConvention=CallingConvention.Cdecl)] static extern int sqlite3_close(IntPtr db);
 public static void Create(string path,string sql) {
   IntPtr db=IntPtr.Zero;
   try { if(sqlite3_open_v2(Encoding.UTF8.GetBytes(path+"\0"),out db,6,IntPtr.Zero)!=0) throw new Exception("Fixture open");
     if(sqlite3_exec(db,Encoding.UTF8.GetBytes(sql+"\0"),IntPtr.Zero,IntPtr.Zero,IntPtr.Zero)!=0) throw new Exception("Fixture SQL");
   } finally {if(db!=IntPtr.Zero)sqlite3_close(db);}
 }
}
'@
}
$c=Join-Path $Root 'fixture-cindy';$owner='fixture-owner'
$sha=[Security.Cryptography.SHA256]::Create()
try{$key=([BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($owner)))).Replace('-','').ToLowerInvariant().Substring(0,20)}finally{$sha.Dispose()}
$ownerDir=Join-Path (Join-Path $c 'owners') $key
New-Item -ItemType Directory -Path $ownerDir -Force | Out-Null
$fp='a'*64;$cp='b'*16
$roster=@{pools=@{openai=@{accounts=@(@{id='default'},@{id='cindy-111111111111-11111111-1111-1111-1111-111111111111'},@{id='cindy-111111111111-22222222-2222-2222-2222-222222222222'},@{id='cindy-111111111111-33333333-3333-3333-3333-333333333333';linkedLogin=@{accountKey=('c'*64)}})};anthropic=@{accounts=@(@{id='default'})}}}
$roster|ConvertTo-Json -Depth 10|Set-Content (Join-Path $ownerDir 'subscription-accounts.json')
$now=[DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds();$reset=[DateTimeOffset]::UtcNow.AddHours(2).ToUnixTimeSeconds()
$codex=@{accountFingerprint=$fp;updatedAt=$now;appServerBuckets=@{codex=@{updatedAt=$now;primary=@{usedPercent=21;windowMinutes=300;resetsAt=$reset};secondary=@{usedPercent=84;windowMinutes=10080;resetsAt=$reset}}};webSnapshot=@{updatedAt=$now;primary=@{usedPercent=99;windowMinutes=300;resetsAt=$reset}}}
$claude=@{accountFingerprint=$cp;updatedAt=$now;fiveHour=@{utilization=55;resetsAt=$reset};sevenDay=@{utilization=73;resetsAt=$reset};scoped=@(@{modelId='opus';modelDisplayName='Opus';utilization=2;resetsAt=$reset})}
function RowSql($id,$raw){$json=($raw|ConvertTo-Json -Depth 15 -Compress).Replace("'","''");return "INSERT INTO account_usage_snapshots VALUES ('$id','$json',$now);"}
$sql='CREATE TABLE account_usage_snapshots(agent_kind TEXT PRIMARY KEY,snapshot TEXT NOT NULL,updated_at INTEGER NOT NULL);'
$sql+=RowSql 'codex:default' $codex
$sql+=RowSql 'codex:cindy-111111111111-11111111-1111-1111-1111-111111111111' $codex
$sql+=RowSql 'codex:cindy-111111111111-33333333-3333-3333-3333-333333333333' $codex
$sql+=RowSql 'codex:removed-account' $codex
$sql+=RowSql 'claude-code:default' $claude
[QuotaTestDb]::Create((Join-Path $c "cindy-$owner.db"),$sql)
$o=Join-Path $Root 'cindy-out'
& (Join-Path $PSScriptRoot 'Update-Quota.ps1') -AntigravityDirectory (Join-Path $Root 'not-found') -CindyDirectories @($c) -OutputDirectory $o
$d=Get-Content (Join-Path $o 'ai-limits.json') -Raw|ConvertFrom-Json
if(@($d.accounts).Count -ne 2){throw 'Expected two distinct Cindy account fingerprints'}
$co=$d.accounts|Where-Object {$_.name -like 'Codex - Account *'}
$cl=$d.accounts|Where-Object {$_.name -like 'Claude - Account *'}
if(@($co.windows).Count -ne 2 -or @($cl.windows).Count -ne 3){throw 'Unexpected Cindy windows'}
if(@($co.windows|Where-Object {$_.used -eq 99}).Count){throw 'Duplicate web bucket included'}
if(@($cl.windows|Where-Object {$_.used -eq 55}).Count -ne 1){throw 'Claude usage conversion incorrect'}
if(@($co.windows | Where-Object {$_.label -eq '5-hour limit' -or $_.label -eq 'Weekly limit'}).Count -ne 2){throw 'Codex duration labels incorrect'}
Write-Host 'PASS: read-only SQLite adapter, roster filtering, fingerprint deduplication, Codex and Claude windows.'

# A verified linked Codex email can upgrade its default label without exposing the full address.
$roster.pools.openai.accounts[1].linkedLogin=@{identity='coder@example.test';accountKey=$fp}
$roster|ConvertTo-Json -Depth 10|Set-Content (Join-Path $ownerDir 'subscription-accounts.json')
& (Join-Path $PSScriptRoot 'Update-Quota.ps1') -AntigravityDirectory (Join-Path $Root 'not-found') -CindyDirectories @($c) -OutputDirectory $o
$namedText=Get-Content (Join-Path $o 'ai-limits.json') -Raw
$named=$namedText|ConvertFrom-Json
if(@($named.accounts|Where-Object {$_.name -eq 'Codex - code***@example.test'}).Count -ne 1 -or $namedText -match 'coder@example.test'){throw 'Verified Cindy email masking failed'}
Write-Host 'PASS: verified Cindy linked email masking and identity retention.'
