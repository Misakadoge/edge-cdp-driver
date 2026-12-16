---
name: edge-cdp-setup
description: "First-time setup, repair, and troubleshooting knowledge for driving the user's real Edge browser over CDP on Windows. Complements edge-cdp-driver (which covers daily use). Use this when the user needs to install or re-establish the agent-controlled Edge environment, when the CDP debug port 9222 is not reachable, when login state was lost after copying a profile, when two Edge instances cause confusion, when the desktop launcher is missing or fails, or when the user asks how the setup works and what the risks and pitfalls are. Covers Edge 152+ restrictions and App-Bound Encryption limitations."
version: 1.0.0
agent_created: true
---

# Edge CDP Setup

在 Windows 上**从零搭建、修复、排障**"agent 通过 CDP 驱动用户真实 Edge 浏览器"这套环境的知识库。与 `edge-cdp-driver` 分工：

- `edge-cdp-driver` = 环境已就绪时**日常怎么用**（开网页、截图、执行 JS）。
- `edge-cdp-setup`（本 skill）= 环境**怎么搭起来、坏了怎么修、有哪些坑**。

## 何时用本 skill

用户表达以下任一意图时加载：

- 想让 agent 连接/控制他本机的 Edge，从零开始搭建
- agent 连不上浏览器、9222 端口不通、CDP 报错
- 复制 profile 后登录态丢失 / 想"把登录状态搬过来"
- 桌面出现两个 Edge、分不清哪个是调试版
- 桌面启动器丢失、点了没反应、想重新做一个
- 询问这套方案的原理、安全风险、注意事项

## 第一步：先诊断，别动手

任何排障都从跑诊断开始。本 skill 提供两个诊断脚本：

- **`scripts/diagnose.bat`（首选，给用户用）**：双击即跑，输出**中文结论**，六步检查（Edge 版本 / 端口 / profile / 启动器 / HTTP 端点 / **真实 WebSocket 执行一条 JS**），最后直接给"完全可用 / 基本可用 / 连不上"的判定和下一步。不依赖 agent。
- **`scripts/check-env.ps1`（agent 内部用）**：纯英文，写报告到 `$env:TEMP\edge-cdp-env.txt`，agent 用 Read 读。

agent 侧调用方式（**有些宿主环境不回传 PowerShell 的 stdout**，所以诊断脚本都设计为写文件再 Read）：

```
powershell -NoProfile -ExecutionPolicy Bypass -File <SKILL_ROOT>/scripts/diagnose.ps1
```

然后用 Read 工具读 `$env:TEMP/edge-diagnose.txt`（或 check-env 的 `edge-cdp-env.txt`）。

**关键提醒**：诊断脚本若含中文，`.ps1` 必须存为 **UTF-8 带 BOM**，否则 PowerShell 5.1 按 GBK 解码会乱码并连锁报语法错（见 P11）。

按报告结论走：

| 诊断结果 | 结论 |
|---|---|
| Edge 缺失或路径不对 | 修正 `-EdgeExe` 参数或确认安装 |
| 端口 DOWN 且无启动器 | 走"全新搭建"流程（见下） |
| 端口 DOWN 但有启动器 | 让用户双击启动器；agent **不要**自行启动浏览器（见 P3） |
| 端口 LISTENING + WS 测试通过 | 环境就绪，转 `edge-cdp-driver` 日常使用 |
| 端口 LISTENING 但 profile 缺失 | 异常状态，核对 `-DebugProfile` 参数是否指向正确目录 |

## 全新搭建流程（浓缩版）

完整踩坑依据见 `references/pitfalls.md`，流程结论如下：

1. **确认 Edge 版本**。≥152 → 默认 profile 开不了调试端口（P1），必须用独立 user-data-dir，跳过一切"直接给日常 Edge 加参数"的想法。
2. **建独立 profile 目录**（建议 `D:\edge-debug`，可自选）。不要试图复制旧 profile 迁移登录态——App-Bound Encryption 会自动清空搬过来的 cookie（P2），做了也白做。直接空目录，登录态靠日常重新登录积累。
3. **写桌面启动器 `.cmd`**（在部分机器上用 COM 自动创建 `.lnk` 会被安全策略拦截，P5）。内容必须纯 ASCII：
   ```cmd
   start "" "C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe" --remote-debugging-port=9222 --user-data-dir=D:\edge-debug
   ```
4. **让用户双击启动器**，然后重跑 `check-env.ps1` 验证 9222 LISTENING、`/json/version` 返回浏览器信息。
5. **关掉启动增强**：引导用户到 `edge://settings/system` 关闭"关闭 Microsoft Edge 后继续运行后台扩展和应用"（P4，防止关窗后预载进程占 profile 导致启动器失效）。
6. **向用户交底安全模型**（P6）：9222 仅绑本机但无鉴权，本机恶意代码可连入；agent 红线 = 不读 cookie/密码、敏感操作先确认。
7. **告知日常约定**（P10）：重启电脑后需重新双击启动器；日常只用启动器开 Edge，避免双实例混淆。

## 排障速查

详细"现象→根因→处置"全部在 `references/pitfalls.md`（P1~P10），高频三条：

- **连不上 9222** → 九成是用户开了普通版 Edge 而不是调试版（P3）。诊断看端口，不看进程；让用户改用桌面启动器，必要时清掉普通版残留进程（注意别杀调试版）。
- **登录态丢了** → 如果是复制/迁移导致的，无解且属预期行为（P2），在新 profile 重登即可；如果是日常使用中突然丢失，先查是不是 Edge 被以别的 user-data-dir 启动了。
- **启动器点了没反应** → 查启动增强预载进程占 profile（P4），`check-env.ps1` 报告里进程数异常偏高时按 P4 处置。

## 环境备忘（2026-09 作者环境实测，仅供参考，环境可能随版本/机器变化）

- Edge 典型安装路径：`C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe`（作者环境 2026-09-13 实测版本 153.0.4234.32；P1/P2 的版本级限制在 153 依旧成立）
- 调试 profile 示例：`D:\edge-debug`；原 profile 保留作备份，两份不同步
- 作者环境在 2026-09-02 搭建、09-13 复查时发现 9222 DOWN / 启动器丢失，因此需要重做第 3~4 步并重新登录；**新装的机器按上面"全新搭建流程"一次做到位即可**
- 工具层暗坑（PowerShell 无 stdout、Git Bash 无 sleep、删除文件踩 safe-delete、wmic/reg/COM/从 Bash 调 powershell 被禁）详见 pitfalls.md P7
