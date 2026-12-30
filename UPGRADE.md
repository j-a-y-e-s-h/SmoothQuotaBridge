# Upgrade to v3.2.1
Extract all files into a new folder. In Windows PowerShell, from that folder:

    powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Test-Bridge.ps1
    powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Install.ps1

If tests pass, the installer updates the existing task and retains the existing output path.
No uninstall, account migration, or manager change is required. Smooth still reads
%LOCALAPPDATA%\SmoothQuotaBridge\ai-limits.json. Google account aliases may change
once compared to v2, so check selected indicators in Smooth.

Auto discovers both verified managers on every run. If both have the same Google
email, one newest usable snapshot is displayed, not two combined budgets. Cindy is
unchanged. Refresh both apps' quota views when their data is stale.

Inspect source counts (no emails or tokens):

    Get-Content "$env:LOCALAPPDATA\SmoothQuotaBridge\status.json" -Raw

Optional source pin and custom paths are documented in README.md. Existing custom
Cindy paths and legacy model opt-in are preserved during normal reinstall. Manager
path overrides are reset to automatic detection unless explicitly specified.

The Windows fixture tests must be run on your machine; they were not executed in
the development environment.

v3.1 fixes the Windows PowerShell 5.1 File.Replace error when output files already exist. Run the tests again before installing.


v3.2 adds masked email / nickname labels and readable Codex window labels.
After installing, use the Rename-Accounts.ps1 command in README.md. Smooth may
need its visible account selections reselected because display names changed.


v3.2.1 incorporates the verified windowless launcher so subsequent installs
do not reintroduce the PowerShell popup. If v3.2 has already been manually patched
and the task returns 0, no reinstall is necessary. Keep this archive for future
installations. Existing nickname and label registry files are retained.
