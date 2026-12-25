#requires -Version 5.1
<#
.SYNOPSIS
    Start, stop, restart or inspect the local phase-2 roze server.

.DESCRIPTION
    roze-phase2 is a fork of roze, the open-source local Silver Palace server
    emulator: https://git.xeondev.com/roze/roze

    As a fork of roze, this project is by design required to be used together
    with bloom, the client-side patch/proxy: https://git.xeondev.com/roze/bloom
    bloom is not included in this repository; obtain and install it from its
    upstream repository. Starting this server alone is not enough.

    This script manages only the local phase-2 roze server process built from
    this repository (zig-out\bin\roze.exe). The server is started with:

        roze.exe serve --storage-dir=<dir> --sdk-address=... --dir-address=... --scene-address=...

    Defaults:
        storage directory : <repo>\roze-storage
        log directory     : <repo>\logs
        SDK HTTP port     : 30001
        DIR HTTP port     : 30002
        scene TCP port    : 30150

    Other roze.exe processes are never stopped. If a configured port is occupied
    by another process, starting fails instead of killing that process.

.PARAMETER Restart
    Stop the managed roze.exe processes and start a fresh one.

.PARAMETER Stop
    Stop the managed roze.exe processes and exit.

.PARAMETER Status
    Show managed processes and listening ports, then exit.

.PARAMETER StorageDir
    Directory for roze's local debug storage. Relative paths are resolved from
    the repository root. Defaults to <repo>\roze-storage.

.PARAMETER LogDir
    Directory for roze-phase2.out.log and roze-phase2.err.log. Relative paths
    are resolved from the repository root. Defaults to <repo>\logs.

.PARAMETER SdkPort
    SDK HTTP listen port (default 30001).

.PARAMETER DirPort
    DIR HTTP listen port (default 30002).

