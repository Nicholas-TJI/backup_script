# Backup Script

Pulls specific files off a network share, saves them locally with a timestamp prepended to each filename, and prunes older copies so only the newest N of each file remain. Designed to run unattended on Windows without admin privileges.

## Files

| File | Purpose |
|---|---|
| `pull-network-files.ps1` | Main script. Reads `.env`, waits for the share, copies matching files, prunes old copies. |
| `pull-network-files.bat` | Launcher. Invokes the PS1 with `-ExecutionPolicy Bypass`. Pauses on error so you can read it. |
| `task_schedule.ps1` | Registers a Windows scheduled task that runs the puller three times a day. |
| `.env.example` | Template for configuration. Copy to `.env` and edit. |
| `.env` | Your real config (git-ignored). |

## Configuration

Copy the template and fill it in:

```powershell
Copy-Item .env.example .env
notepad .env
```

| Key | Meaning |
|---|---|
| `SOURCE_FOLDER` | UNC path to the network folder, e.g. `\\server\share\folder`. |
| `SOURCE_PATTERNS` | Semicolon-separated patterns to pull (wildcards OK), e.g. `report.xlsx;data_*.csv`. |
| `DEST_FOLDER` | Local folder where copies are saved (created if missing). |
| `KEEP_COUNT` | How many timestamped copies to keep **per original filename**. |
| `LOG_FILE` | Optional log path. Leave blank to disable. |
| `NETWORK_WAIT_SECONDS` | How long to wait for the share to be reachable before giving up (default 120). |

## Behavior

- Files are saved as `YYYY-MM-DD_HHMM_<original-name>` in `DEST_FOLDER`.
- Cleanup groups files by their original name (strips the timestamp prefix) and deletes everything past the newest `KEEP_COUNT` copies in each group.
- Only files matching `SOURCE_PATTERNS` are pulled — never the whole folder.
- UNC paths are used directly so it doesn't depend on a mapped drive letter.

## Manual run

```powershell
.\pull-network-files.bat
```

The console stays open if the script exits with an error.

## Scheduling: daily at 8:00 AM, 12:00 PM, and 3:30 PM

Windows Task Scheduler is the cron equivalent. Non-admins can create user-scoped tasks. `schtasks /sc daily` only supports one start time per task, so the cleanest option is one task with three triggers, created via PowerShell.

### Recommended: one task, three triggers (PowerShell)

From the repo folder, run:

```powershell
.\task_schedule.ps1
```

The script auto-resolves its own location, so it works regardless of where you cloned the repo. `-StartWhenAvailable` makes missed runs catch up if the machine was asleep or off at the trigger time. Edit `task_schedule.ps1` to change the times.

### Alternative: three separate tasks (`schtasks` CLI)

If `Register-ScheduledTask` is blocked, `cd` into the repo folder and run:

```powershell
$cmd = "powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$PWD\pull-network-files.ps1`""
schtasks /create /tn "PullNetworkFiles_0800" /sc daily /st 08:00 /tr $cmd /f
schtasks /create /tn "PullNetworkFiles_1200" /sc daily /st 12:00 /tr $cmd /f
schtasks /create /tn "PullNetworkFiles_1530" /sc daily /st 15:30 /tr $cmd /f
```

### Manage the task(s)

```powershell
Get-ScheduledTask -TaskName 'PullNetworkFiles' | Get-ScheduledTaskInfo   # last run + next run
Start-ScheduledTask  -TaskName 'PullNetworkFiles'                        # run now
Unregister-ScheduledTask -TaskName 'PullNetworkFiles' -Confirm:$false    # delete
```

Or open `taskschd.msc` — your tasks live under `Task Scheduler Library \ <your user>`.

## Limitations (non-admin Windows)

- Task only runs **while you are logged in** unless you supply your password (`/ru` + `/rp`), and even then corp GPO often blocks logged-off runs.
- Cannot run as `SYSTEM`, cannot run "with highest privileges", cannot wake the computer to run, cannot trigger on system startup.
- Mapped drive letters (`Z:\`) only exist in your logged-in session — the script uses UNC paths to avoid this.
- Network credentials must be cached in Windows Credential Manager for the share to authenticate during a scheduled run.
- If the share is unreachable at the trigger time, the script waits up to `NETWORK_WAIT_SECONDS` then exits cleanly (logged as an error).

## Startup launch (alternative to Task Scheduler)

If Task Scheduler is fully blocked, drop a shortcut to `pull-network-files.bat` into `shell:startup` (Win+R → `shell:startup`). It will run once each time you log in.
