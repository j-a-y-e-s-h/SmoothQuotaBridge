[CmdletBinding()]
param(
    [string]$AntigravityDirectory,
    [string]$DraculaboDirectory,
    [string]$LbjlaqDirectory,
    [ValidateSet('Auto','Draculabo','Lbjlaq')][string]$AntigravityMode='Auto',
    [string[]]$CindyDirectories,
    [switch]$AllowLegacyModelQuota
)
$ErrorActionPreference='Stop'
if($env:OS -ne 'Windows_NT'){throw 'Windows 10/11 required'}
$dest=Join-Path $env:LOCALAPPDATA 'SmoothQuotaBridge'
[IO.Directory]::CreateDirectory($dest)|Out-Null
foreach($name in @('Update-Quota.ps1','SQLiteReadOnly.cs','Rename-Accounts.ps1','SilentRun.vbs')){
    $from=Join-Path $PSScriptRoot $name;$to=Join-Path $dest $name
    if([IO.Path]::GetFullPath($from) -ne [IO.Path]::GetFullPath($to)){Copy-Item -LiteralPath $from -Destination $to -Force}
}
# Preserve existing Cindy settings unless explicitly supplied. Manager discovery
# deliberately resets to Auto on a normal reinstall; old single-source pinning is removed.
$oldConfigPath=Join-Path $dest 'config.json'
if(Test-Path -LiteralPath $oldConfigPath -PathType Leaf){
    try{
        $old=Get-Content -LiteralPath $oldConfigPath -Raw | ConvertFrom-Json
        if(!$PSBoundParameters.ContainsKey('CindyDirectories') -and $old.CindyDirectories){$CindyDirectories=@($old.CindyDirectories)}
        if(!$PSBoundParameters.ContainsKey('AllowLegacyModelQuota') -and $old.AllowLegacyModelQuota){$AllowLegacyModelQuota=$true}
    }catch{Write-Warning 'Previous bridge configuration could not be read; using defaults.'}
}
# Persist only directory choices, never credentials. A fixed runner avoids quoting arbitrary paths in task arguments.
$config=@{AntigravityMode=$AntigravityMode;AntigravityDirectory=$AntigravityDirectory;DraculaboDirectory=$DraculaboDirectory;LbjlaqDirectory=$LbjlaqDirectory;CindyDirectories=@($CindyDirectories | Where-Object { $_ });AllowLegacyModelQuota=[bool]$AllowLegacyModelQuota}
[IO.File]::WriteAllText((Join-Path $dest 'config.json'),($config|ConvertTo-Json -Depth 4),(New-Object Text.UTF8Encoding($false)))
$runner=@'
$ErrorActionPreference='Stop'
$c=Get-Content -LiteralPath (Join-Path $PSScriptRoot 'config.json') -Raw | ConvertFrom-Json
$p=@{OutputDirectory=$PSScriptRoot}
if($c.AntigravityDirectory){$p.AntigravityDirectory=$c.AntigravityDirectory}
if($c.DraculaboDirectory){$p.DraculaboDirectory=$c.DraculaboDirectory}
if($c.LbjlaqDirectory){$p.LbjlaqDirectory=$c.LbjlaqDirectory}
if($c.AntigravityMode){$p.AntigravityMode=$c.AntigravityMode}
if($c.CindyDirectories){$p.CindyDirectories=@($c.CindyDirectories)}
if($c.AllowLegacyModelQuota){$p.AllowLegacyModelQuota=$true}
& (Join-Path $PSScriptRoot 'Update-Quota.ps1') @p
'@
[IO.File]::WriteAllText((Join-Path $dest 'Run.ps1'),$runner,(New-Object Text.UTF8Encoding($false)))
& (Join-Path $dest 'Run.ps1')
# The user-tested windowless launcher prevents a console flash before PowerShell hides.
$exe=Join-Path $env:SystemRoot 'System32\wscript.exe'
if(!(Test-Path -LiteralPath $exe -PathType Leaf)){throw 'Windows Script Host unavailable; cannot register the silent refresh task.'}
$args='//B //Nologo "'+(Join-Path $dest 'SilentRun.vbs')+'"'
$action=New-ScheduledTaskAction -Execute $exe -Argument $args -WorkingDirectory $dest
$user=[Security.Principal.WindowsIdentity]::GetCurrent().Name
$principal=New-ScheduledTaskPrincipal -UserId $user -LogonType Interactive -RunLevel Limited
$logon=New-ScheduledTaskTrigger -AtLogOn -User $user
$repeat=New-ScheduledTaskTrigger -Once -At (Get-Date).AddMinutes(3) -RepetitionInterval (New-TimeSpan -Minutes 3)
$settings=New-ScheduledTaskSettingsSet -MultipleInstances IgnoreNew -StartWhenAvailable -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit (New-TimeSpan -Minutes 2)
Register-ScheduledTask -TaskName 'SmoothQuotaBridge' -Action $action -Trigger @($logon,$repeat) -Principal $principal -Settings $settings -Description 'Read cached AI account usage every three minutes.' -Force | Out-Null
Write-Host 'Installed for the current Windows user. Paste this path into Smooth > AI limits > Something else:'
Write-Host (Join-Path $dest 'ai-limits.json')
Write-Host 'For diagnostics:'
Write-Host (Join-Path $dest 'status.json')
