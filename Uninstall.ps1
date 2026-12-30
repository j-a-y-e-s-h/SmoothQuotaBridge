[CmdletBinding()]
param([switch]$RemoveFiles)
$ErrorActionPreference='Stop'
if(Get-ScheduledTask -TaskName 'SmoothQuotaBridge' -ErrorAction SilentlyContinue){
    Stop-ScheduledTask -TaskName 'SmoothQuotaBridge' -ErrorAction SilentlyContinue
    Unregister-ScheduledTask -TaskName 'SmoothQuotaBridge' -Confirm:$false
}
if($RemoveFiles){
    $dest=Join-Path $env:LOCALAPPDATA 'SmoothQuotaBridge'
    foreach($name in @('Update-Quota.ps1','SQLiteReadOnly.cs','Rename-Accounts.ps1','SilentRun.vbs','account-labels.json','nicknames.json','config.json','Run.ps1','ai-limits.json','status.json')){
        $p=Join-Path $dest $name;if(Test-Path -LiteralPath $p){Remove-Item -LiteralPath $p -Force}
    }
}
Write-Host 'Scheduled refresh removed. Source applications were not changed.'
