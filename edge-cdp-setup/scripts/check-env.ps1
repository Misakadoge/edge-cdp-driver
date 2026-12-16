# Edge CDP Setup - environment diagnostic
# Purpose: collect the facts needed to decide why "agent can't connect to Edge" happens,
#          WITHOUT relying on stdout (the PowerShell tool in this environment swallows stdout).
# Usage:   powershell -File check-env.ps1 [-OutFile <path>]
#          If -OutFile is omitted, writes to $env:TEMP\edge-cdp-env.txt
# Read the output file with the Read tool afterwards.

param(
    [string]$OutFile = (Join-Path $env:TEMP "edge-cdp-env.txt"),
    [string]$EdgeExe = "C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe",
    [string]$DebugProfile = "D:\edge-debug",
    [int]$Port = 9222
)

$lines = @()
function Add-Line($s) { $script:lines += $s }

Add-Line "===== Edge CDP environment report ====="
Add-Line ("Generated: " + (Get-Date -Format "yyyy-MM-dd HH:mm:ss"))
Add-Line ""

# 1. Edge binary + version (pitfall: Edge >=152 refuses --remote-debugging-port on the DEFAULT profile)
if (Test-Path $EdgeExe) {
    $ver = (Get-Item $EdgeExe).VersionInfo.ProductVersion
    Add-Line "[Edge]      found: $EdgeExe"
    Add-Line "[Edge]      version: $ver"
    if ([version]$ver -ge [version]"152.0") {
        Add-Line "[Edge]      NOTE: >=152 => default profile will NOT open the debug port; an isolated --user-data-dir is REQUIRED."
    }
} else {
    Add-Line "[Edge]      NOT FOUND at $EdgeExe (check install path)"
}
Add-Line ""

# 2. Running Edge processes (pitfall: two Edge instances -> confusion; detection is by PORT not by process)
$procs = Get-Process msedge -ErrorAction SilentlyContinue
$count = ($procs | Measure-Object).Count
Add-Line "[Process]   msedge processes running: $count"
if ($count -gt 0) {
    $pids = ($procs | Select-Object -ExpandProperty Id) -join ", "
    Add-Line "[Process]   PIDs: $pids"
}
Add-Line ""

# 3. Debug port listening? (this is the ONLY reliable "is agent-Edge up" signal)
$listen = $false
try {
    $conns = Get-NetTCPConnection -State Listen -LocalPort $Port -ErrorAction SilentlyContinue
    if ($conns) { $listen = $true }
} catch { }
if (-not $listen) {
    # fallback: raw socket probe
    try {
        $client = New-Object System.Net.Sockets.TcpClient
        $client.Connect("127.0.0.1", $Port)
        if ($client.Connected) { $listen = $true }
        $client.Close()
    } catch { }
}
Add-Line "[Port $Port] listening: $listen"
if ($listen) {
    try {
        $r = Invoke-RestMethod "http://127.0.0.1:$Port/json/version" -TimeoutSec 5
        Add-Line "[Port $Port] CDP browser: $($r.Browser)"
        Add-Line "[Port $Port] webSocketDebuggerUrl: $($r.webSocketDebuggerUrl)"
    } catch {
        Add-Line "[Port $Port] listening but /json/version failed: $($_.Exception.Message)"
    }
} else {
    Add-Line "[Port $Port] DOWN -> agent-Edge not started. Launch via the desktop launcher, do NOT start a plain Edge."
}
Add-Line ""

# 4. Debug profile dir (pitfall: ABE deletes cookies copied into a NEW dir; expect re-login, this is normal)
if (Test-Path $DebugProfile) {
    Add-Line "[Profile]   $DebugProfile exists"
    $cookie = Join-Path $DebugProfile "Default\Cookies"
    if (Test-Path $cookie) {
        $sz = (Get-Item $cookie).Length
        Add-Line "[Profile]   Cookies file size: $sz bytes"
    } else {
        Add-Line "[Profile]   Cookies file absent (normal if never logged in on this profile)"
    }
} else {
    Add-Line "[Profile]   $DebugProfile MISSING -> setup not done, or profile dir was removed."
}
Add-Line ""

# 5. Desktop launcher
#    ROBUST detection: do NOT match by filename (the user may rename it, e.g. "Edeg-Agent.lnk",
#    or use .lnk instead of .cmd). Identify by CONTENT instead: scan every .lnk/.cmd/.bat/.url on
#    the Desktop and flag the ones whose launch string contains --remote-debugging-port / --user-data-dir.
#    .lnk stores its args as UTF-16LE inside the binary, so decode bytes both ways before searching.
$desktop = [Environment]::GetFolderPath("Desktop")
$found = @()
$candidates = Get-ChildItem -LiteralPath $desktop -File -ErrorAction SilentlyContinue |
    Where-Object { $_.Extension -in '.lnk','.cmd','.bat','.url' }
foreach ($c in $candidates) {
    $hit = $false
    try {
        $bytes = [System.IO.File]::ReadAllBytes($c.FullName)
        $ascii = [System.Text.Encoding]::ASCII.GetString($bytes)
        $uni   = [System.Text.Encoding]::Unicode.GetString($bytes)
        if (($ascii + $uni) -match 'remote-debugging-port') { $hit = $true }
    } catch { }
    if ($hit) { $found += $c.Name }
}
if ($found.Count -gt 0) {
    foreach ($n in $found) { Add-Line "[Launcher]  $n on Desktop (contains --remote-debugging-port)" }
} else {
    Add-Line "[Launcher]  NO launcher with --remote-debugging-port found on Desktop ($desktop)."
    Add-Line "[Launcher]  (detection is by content, not by name; a renamed .lnk/.cmd still counts if it has the flag)"
}
Add-Line ""

Add-Line "===== end of report ====="

$lines | Out-File -FilePath $OutFile -Encoding UTF8
Write-Output $OutFile
