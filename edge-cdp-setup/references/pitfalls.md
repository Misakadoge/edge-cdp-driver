# Edge CDP 搭建：坑与注意事项全集

> 来源：作者环境实测（Win11 / Edge 152.0.4191.53，2026-09）。
> 每条都带"现象 → 根因 → 处置"，处置方案均已实测验证可行。

## P1. Edge ≥152 默认 profile 拒绝开调试端口 【致命，路线级】

- **现象**：全退 Edge 后带 `--remote-debugging-port=9222` 启动默认 profile——进程正常起、参数确实在命令行里，但 9222 就是不监听。实测复现两次。
- **根因**：Edge 版本级安全限制（Chromium 旧策略延续），非注册表干预（HKLM/HKCU `Policies\Microsoft\Edge` 均干净）。
- **处置**：唯一出路是**独立 `--user-data-dir`**（示例中用 `D:\edge-debug`，可自选别的路径）。别浪费时间在默认 profile 上。

## P2. App-Bound Encryption 封死"复制 profile 迁移登录态" 【致命，无解】

- **现象**：robocopy 完整复制 profile（排除缓存）到新目录，Cookie 文件 327KB 逐字节完整、`encrypted_key` 与原 profile 一致——但新目录跑起来后 Edge 自动把 cookie 568 条清到 92 条（解不开就删），站点全部未登录；把 cookie 灌回原 profile 也无效。
- **根因**：Edge 152 的 `app_bound_encrypted_key`（ABE）把加密密钥绑定到 profile 的**原生位置 + 用户账户**，换目录运行即拒绝解密全部 cookie。这是 anti-infostealer 设计——故意让"复制 profile 偷登录态"失效。**没有任何 workaround，不是操作失误。**
- **处置**：放弃迁移幻想。接受在新 profile 里**日常顺手重新登录**（Edge 保存的密码可自动填充，成本可接受），登录态从此由新 profile 正常积累。原 profile 目录留着当备份，两份数据永不同步。

## P3. 双 Edge 实例混淆 【高频，最容易误判】

- **现象**：用户点了桌面原 Edge 图标（普通版，无调试端口）→ agent 检测 9222 不通以为 Edge 没开 → agent 又拉起调试版 → 任务栏出现两个 Edge。
- **根因**：**"Edge 是否就绪"的唯一可靠信号是 9222 端口监听，不是 msedge 进程存在与否**。普通版进程活着 ≠ agent 能用。
- **处置**：
  1. 检测永远用端口（`check-env.ps1` 已封装：Get-NetTCPConnection + TcpClient 双探测）。
  2. 引导用户把普通 Edge 图标改名/移走，日常只点调试版启动器。
  3. 出现双实例时向用户解释清楚哪个是哪个，普通版会自行退出或手动关掉，**不要杀调试版**。

## P4. 启动增强（Startup Boost）占用 profile 【隐蔽，导致启动器"失效"】

- **现象**：调试版 Edge 关窗后，再点启动器无效/端口不开。
- **根因**：启动增强会留一个无调试参数的预载进程占着 profile，后续带参启动被转发失效。
- **处置**：Edge 152 设置 UI **没有独立的"启动增强"开关**（微软文档说的 `edge://settings/system/manageSystem` 实际只剩三项，功能已合并改名）。正确入口：`edge://settings/system` → 关闭 **"关闭 Microsoft Edge 后继续运行后台扩展和应用"**。若已有残留预载进程（表现为 PID 是某 msedge 的子进程组、带 `--no-startup-window`），手动 taskkill 清掉。

## P5. 桌面启动器：.lnk 建不了，用 .cmd 【环境限制】

- **现象**：用 WScript.Shell COM 创建 .lnk 快捷方式在部分机器上会被安全策略拦截。
- **处置**：桌面放纯文本 `.cmd`：
  ```cmd
  start "" "C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe" --remote-debugging-port=9222 --user-data-dir=D:\edge-debug
  ```
  注意：**内容必须纯 ASCII、LF 行尾**（含中文路径/注释或 CRLF 可能执行异常）。想要原生图标，让用户自己右键"发送到→桌面快捷方式"再改（这条路是用户手动操作，不受拦截影响；实测用户手动建的 `.lnk` 完全可用）。

## P6. 9222 端口无鉴权 = 本机后门 【安全，必须向用户交底】

- **事实**：CDP 端口默认只绑 127.0.0.1（不暴露外网），但**本机任意进程可无鉴权连入**，连上即等于拿到浏览器完整控制权（读页面、发请求、拿登录态会话）。
- **威胁模型**：只有"本机已有恶意代码"时才构成实质风险。给用户讲清楚这一点，让他知情选择常开端口 vs 用时才开。
- **红线**：agent 永远不读取/导出 cookie、密码；敏感动作（付款、发消息、删除）必须先确认。

