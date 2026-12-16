# edge-cdp-driver

让 AI agent 通过 CDP（Chrome DevTools Protocol）直接驱动你自己的 Edge 浏览器的技能包。装好后 agent 可以：

- 打开网页、点按钮、填表单、截图
- 在页面里执行 JS（包括读取登录后才可见的内容）
- **复用你日常浏览器的登录态**——B 站、知乎、网盘等登录过的站点直接可用

本仓库包含两个配套的技能：

| 技能 | 作用 |
|---|---|
| [`edge-cdp-driver`](edge-cdp-driver/) | **日常使用**：环境已就绪时，让 agent 开网页、操作页面、截图、执行 JS |
| [`edge-cdp-setup`](edge-cdp-setup/) | **搭建与排障**：从零搭起调试环境、诊断脚本、常见坑与恢复方法 |

两个技能都以 [Agent Skill](https://claude.com/docs/skills) 的 `SKILL.md` 格式提供（frontmatter 含 `name` + `description`），适用于任何能读取 Agent Skills 的工具，例如 DeepSeek Harness、Claude Code 等。

---

## 原理简介

用一个**独立的 Edge profile**（例如 `D:\edge-debug`）加上 `--remote-debugging-port=9222` 启动浏览器。
agent 通过 `http://127.0.0.1:9222` 的 CDP 接口连上这个浏览器，由于 profile 是你日常在用的那个，所以登录态天然继承。
技能包里的两个脚本（`cdp.mjs`、`eval-file.mjs`）零依赖，只靠 Node 22+ 自带的 `fetch` / `WebSocket` 就能工作。

> 为什么要独立 profile？新版 Edge（152+）默认 profile 拒绝开调试端口，而且 App-Bound Encryption 会阻止复制 profile 迁移登录态。详见 `edge-cdp-setup` 的踩坑记录。

---

## 安装

### 1. 前置条件

- Windows（脚本按 Windows 场景编写；其他系统需自行调整启动命令）
- Node.js **≥ 22**（`node -v` 查看）
- Edge 浏览器

### 2. 把技能放进 skills 目录

把两个子目录整个拷到本机 skills 目录，二选一：

```powershell
# 用户级（所有会话可用）
Copy-Item -Recurse .\edge-cdp-driver, .\edge-cdp-setup "$env:USERPROFILE\.dsh\skills\"

# 或者项目级（跟着仓库走）
Copy-Item -Recurse .\edge-cdp-driver, .\edge-cdp-setup ".\.dsh\skills\"
```

> 不同客户端的 skills 目录可能不同（如 `~/.claude/skills`），按你的客户端调整。
> 放好后的结构：`<skills目录>/edge-cdp-driver/SKILL.md`（`SKILL.md` 必须在技能目录根部）。

放好后**新建一个会话**或重启客户端，技能列表里应该出现 `edge-cdp-driver` 和 `edge-cdp-setup`。

### 3. 搭建浏览器侧（一次性）

不熟悉的话直接加载 `edge-cdp-setup` 让 agent 带你做；手动做的核心步骤：

1. 建一个专用 profile 目录，例如 `D:\edge-debug`（空目录即可，**不要复制旧 profile**）。
2. 建一个启动器（桌面快捷方式或 `.cmd`），启动命令形如：

   ```cmd
   "C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe" --remote-debugging-port=9222 --user-data-dir=D:\edge-debug
   ```

3. 双击启动器启动浏览器，然后验证：

   ```bash
   curl http://127.0.0.1:9222/json/version
   ```

   返回带 `"Browser"` 的 JSON 就说明通了。

4. 在 Edge 设置（`edge://settings/system`）里关闭「关闭 Microsoft Edge 后继续运行后台扩展和应用」，避免残留进程占住 profile。

以后**日常都用这个启动器开浏览器**，不要从任务栏的站点固定图标冷启动（会丢掉调试参数，详见 `edge-cdp-setup` P13）。

### 4. 验证

```bash
# 列标签页
node "<skills目录>/edge-cdp-driver/scripts/cdp.mjs" tabs

# 在第一个标签页执行 JS
node "<skills目录>/edge-cdp-driver/scripts/cdp.mjs" eval 0 "document.title"

# 或者双击 edge-cdp-setup/scripts/diagnose.bat，看中文诊断结论
```

`edge-cdp-setup/scripts/diagnose.bat` 是给不熟悉命令行的人准备的一键诊断，会检查 Edge 版本、端口、profile、启动器，并真实建立 WebSocket 连接执行一条 JS。

---

## 日常用法

脚本：`node <skills目录>/edge-cdp-driver/scripts/cdp.mjs <命令> [参数]`

| 命令 | 说明 | 示例 |
|---|---|---|
| `tabs` | 列出所有打开的标签页 | `node cdp.mjs tabs` |
| `open <url>` | 新标签页打开网址（可省略 https://） | `node cdp.mjs open bilibili.com` |
| `eval [tabIndex] <js>` | 在指定标签页执行 JS，打印结果（JSON） | `node cdp.mjs eval 2 "document.title"` |
| `screenshot [tabIndex] [文件名]` | 截指定标签页图（PNG） | `node cdp.mjs screenshot 1 page.png` |

复杂 JS（含引号、正则、JSON）推荐写进文件再用 `eval-file.mjs`，避免 shell 引号问题：

```bash
node <skills目录>/edge-cdp-driver/scripts/eval-file.mjs github.com expr.js
```

### 配置项

默认调试端口是 `9222`。被占用时可以换端口：启动器里改 `--remote-debugging-port=9300`，然后设置环境变量：

```powershell
$env:DSH_CDP_PORT = "9300"
```

`cdp.mjs` 和 `eval-file.mjs` 都读取 `DSH_CDP_PORT`，不设置时使用 9222。

---

## 安全须知

- 9222 端口只绑本机，但**没有鉴权**——本机上的任意程序都能连入并获得浏览器控制权。不要把它暴露到局域网或公网。
- agent 操作的是**你真实的浏览器**，带登录态、实时显示在你屏幕上，是抢占式的、没有隔离。敏感动作（发消息、付款、删除）请让它先确认。
- 技能包本身**不包含**任何 profile、cookie 或登录态，只有说明文字和两个脚本。
- 不使用的时候，关掉调试版浏览器即可断开连接。

---

## 目录结构

```
.
├── README.md
├── LICENSE
├── edge-cdp-driver/          # 日常使用
│   ├── SKILL.md
│   ├── INSTALL.md
│   └── scripts/
│       ├── cdp.mjs
│       └── eval-file.mjs
└── edge-cdp-setup/           # 搭建与排障
    ├── SKILL.md
    ├── references/
    │   └── pitfalls.md
    └── scripts/
        ├── check-env.ps1
        ├── diagnose.bat
        └── diagnose.ps1
```

---

## 许可证

[MIT](LICENSE) © 2026 Misakadoge
