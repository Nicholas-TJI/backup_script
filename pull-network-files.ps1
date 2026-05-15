[CmdletBinding()]
param(
    [string]$EnvFile
)

$ErrorActionPreference = 'Stop'

if (-not $EnvFile) {
    $scriptDir = $PSScriptRoot
    if (-not $scriptDir -and $MyInvocation.MyCommand.Path) {
        $scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
    }
    if (-not $scriptDir) { $scriptDir = (Get-Location).Path }
    $EnvFile = Join-Path $scriptDir '.env'
}

function Write-Log {
    param([string]$Message, [string]$Level = 'INFO')
    $line = "{0} [{1}] {2}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Level, $Message
    Write-Host $line
    if ($script:LogFile) {
        try {
            Add-Content -Path $script:LogFile -Value $line -ErrorAction Stop
        } catch {
            Write-Host "WARN: could not write to log file: $($_.Exception.Message)"
        }
    }
}

function Read-DotEnv {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) {
        throw ".env file not found at: $Path"
    }
    $map = @{}
    foreach ($raw in Get-Content -LiteralPath $Path) {
        $line = $raw.Trim()
        if (-not $line -or $line.StartsWith('#')) { continue }
        $eq = $line.IndexOf('=')
        if ($eq -lt 1) { continue }
        $key = $line.Substring(0, $eq).Trim()
        $val = $line.Substring($eq + 1).Trim()
        if ($val.Length -ge 2) {
            $first = $val[0]; $last = $val[$val.Length - 1]
            if (($first -eq '"' -and $last -eq '"') -or ($first -eq "'" -and $last -eq "'")) {
                $val = $val.Substring(1, $val.Length - 2)
            }
        }
        $map[$key] = $val
    }
    return $map
}

function Wait-ForPath {
    param([string]$Path, [int]$TimeoutSeconds)
    $deadline = (Get-Date).AddSeconds($TimeoutSeconds)
    while ((Get-Date) -lt $deadline) {
        if (Test-Path -LiteralPath $Path) { return $true }
        Start-Sleep -Seconds 5
    }
    return Test-Path -LiteralPath $Path
}

# --- Load config ---
$envMap = Read-DotEnv -Path $EnvFile

$sourceFolder   = $envMap['SOURCE_FOLDER']
$sourcePatterns = $envMap['SOURCE_PATTERNS']
$destFolder     = $envMap['DEST_FOLDER']
$keepCountRaw   = $envMap['KEEP_COUNT']
$script:LogFile = $envMap['LOG_FILE']
$waitRaw        = $envMap['NETWORK_WAIT_SECONDS']

if (-not $sourceFolder)   { throw 'SOURCE_FOLDER missing in .env' }
if (-not $sourcePatterns) { throw 'SOURCE_PATTERNS missing in .env' }
if (-not $destFolder)     { throw 'DEST_FOLDER missing in .env' }

$keepCount = 10
if ($keepCountRaw -and [int]::TryParse($keepCountRaw, [ref]$keepCount) -eq $false) {
    throw "KEEP_COUNT is not a valid integer: $keepCountRaw"
}
if ($keepCount -lt 1) { throw 'KEEP_COUNT must be >= 1' }

$networkWait = 120
if ($waitRaw) { [int]::TryParse($waitRaw, [ref]$networkWait) | Out-Null }

# Ensure destination + log folder exist before we try to log
if (-not (Test-Path -LiteralPath $destFolder)) {
    New-Item -ItemType Directory -Path $destFolder -Force | Out-Null
}
if ($script:LogFile) {
    $logDir = Split-Path -Path $script:LogFile -Parent
    if ($logDir -and -not (Test-Path -LiteralPath $logDir)) {
        New-Item -ItemType Directory -Path $logDir -Force | Out-Null
    }
}

Write-Log "Starting network pull. Source=$sourceFolder Dest=$destFolder KeepCount=$keepCount"

# --- Wait for network drive ---
Write-Log "Waiting up to $networkWait seconds for source to be reachable..."
if (-not (Wait-ForPath -Path $sourceFolder -TimeoutSeconds $networkWait)) {
    Write-Log "Source folder not reachable: $sourceFolder" 'ERROR'
    exit 1
}
Write-Log "Source reachable."

# --- Collect matching source files (dedup across patterns) ---
$patterns = $sourcePatterns -split ';' | ForEach-Object { $_.Trim() } | Where-Object { $_ }
$sourceFiles = @{}
foreach ($pattern in $patterns) {
    try {
        $matches = Get-ChildItem -LiteralPath $sourceFolder -Filter $pattern -File -ErrorAction Stop
    } catch {
        Write-Log "Failed to enumerate pattern '$pattern': $($_.Exception.Message)" 'WARN'
        continue
    }
    foreach ($f in $matches) { $sourceFiles[$f.FullName] = $f }
}

if ($sourceFiles.Count -eq 0) {
    Write-Log "No files matched patterns: $sourcePatterns" 'WARN'
} else {
    Write-Log "Matched $($sourceFiles.Count) source file(s)."
}

# --- Copy with prepended timestamp ---
$stamp = Get-Date -Format 'yyyy-MM-dd_HHmm'
$copiedOriginals = @{}
foreach ($f in $sourceFiles.Values) {
    $newName = "{0}_{1}" -f $stamp, $f.Name
    $destPath = Join-Path $destFolder $newName
    try {
        Copy-Item -LiteralPath $f.FullName -Destination $destPath -Force -ErrorAction Stop
        Write-Log "Copied: $($f.Name) -> $newName"
        $copiedOriginals[$f.Name] = $true
    } catch {
        Write-Log "Copy failed for $($f.FullName): $($_.Exception.Message)" 'ERROR'
    }
}

# --- Cleanup: keep newest $keepCount per original filename ---
# Files are named like 2026-05-15_0830_<original>. Strip the leading
# YYYY-MM-DD_HHMM_ prefix to recover the original filename for grouping.
$prefixRegex = '^\d{4}-\d{2}-\d{2}_\d{4}_'
$existing = Get-ChildItem -LiteralPath $destFolder -File | Where-Object { $_.Name -match $prefixRegex }

$groups = $existing | Group-Object -Property { $_.Name -replace $prefixRegex, '' }
foreach ($g in $groups) {
    $sorted = $g.Group | Sort-Object LastWriteTime -Descending
    if ($sorted.Count -le $keepCount) { continue }
    $toDelete = $sorted | Select-Object -Skip $keepCount
    foreach ($old in $toDelete) {
        try {
            Remove-Item -LiteralPath $old.FullName -Force -ErrorAction Stop
            Write-Log "Pruned old copy: $($old.Name)"
        } catch {
            Write-Log "Failed to delete $($old.FullName): $($_.Exception.Message)" 'WARN'
        }
    }
}

Write-Log "Done."