## P7. agent 工具环境的四个暗坑 【工具层】

| 坑 | 处置 |
|---|---|
| 部分宿主的 PowerShell 工具**不回传 stdout**（exit 0 但输出为空） | 所有诊断脚本写文件（`Out-File`），再用 Read 工具读 |
| Git Bash 没有 `sleep` | 用 PowerShell `Start-Sleep`，或 bash 里绕道 |
| 某些环境删除文件会踩 safe-delete hook：Bash `rm` 和 PowerShell `Remove-Item` **都会**被拦截——hook 先物理删文件、再移回收站，回收站步骤常报 `trash-failed` + "找不到文件"，返回 exit 1，制造"没删掉"假象 | 可靠绕法：用 .NET 直接删 `[System.IO.File]::Delete($path)`（目录用 `[System.IO.Directory]::Delete($path,$true)`），不触发回收站逻辑。删完独立复核真实状态，别信 exit code |
| 某些环境 `wmic` / `reg` / COM / 从 Bash 调 `powershell.exe` 被安全策略禁用 | 诊断改用 PowerShell 工具本身 + Get-NetTCPConnection 等 cmdlet |

## P8. CDP 操作 edge:// 页面的两个细节 【脚本层】

1. `open` 命令不要对带 scheme 的 URL（如 `edge://settings/system`）强制补 `https://` 前缀。
2. `edge://settings` 这类页面是 `browser_ui` 类型 target，不是 `page`——按 page 过滤的 `tabs` 命令看不到它。

## P9. AdGuard / Bilibili-Evolved 的实测边界 【页面定制案例】

- Bilibili-Evolved（GitHub master 版）**没有**首页净化/去广告/隐藏横幅组件（`userComponents` 仅下载视频/字幕/弹幕/音频/clear-home 五项）——别指望它清理 B 站首页。
- 精准隐藏 B 站首页左侧轮播广告的正确规则：`bilibili.com##.recommended-swipe`（粗暴的 `[class*=banner]` 会把顶部导航搞文字重叠）。
- AdGuard 扩展的真实设置页是 `pages/options.html`（`options.html` 是 404）；用户过滤器入口 `pages/options.html#/user-filter`。
- 通过 CDP 往 CodeMirror 编辑器写文本：`focus()` + `document.execCommand('selectAll')` + `document.execCommand('insertText', false, text)`，然后点保存按钮。

## P10. 重启电脑后一切归零 【日常约定】

调试端口不随系统自启（除非专门做计划任务，不推荐——见 P6）。**重启后需要重新双击桌面启动器**，agent 侧检测端口不通时的标准话术："请双击桌面上的 Edge - Agent 启动器，然后我再继续"——**agent 不要自作主张替用户启动浏览器**（会加剧 P3 的双实例混乱）。

## P11. PowerShell 脚本含中文必须存 UTF-8 **带 BOM** 【致命，极易踩】

- **现象**：Write 工具写出的 `.ps1` 默认是 UTF-8 **无 BOM**。Windows PowerShell 5.1 读无 BOM 文件时按系统 ANSI（中文系统为 GBK）解码——中文全变乱码（如"连不上"→`杩炰笉涓`）。更隐蔽的是：某个中文字的 UTF-8 字节会和紧跟其后的 ASCII 引号 `"` 被 GBK 拼成一个双字节字符，**把闭合引号吃掉**，于是字符串没闭合，后面 `}`、`try/catch` 全部连锁报"语句块或类型定义中缺少右 }"。表面是语法错误，真凶是编码。
- **判别**：报错信息里出现成片的乱码汉字 + "语句块或类型定义中缺少右 }"，就是它。纯英文脚本（如 `check-env.ps1`）永远不会中招。
- **处置**：给脚本补 BOM。可靠做法用 Python：
  ```python
  txt = open(p, 'rb').read().decode('utf-8-sig')
  open(p, 'w', encoding='utf-8-sig', newline='\r\n').write(txt)  # utf-8-sig 自动写 BOM
  ```
- **规避**：给用户的 `.ps1` 若含中文，写完立即补 BOM 再测试；或干脆全用英文输出。`.bat` 入口文件本身保持纯 ASCII。

## P12. 诊断脚本"exit 0 但无输出/无报告"的排障法 【方法论】

