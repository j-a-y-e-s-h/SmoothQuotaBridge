# SmoothQuotaBridge

[![Windows tests](https://github.com/j-a-y-e-s-h/SmoothQuotaBridge/actions/workflows/windows-tests.yml/badge.svg)](https://github.com/j-a-y-e-s-h/SmoothQuotaBridge/actions/workflows/windows-tests.yml)

Lightweight, read-only AI quota cache bridge for [Smooth](https://github.com/fursonek/smooth) on Windows 10/11. Supports Draculabo Antigravity Manager, lbjlaq Antigravity Tools and Cindy. It merges available cached quota snapshots without contacting provider APIs or exporting credentials.

**Current version:** 3.2.1. This is an independent community project, not an official integration. Cached limits can be stale; refresh the provider apps themselves for current data.

**Validation:** Synthetic account and SQLite fixtures run on Windows PowerShell 5.1 and PowerShell 7. Windows CI also installs the silent scheduled task with isolated inputs, executes it, verifies success, and uninstalls it. No real accounts or API keys are needed for tests.

Developed with AI assistance. Please report bugs using synthetic or redacted data only; never attach account databases, tokens, or actual quota JSON containing private labels.

## Install

1. Extract the entire ZIP to a directory (not just the PS1 file).
2. Use either supported Antigravity Manager, or both, and Cindy; use their own quota refresh controls.
3. Open **Windows PowerShell** (not administrator) in the extracted folder. Run the synthetic tests first:

       powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Test-Bridge.ps1

   Then install:

       powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Install.ps1

4. The installer prints an absolute path. Open **Smooth > Settings > AI limits > Something else** and paste that path:

       %LOCALAPPDATA%\SmoothQuotaBridge\ai-limits.json

   In Smooth, choose your desired accounts for the bar/panel. Smooth's source defaults to showing only the first three services on its bar; the others remain available in the panel. Each custom account name is a separate service in Smooth's implementation.

5. In Antigravity Manager, refresh all quotas. In Cindy, open its quota overview and refresh the accounts; the bridge cannot force a provider refresh and does not make auth/API calls.
6. For immediate bridge refresh:

       & "$env:LOCALAPPDATA\SmoothQuotaBridge\Run.ps1"

   Diagnostics:

       Get-Content "$env:LOCALAPPDATA\SmoothQuotaBridge\status.json"

The task runs every three minutes and at logon under the current interactive Windows user. It does not require administrator rights, Python, npm, sqlite3.exe, a VPS, or a new service. ExecutionPolicy Bypass is process-scoped only, not a global policy change. Enterprise policies may block task registration or Add-Type.

## Nonstandard installations

The bridge checks both data formats on every run. You do not need to reinstall it when changing managers:
- Draculabo: `%USERPROFILE%\.antigravity-agent\cloud_accounts.db`
- lbjlaq: `ABV_DATA_DIR`, then the external location pointer (including `ABV_DATA_DIR_POINTER_FILE`), then `%USERPROFILE%\.antigravity_tools\accounts.json`.
- Cindy: unchanged; both supported editions are scanned.

For custom locations, provide the actual data directory, not the application executable:

    powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Install.ps1 -DraculaboDirectory "D:\Your actual Draculabo data folder" -LbjlaqDirectory "D:\Your actual lbjlaq data folder"

For backward compatibility, -AntigravityDirectory makes both readers check only that directory unless an individual directory is passed. Use it only for a single custom store or isolated testing. To restrict detection if a removed app left a cache behind:

    powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Install.ps1 -AntigravityMode Draculabo

Use Lbjlaq for the other manager; reinstall without arguments to restore Auto. This also clears older manager path overrides; custom Cindy paths and the previous legacy-model opt-in are preserved unless explicitly supplied. The bridge detects cache stores, not installed executables or currently signed-in status.

For Cindy's custom Electron user-data folder, call Install.ps1 from PowerShell with:

    .\Install.ps1 -CindyDirectories @("D:\Your actual Cindy user data folder")

If only old per-model Antigravity readings exist and you accept their limitations, reinstall with -AllowLegacyModelQuota. These are explicitly labeled legacy. Do not assume a legacy model percentage is an independent weekly or 5-hour quota; Manager's own source notes static model-list fallback can report falsely full quota.

## Verified contracts and provenance

Reviewed public repository main branches, 28 Dec 2026. Installed versions not inspected.

| Source | Verified contract |
|---|---|
| Smooth | https://github.com/fursonek/smooth/blob/main/README.md and https://github.com/fursonek/smooth/blob/main/crates/core/src/usage.rs |
| lbjlaq AG Manager | https://github.com/lbjlaq/Antigravity-Manager/blob/main/src-tauri/src/modules/account.rs |
| Draculabo paths | https://github.com/Draculabo/AntigravityManager/blob/main/src/shared/platform/paths.ts |
| Draculabo SQLite schema | https://github.com/Draculabo/AntigravityManager/blob/main/src/modules/cloud-account/persistence/migrations/v1-accounts.sql |
| lbjlaq AG quota structure | https://github.com/lbjlaq/Antigravity-Manager/blob/main/src-tauri/src/models/quota.rs |
| Cindy brand directories | https://github.com/makecindy/cindy/blob/main/packages/maker-shared/src/brandIdentity.ts |
| Cindy owner directory | https://github.com/makecindy/cindy/blob/main/apps/desktop/src/main/ownerContext.ts and dataOwnerPath.ts beside it |
| Cindy database path | https://github.com/makecindy/cindy/blob/main/apps/desktop/src/main/localDb/modelDefaultsProfile.ts |
| Cindy account roster | https://github.com/makecindy/cindy/blob/main/apps/desktop/src/main/subscription-accounts/store.ts |
| Cindy persisted usage | https://github.com/makecindy/cindy/blob/main/apps/desktop/src/main/usage/accountUsageStorage.ts |
| Cindy runtime persistence | https://github.com/makecindy/cindy/blob/main/apps/desktop/src/main/subscription-accounts/runtime.ts |
| Cindy identity fingerprint | https://github.com/makecindy/cindy/blob/main/apps/desktop/src/main/subscription-accounts/usageFingerprint.ts |
| Cindy Codex bucket normalization | https://github.com/makecindy/cindy/blob/main/apps/desktop/src/main/provider-group/usage.ts |
| Cindy usage projection | https://github.com/makecindy/cindy/blob/main/apps/desktop/src/main/subscription-accounts/usageView.ts |

- Smooth accepts one account, a list, or {"accounts":[...]}. Each item has name and windows; window used is a percentage unless of is supplied. Optional resets_at is Unix seconds or date; minutes is duration. The source also accepts seen (timestamp) and identifies custom accounts by name.
- lbjlaq Windows default: %USERPROFILE%\.antigravity_tools\accounts.json (index) and accounts\<id>.json. quota.quota_groups[].buckets[] contains bucket_id, window, remaining_fraction, reset_time and optionally observed_at (milliseconds). quota.last_updated is seconds. Do not double-count individual model listings alongside group quotas. Legacy models[].percentage is remaining, not used.
- Draculabo uses the accounts table in cloud_accounts.db. The adapter selects id, provider, email, quota_json (size-limited) and status; it never selects token_json. Only usable timestamped group buckets are exported. A missing observation time is not inferred from database modification or last-use times. Expired accounts, forbidden quotas, expired reset timestamps, unsupported providers and unusable snapshots are omitted.
- Cindy Global: %APPDATA%\CindyGlobal; China: %APPDATA%\Cindy. Each root has cindy-<owner-id>.db; owner roster lives at owners\<first 20 lowercase hex characters of SHA-256(owner-id)>\subscription-accounts.json. Roster pools.openai.accounts and pools.anthropic.accounts are joined to account_usage_snapshots.agent_kind keys codex:<id> and claude-code:<id>. SQL is read-only and selects only quota snapshot fields; no conversation tables.
- Cindy's verified snapshots store accountFingerprint, Codex appServerBuckets / primary + secondary windows (usedPercent, windowMinutes, resetsAt), or Claude fiveHour / sevenDay / scoped (utilization already a percent, resetsAt seconds). Observation times are milliseconds. Linked identities are checked using Cindy's fingerprint method. Native app-server windows take precedence over web snapshots to avoid duplicate entitlement readings.
- The two AG adapters deduplicate Google accounts by trimmed, case-insensitive email. The newest usable account snapshot wins (ties prefer more valid windows, then Draculabo); windows from different snapshots are not summed or mixed. Missing email falls back to a source-specific ID, since identity cannot then be verified across stores. Draculabo Anthropic accounts stay distinct from Google and Cindy accounts; Cindy deduplicates by provider + accountFingerprint. Google labels retain the original v1 hash; v2-only Google labels can change once on upgrade. Diagnostics include source detected/discovered/usable/displayed counts and duplicate_snapshots. Antigravity's Claude/GPT group is a Google entitlement, not a separate Anthropic/OpenAI subscription, even when email addresses match. Do not merge them. Stable account IDs use a hash internally. Friendly labels use a masked email or persistent number; a user nickname overrides either. Different provider accounts are never added together.

## Limits / what is intentionally unsupported

This is a local cache bridge, not a live API integration. Windows SQLite is opened with SQLITE_OPEN_READONLY via system winsqlite3.dll. JSON account files necessarily may contain sensitive material; the bridge reads locally and never accesses the token properties or exports them. It never writes to either source application's databases, accounts, tokens or settings. The only writes are the bridge's own local output/config/task. No credentials, raw snapshots or full source email addresses are written to output or status. v3.2 writes masked email labels and user-entered nicknames to the local output and label registry; use only non-sensitive nicknames. Never share your original AG account JSON or Cindy databases.

The bridge scans both Cindy editions' owner databases with matching rosters; it does not infer which owner is currently signed in. It covers **local native Codex and Claude subscription pool accounts** with saved verified snapshots, not arbitrary API-key providers, external plugins, shared/remote providers, organization budgets, implicit accounts without a saved roster, or older versions lacking the verified structure. A saved snapshot cannot prove an unlinked account is still signed in at this moment. Unknown/missing/forbidden/expired readings are omitted, not reported as 0% used. Observations older than 10 minutes are marked (cached), and after 24 hours they are omitted; no expiry is invented when no reset is reported. If profiles are stale or an account was signed out, check Cindy's own overview and refresh it. To avoid duplicate native Smooth Codex/Claude indicators, disable those separately if they represent the same Cindy account.

The C# adapter and scripts are source-reviewed; the development environment had no Windows or PowerShell runtime, so the Windows tests are included but were not executed here. v3 includes additional synthetic two-manager discovery, deduplication, precedence, removal and filtering tests. Run Test-Bridge.ps1 before installing. It uses synthetic temp fixtures and does not touch your real apps. A successful test validates the format, not compatibility with every installed version. Verify the output against each app after first refresh.

## Uninstall

    powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Uninstall.ps1

Add -RemoveFiles to delete only the known bridge files. Remove the custom source in Smooth separately.

## v3.1 maintenance fix
Windows PowerShell 5.1 can pass an empty backup filename when File.Replace receives $null. The writer now supplies a unique real backup filename, cleans up temporary files, and retries briefly if another process is reading the output. The tests explicitly replace existing output files.


## v3.2 readable account names

Examples: Gemini - jaye***@gmail.com, Codex - Account 1, Claude - Work.
The Gemini label identifies the Google-hosted Antigravity account; window labels
still identify its actual model group. Cindy email labels are used only when a
linked or confirmed identity is available and the usage fingerprint matches.
Otherwise the bridge assigns a persistent per-provider number; no credential
files are opened to recover an email. Compare the quota windows and old hash
label shown in the rename menu to identify an unnamed account.

After installation, run this in Windows PowerShell to rename an account:

    powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$env:LOCALAPPDATA\SmoothQuotaBridge\Rename-Accounts.ps1"

Choose a listed number and enter a nickname (e.g. Personal or Work). The service
prefix stays visible. Enter /clear to return to the automatic name. Nicknames
are stored in nicknames.json, and stable numbers/old labels in account-labels.json.
These two local files are retained across normal bridge reinstallations. Full
emails are not retrieved from credential files or exported. Masked emails
still disclose part of the address. Never enter tokens or passwords as nicknames.

Smooth identifies a custom account by its displayed name. The v3.2 upgrade
changes those names once, and future renaming may change them again. Reselect
your desired accounts in Smooth if necessary; its JSON path is unchanged.

Codex 300-minute windows become 5-hour limit and 10080-minute windows become
Weekly limit. Other durations retain their existing primary/secondary wording;
the bridge does not invent a duration.


## v3.2.1 silent scheduled refresh

The installer now copies SilentRun.vbs and registers the existing task with
Windows Script Host (wscript.exe), which launches the same Run.ps1 with its
console hidden and propagates the PowerShell exit code. The same three-minute
interval, login trigger, account labels, nicknames and output paths are retained.
No new service or task is created. Windows Script Host must be available and
permitted by local policy. Verify the task after installation:

    Start-ScheduledTask -TaskName SmoothQuotaBridge
    Get-ScheduledTaskInfo -TaskName SmoothQuotaBridge

A completed run should return LastTaskResult 0. The launcher has been verified
by a successful manually patched task on the user's Windows PC; the packaged
installer itself still needs validation there. If the manual launcher fix is
already applied and working, reinstalling is optional.