.PARAMETER ScenePort
    Scene TCP listen port (default 30150).

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\start-phase2.ps1

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\start-phase2.ps1 -Stop

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\start-phase2.ps1 -Restart

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\start-phase2.ps1 -Status
#>
[CmdletBinding()]
param(
    [switch]$Restart,
    [switch]$Stop,
    [switch]$Status,
    [string]$StorageDir,
    [string]$LogDir,
    [int]$SdkPort = 30001,
    [int]$DirPort = 30002,
    [int]$ScenePort = 30150
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$RepoRoot = Split-Path -Parent $PSScriptRoot
if (-not $StorageDir) {
    $StorageDir = Join-Path $RepoRoot 'roze-storage'
} elseif (-not [System.IO.Path]::IsPathRooted($StorageDir)) {
    $StorageDir = Join-Path $RepoRoot $StorageDir
}
if (-not $LogDir) {
    $LogDir = Join-Path $RepoRoot 'logs'
} elseif (-not [System.IO.Path]::IsPathRooted($LogDir)) {
    $LogDir = Join-Path $RepoRoot $LogDir
}

$ExePath = Join-Path $RepoRoot 'zig-out\bin\roze.exe'
$OutLog = Join-Path $LogDir 'roze-phase2.out.log'
$ErrLog = Join-Path $LogDir 'roze-phase2.err.log'
$Ports = @($SdkPort, $DirPort, $ScenePort)

function Write-Step([string]$Message) {
    Write-Host ("[roze-phase2] {0}" -f $Message)
}

function Get-ManagedProcesses {
    $result = @()
    foreach ($p in @(Get-Process -Name 'roze' -ErrorAction SilentlyContinue)) {
        $cim = Get-CimInstance Win32_Process -Filter ("ProcessId={0}" -f $p.Id) -ErrorAction SilentlyContinue
        if ($null -ne $cim -and $cim.ExecutablePath -eq $ExePath) {
            $result += $p
        }
    }
    return $result
}

function Get-ListeningPortsFor([int]$ProcessId) {
    $listening = @()
    foreach ($port in $Ports) {
        $conn = Get-NetTCPConnection -State Listen -LocalPort $port -ErrorAction SilentlyContinue |
            Where-Object { $_.OwningProcess -eq $ProcessId }
        if ($conn) {
            $listening += $port
        }
    }
    return $listening
}

function Show-Status {
    $procs = @(Get-ManagedProcesses)
    if ($procs.Count -eq 0) {
        Write-Step ("not running (exe: {0})" -f $ExePath)
        return $false
    }
    $allUp = $true
    foreach ($p in $procs) {
        $listening = @(Get-ListeningPortsFor -ProcessId $p.Id)
        Write-Step ("pid={0} started={1} listening=[{2}]" -f $p.Id, $p.StartTime, ($listening -join ', '))
        if ($listening.Count -ne $Ports.Count) {
            $allUp = $false
        }
    }
    return $allUp
}

if ($Status) {
    [void](Show-Status)
    exit 0
}

if ($Stop -or $Restart) {
    $procs = @(Get-ManagedProcesses)
    if ($procs.Count -eq 0) {
        Write-Step 'not running; nothing to stop.'
    } else {
        foreach ($p in $procs) {
            Write-Step ("stopping pid={0} ..." -f $p.Id)
            Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue
        }
        $left = @(Get-ManagedProcesses)
        for ($i = 0; $i -lt 40 -and $left.Count -gt 0; $i++) {
            Start-Sleep -Milliseconds 250
            $left = @(Get-ManagedProcesses)
        }
        if ($left.Count -gt 0) {
            throw ("roze.exe did not exit: {0}" -f (($left | ForEach-Object { $_.Id }) -join ', '))
        }
        Write-Step 'stopped.'
    }
    if ($Stop) {
        exit 0
    }
}

$running = @(Get-ManagedProcesses)
if ($running.Count -gt 0) {
    Write-Step 'already running (use -Restart to restart).'
    [void](Show-Status)
    exit 0
}

if (-not (Test-Path -LiteralPath $ExePath)) {
    throw ("missing binary: {0} -- build it first with: zig build -j32" -f $ExePath)
}

foreach ($port in $Ports) {
    $owners = @(Get-NetTCPConnection -State Listen -LocalPort $port -ErrorAction SilentlyContinue)
    if ($owners.Count -gt 0) {
        $pids = @($owners | ForEach-Object { $_.OwningProcess } | Sort-Object -Unique)
        throw ("port {0} is already in use by PID(s) {1}; refusing to start or kill a foreign process." -f $port, ($pids -join ', '))
    }
}

New-Item -ItemType Directory -Path $LogDir -Force | Out-Null
if (-not (Test-Path -LiteralPath $StorageDir)) {
    New-Item -ItemType Directory -Path $StorageDir -Force | Out-Null
}
Remove-Item -LiteralPath $OutLog, $ErrLog -ErrorAction SilentlyContinue

# Start-Process joins the argument array with spaces. Quote the storage path so
# directories containing spaces are passed as one argument.
$quotedStorage = '"' + $StorageDir + '"'
$argList = @(
    'serve',
    "--storage-dir=$quotedStorage",
    "--sdk-address=127.0.0.1:$SdkPort",
    "--dir-address=127.0.0.1:$DirPort",
    "--scene-address=127.0.0.1:$ScenePort"
)

Write-Step ("starting {0}" -f $ExePath)
Write-Step ("storage={0}" -f $StorageDir)
$proc = Start-Process -FilePath $ExePath `
    -ArgumentList $argList `
    -WorkingDirectory $RepoRoot `
    -RedirectStandardOutput $OutLog `
    -RedirectStandardError $ErrLog `
    -WindowStyle Hidden -PassThru

$ready = $false
for ($i = 0; $i -lt 80; $i++) {
    Start-Sleep -Milliseconds 250
    if ($proc.HasExited) {
        break
    }
    $up = @(Get-ListeningPortsFor -ProcessId $proc.Id)
    if ($up.Count -eq $Ports.Count) {
        $ready = $true
        break
    }
}

if (-not $ready) {
    $tail = ''
    if (Test-Path -LiteralPath $ErrLog) {
        $tail = (Get-Content -LiteralPath $ErrLog -Encoding UTF8 -Tail 20 -ErrorAction SilentlyContinue) -join "`n"
    }
    throw ("roze failed to start or ports [{0}] were not ready. log: {1}`n{2}" -f ($Ports -join ', '), $ErrLog, $tail)
}

Write-Step ("pid={0} started={1} listening=[{2}]" -f $proc.Id, $proc.StartTime, ($Ports -join ', '))
Write-Step ("logs: {0}  and  {1}" -f $OutLog, $ErrLog)
Write-Step 'done.'
exit 0