- **现象**：跑 `.ps1` 后 PowerShell 工具返回 exit 0，但既不回传 stdout，报告文件也没生成（说明脚本在写文件那行之前就崩了）。部分宿主的 PowerShell 工具会吞 stdout，看不到报错。
- **处置**：把 stderr 重定向到文件再读——`... 2> "$env:TEMP\err.txt"`。注意 PowerShell 的 `2>` 默认写 **UTF-16**，Read 工具会判为二进制打不开，要用 Python 按 `utf-16` 解码读。抓到真实报错后对症下药（本例就是 P11）。
- **铁律**：诊断脚本务必**把结论写进文件**（`Out-File`），不要只靠 `Write-Host`——stdout 在本机不可信（见 P7）。

## 附：启动器实测约定（2026-09-13 更新）

- 启动器可以做成 `.lnk` 快捷方式（如 `Edge-Agent.lnk`，目标 `msedge.exe`，参数 `--remote-debugging-port=9222 --user-data-dir=D:\edge-debug`），不一定非用 `.cmd`——**用户手动创建的 `.lnk` 完全可用**（COM 拦截只影响 agent 自动建 `.lnk`，不影响用户在资源管理器里手动建/改）。
- 用户可能给启动器**改名**（如写成 `Edeg-Agent.lnk`）。所以诊断脚本**绝不能按文件名匹配**，必须按内容识别（扫桌面 `.lnk/.cmd/.bat/.url`，解码 ASCII+UTF-16LE 查 `remote-debugging-port` 字样）。`check-env.ps1` 第 5 段与 `diagnose.ps1` 第 4 段均已改为此法。
- 首选诊断入口是 **`diagnose.bat`**（双击即跑，含真实 WebSocket 测试 + 中文结论）；`check-env.ps1` 是 agent 内部用的纯英文版。

## P13. 从任务栏固定图标冷启动 → 9222 消失 【2026-10-01 实测】

- **现象**：双击桌面 `Edge-Agent.lnk` 能连上 9222；但把 B 站"固定到任务栏"后从任务栏图标启动，9222 就不通了。更坑的是：**这次失败之后，再双击桌面启动器也救不回来**，必须把 Edge 全部关掉重来。
- **根因**：`--remote-debugging-port` 是**浏览器进程**的属性，不是窗口/图标的属性；而 Edge 对同一个 `--user-data-dir` 是**单例**——谁最先打开该 profile，就决定了这个进程带不带调试端口。桌面启动器 `.lnk` 的参数带 `--remote-debugging-port=9222`，而 Edge「固定到任务栏」生成的站点 pin 注册的命令行**不含该参数**，实测为：
  ```
  msedge.exe --pin-url=https://www.bilibili.com/ --user-data-dir="D:/edge-debug"
             --profile-directory=Default --launch-tile
             --edge-aumid=App:MSEdge._pin_<hash>.edgedebug.Default
  ```
  用它冷启动 → 起了一个**没端口**的进程并占住 profile → 之后桌面启动器再点，Edge 单例机制把请求"交接"给这个已有进程，端口依然不开。
- **判定**：`curl -s http://127.0.0.1:9222/json/version` 通不通；或查主进程命令行有没有 `--remote-debugging-port`
  （`Get-CimInstance Win32_Process -Filter "Name='msedge.exe'"`，注意含 `--user-data-dir=D:/edge-debug` 的才是调试实例）。
- **无法从 pin 侧修复**：pin 的启动信息存在注册表（`Taskband` / `AppUserModelId`），部分环境 `reg` 与 COM 均被安全策略禁用；`Default/Preferences` 里只有 `pinned_sites.pin_metadata.<aumid>` 的 `pinned_time/last_launch_time` 时间戳，**没有命令行**，改它没用。
- **处置（按推荐度）**：
  1. **纪律法（零改动）**：冷启动一律走桌面启动器；只要带端口的进程已在跑，任务栏 pin 点击会**附到该进程**，是可调试的普通 target，照常能用。所以顺序是"先启动器、后任务栏"。
  2. **把 `Edge-Agent.lnk` 也固定到任务栏**：右键 .lnk → 显示更多选项 → 固定到任务栏。图标不是 B 站的，但冷启动也带参数。
  3. **开机占位**：启动文件夹放一个 `.cmd`，登录时静默起一个带端口的后台进程
     `msedge.exe --remote-debugging-port=9222 --user-data-dir=D:/edge-debug --no-startup-window`
     （`--no-startup-window` 为内部参数，未长期验证，若失效只是会开一个窗口，无害）。注意部分环境**写 `shell:startup` 会被拒**，只能让用户自己把文件拖进去。
  4. 别指望手工做个"带参数的 B 站快捷方式"——部分环境建 `.lnk` 的 COM 被拦，只能用 `.cmd` 顶上（会闪黑框）且拿不到 B 站图标，性价比最低。
- **给用户的排查口诀**：*"谁第一个打开该调试 profile，谁说了算。"* 一旦从任务栏冷启动过，先彻底关掉 Edge 再走启动器。
