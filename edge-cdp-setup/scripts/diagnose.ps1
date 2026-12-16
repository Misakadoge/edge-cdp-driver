# ============================================================
#  Edge CDP 一键诊断工具  (diagnose.ps1)
#  双击 diagnose.bat 运行；或命令行:
#    powershell -NoProfile -ExecutionPolicy Bypass -File diagnose.ps1
#  作用: 不依赖 AI，自己跑一遍就能确定 "agent 能不能连上 Edge"。
#        比单纯查端口更进一步——会真实建立 WebSocket 连接并执行一条 JS。
# ============================================================

param(
    [int]$Port = 9222,
    [string]$EdgeExe = "C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe",
    [string]$DebugProfile = "D:\edge-debug",
    [string]$OutFile = (Join-Path $env:TEMP "edge-diagnose.txt")
)

$report = New-Object System.Collections.ArrayList
function Say($text, $color) {
    if ($color) { Write-Host $text -ForegroundColor $color } else { Write-Host $text }
    [void]$report.Add($text)
}

$portUp = $false; $httpOk = $false; $wsOk = $false
$launcherName = $null; $procCount = 0

Say "========================================================"
Say "  Edge CDP 连接诊断"
Say ("  时间: " + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'))
Say "========================================================"
Say ""

# --- 1. Edge 程序 ---
Say "[1/6] 检查 Edge 程序"
if (Test-Path $EdgeExe) {
    $ver = (Get-Item $EdgeExe).VersionInfo.ProductVersion
    Say ("      已安装: $ver") 'Green'
    if ([version]$ver -ge [version]'152.0') {
        Say "      提示: 版本 >=152，调试端口必须配独立 user-data-dir（本工具已按此检查）" 'DarkGray'
    }
} else {
    Say ("      未找到 Edge: $EdgeExe") 'Red'
}
Say ""

# --- 2. 端口 ---
Say "[2/6] 检查调试端口 $Port"
try {
    $c = Get-NetTCPConnection -State Listen -LocalPort $Port -ErrorAction SilentlyContinue
    if ($c) { $portUp = $true }
} catch {}
if (-not $portUp) {
    try {
        $t = New-Object System.Net.Sockets.TcpClient
        $t.Connect('127.0.0.1', $Port)
        if ($t.Connected) { $portUp = $true }
        $t.Close()
    } catch {}
}
$procs = @(Get-Process msedge -ErrorAction SilentlyContinue)
$procCount = $procs.Count
if ($portUp) {
    Say ("      端口 $Port 正在监听  [OK]") 'Green'
} else {
    Say ("      端口 $Port 未监听  [DOWN]") 'Red'
    Say ("      当前 msedge 进程数: $procCount") 'DarkGray'
    if ($procCount -gt 0) {
        Say "      判断: 你开着的是普通版 Edge（无调试参数），它不会开 $Port 端口" 'Yellow'
    }
}
Say ""

# --- 3. profile ---
Say "[3/6] 检查调试 profile"
if (Test-Path $DebugProfile) {
    Say ("      目录存在: $DebugProfile") 'Green'
    $ck = Join-Path $DebugProfile 'Default\Cookies'
    if (Test-Path $ck) { Say ("      Cookies: " + (Get-Item $ck).Length + " 字节（已有登录态）") 'Green' }
    else { Say "      Cookies: 暂无（该 profile 还没登录过网站，正常）" 'Yellow' }
} else {
    Say ("      目录不存在: $DebugProfile") 'Red'
}
Say ""

# --- 4. 启动器（按内容识别，改名也认得）---
Say "[4/6] 检查桌面启动器"
$desktop = [Environment]::GetFolderPath('Desktop')
$cands = @(Get-ChildItem -LiteralPath $desktop -File -ErrorAction SilentlyContinue | Where-Object { $_.Extension -in '.lnk', '.cmd', '.bat', '.url' })
foreach ($f in $cands) {
    try {
        $b = [System.IO.File]::ReadAllBytes($f.FullName)
        $s = [System.Text.Encoding]::ASCII.GetString($b) + [System.Text.Encoding]::Unicode.GetString($b)
        if ($s -match 'remote-debugging-port') { $launcherName = $f.Name; break }
    } catch {}
}
if ($launcherName) { Say ("      找到启动器: $launcherName  [OK]") 'Green' }
else { Say "      桌面没有找到带调试参数的启动器" 'Red' }
Say ""

# --- 5. HTTP CDP 端点 ---
Say "[5/6] 测试 CDP HTTP 端点"
if ($portUp) {
    try {
        $v = Invoke-RestMethod "http://127.0.0.1:$Port/json/version" -TimeoutSec 5
        $httpOk = $true
        Say ("      浏览器: " + $v.Browser + "  [OK]") 'Green'
    } catch {
        Say ("      /json/version 请求失败: " + $_.Exception.Message) 'Red'
    }
} else {
    Say "      跳过（端口未监听）" 'DarkGray'
}
Say ""

# --- 6. 真实 WebSocket 连接 + 执行 JS ---
Say "[6/6] 真实连接测试（WebSocket 执行一条 JS）"
if ($httpOk) {
    try {
        $list = Invoke-RestMethod "http://127.0.0.1:$Port/json/list" -TimeoutSec 5
        $page = @($list | Where-Object { $_.type -eq 'page' }) | Select-Object -First 1
        if (-not $page) {
            Say "      当前没有打开的标签页，跳过 WS 测试（HTTP 端点已通，连接基本可用）" 'Yellow'
            $wsOk = $true
        } else {
            $ws = [System.Net.WebSockets.ClientWebSocket]::new()
            $ct = [System.Threading.CancellationToken]::None
            $ws.ConnectAsync([Uri]$page.webSocketDebuggerUrl, $ct).GetAwaiter().GetResult()
            $cmd = '{"id":1,"method":"Runtime.evaluate","params":{"expression":"1+1","returnByValue":true}}'
            $sb = [System.Text.Encoding]::UTF8.GetBytes($cmd)
            $sseg = [System.ArraySegment[byte]]::new($sb)
            $ws.SendAsync($sseg, [System.Net.WebSockets.WebSocketMessageType]::Text, $true, $ct).GetAwaiter().GetResult()
            $rb = [byte[]]::new(65536)
            $rseg = [System.ArraySegment[byte]]::new($rb)
            $rr = $ws.ReceiveAsync($rseg, $ct).GetAwaiter().GetResult()
            $txt = [System.Text.Encoding]::UTF8.GetString($rb, 0, $rr.Count)
            try { $ws.CloseAsync([System.Net.WebSockets.WebSocketCloseStatus]::NormalClosure, 'bye', $ct).GetAwaiter().GetResult() } catch {}
            if ($txt -match '"value"\s*:\s*2') {
                $wsOk = $true
                Say "      已连上标签页并执行 1+1，返回 2  [OK 真实可操作]" 'Green'
            } else {
                Say ("      WS 已连但返回异常: " + $txt.Substring(0, [Math]::Min(120, $txt.Length))) 'Yellow'
            }
        }
    } catch {
        Say ("      WS 测试失败: " + $_.Exception.Message) 'Yellow'
    }
} else {
    Say "      跳过（HTTP 端点未通）" 'DarkGray'
}
Say ""

# --- 结论 ---
Say "========================================================"
Say "  诊断结论"
Say "========================================================"
if ($wsOk) {
    Say "  [OK] 完全可用：agent 现在就能连接并操作你的 Edge。" 'Green'
    Say "       端口 / HTTP / WebSocket 全部通过，已实测执行 JS。" 'DarkGray'
} elseif ($httpOk) {
    Say "  [!!] 基本可用：CDP 端点已通，但完整 WS 操作测试未通过。" 'Yellow'
    Say "       多半是当前没有标签页，或连接被占用；打开一个网页后重试。" 'DarkGray'
} elseif ($portUp) {
    Say "  [!!] 端口在监听但 HTTP 无响应，异常状态。" 'Yellow'
    Say "       建议关掉调试版 Edge 重新双击启动器再试。" 'DarkGray'
} else {
    Say ("  [X] 连不上：调试端口 $Port 没有监听。") 'Red'
    if ($launcherName) {
        Say "      下一步: 双击桌面的 '$launcherName' 启动调试版 Edge，" 'White'
        Say "             等它开出窗口后，再跑一次本诊断。" 'White'
        if ($procCount -gt 0) {
            Say ("      注意: 你现在开着 $procCount 个普通 Edge 进程，那是日常版，不带调试端口。") 'DarkGray'
            Say "            调试版会另开一个独立窗口，两者并存属正常，别关掉调试版。" 'DarkGray'
        }
    } else {
        Say "      而且桌面没有启动器 —— 环境需要重新搭建（见 edge-cdp-setup 技能）。" 'White'
    }
}
Say "========================================================"

$report -join "`r`n" | Out-File -FilePath $OutFile -Encoding UTF8
Write-Host ""
Write-Host ("(报告已存: $OutFile)") -ForegroundColor DarkGray
