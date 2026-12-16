# edge-cdp-driver 安装说明

一个让 AI agent 通过 CDP 直接驱动**你自己的 Edge 浏览器**的技能包。装好之后，agent 能开网页、点按钮、填表单、截图、在页面里跑 JS，而且**用的是你平时的登录态**（B 站、知乎、网盘等都直接可用）。

零依赖：只有两个 `.mjs` 脚本，靠 Node 自带能力跑，不需要 `npm install`。

---

## 一、环境要求

| 项 | 要求 | 检查命令 |
|---|---|---|
| 操作系统 | Windows | — |
| Node.js | **≥ 22**（脚本用了全局 `fetch` / `WebSocket`） | `node -v` |
| Edge | 任意较新版本（152+ 也支持，见下） | `msedge --version` 或看「关于」 |

> **Node 不在 PATH 里怎么办**：可以用 node 的绝对路径调用，例如
> `"C:\Program Files\nodejs\node.exe" cdp.mjs tabs`。
> 如果你装了 DeepSeek Harness 桌面版，它自带 node，路径形如
> `...\resources\runtime\x64\primary-runtime\dependencies\node\bin\node.exe`。

---

## 二、先搭好浏览器侧（一次性）

这个 skill 只负责「连上去」，浏览器那侧的调试实例要你自己先开起来。

### 1. 建一个专用的调试 profile 目录

例如 `D:\edge-debug`（空目录即可）。

⚠️ **不要复制你现有 Edge profile 来搬登录态**。新版 Edge 的 App-Bound Encryption 会让拷过来的 cookie 自动失效，白忙一场。正确做法是用空目录起步，日常用它上网，登录态自然积累。

### 2. 建启动器

在桌面新建一个 `.cmd` 文件（内容存成 **纯 ASCII**，不要用中文），例如 `Edge - Agent.cmd`：

```cmd
start "" "C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe" --remote-debugging-port=9222 --user-data-dir=D:\edge-debug
```

路径按你的实际情况改。以后**日常就用这个启动器开浏览器**（可以固定到任务栏或发快捷方式）。

### 3. 验证端口

双击启动器后，浏览器起来一点，然后在终端跑：

```bash
curl http://127.0.0.1:9222/json/version
```

返回一段带 `"Browser"`、`"webSocketDebuggerUrl"` 的 JSON 就说明通了。

### 4. 关掉「后台继续运行」（重要）

Edge 设置 → 系统和性能 → 关闭 **「关闭 Microsoft Edge 后继续运行后台扩展和应用」**。
不关的话，你关掉窗口后残留进程会占住 profile，启动器再点就没反应了。

> **最容易踩的坑**：不要从任务栏的**站点固定图标**启动这个 profile。那种方式只会带上 `--user-data-dir`，**必然丢掉** `--remote-debugging-port`，起出来的进程没有调试端口，还把 profile 占住了，之后连启动器也救不回来——必须把全部 Edge 进程退干净再重启。

---

## 三、安装 skill

把 `edge-cdp-driver` 整个文件夹放到下面**任意一个**位置（优先级从高到低）：

| 放在哪 | 路径 | 适用 |
|---|---|---|
| 项目级（最高） | `<你的项目根>/.dsh/skills/edge-cdp-driver/` | 团队共享、跟着 git 走 |
| 项目级（次高） | `<你的项目根>/.agents/skills/edge-cdp-driver/` | 同上 |
| **用户全局** | `C:\Users\<你>\.dsh\skills\edge-cdp-driver\` | 自己所有会话都能用 |
| 用户全局（兼容） | `C:\Users\<你>\.agents\skills\edge-cdp-driver\` | 同上 |

> 如果 Harness 支持自定义技能目录（`Config.customSkillDirs`），也可以指到那里。

**放对的标准**：`SKILL.md` 必须在目录**根部**，不要多套一层。

```
.dsh/skills/edge-cdp-driver/
├── SKILL.md          ← 必须在这一层
├── scripts/
│   ├── cdp.mjs
│   └── eval-file.mjs
└── INSTALL.md        ← 这份说明，可删
```

目录名要和 `SKILL.md` 里 frontmatter 的 `name` 一致（`edge-cdp-driver`，全小写 kebab-case）。

放好后**新建一个会话**（或重启客户端），skill 就会出现在技能列表里。

---

## 四、验证装好了

```bash
# 1. 确认端口通
curl http://127.0.0.1:9222/json/version

# 2. 列标签页
node "<skill目录>/scripts/cdp.mjs" tabs

# 3. 在页面里跑一条 JS（0 = 第一个标签页）
node "<skill目录>/scripts/cdp.mjs" eval 0 "document.title"

# 4. 截图
node "<skill目录>/scripts/cdp.mjs" screenshot 0 shot.png
```

四步都正常，装完了。

---

## 五、可选配置

### 换端口

默认 9222。如果被占用，改启动器的 `--remote-debugging-port=9300`，然后：

```bash
# Windows PowerShell
$env:DSH_CDP_PORT = "9300"

# cmd
set DSH_CDP_PORT=9300

# bash / git bash
export DSH_CDP_PORT=9300
```

再跑脚本即可，`cdp.mjs` 和 `eval-file.mjs` 都认这个变量。

### 换 profile 路径

改启动器里的 `--user-data-dir=` 即可，脚本不关心这个路径（只有「离线兜底」查历史记录时才需要手动填）。

---

## 六、常见问题

| 现象 | 原因 / 处理 |
|---|---|
| `连不上 Edge 调试端口 9222` | 浏览器不是用带 `--remote-debugging-port` 的启动器开的。用 `Edge - Agent.cmd` 重启 |
| Edge 明明开着但端口不通 | 多半是从任务栏站点 pin / 开始菜单启动的，丢了调试参数。全部退出后重开，见上文「最容易踩的坑」 |
| `eval` 报引号相关语法错 | JS 里的引号被 shell 吃了。把表达式写进文件，改用 `eval-file.mjs` |
| `eval` 返回异常 | 看 `exceptionDetails` 输出；或先 `screenshot` 看图确认页面实际状态 |
| `syntax error` / 中文乱码 | 启动器 `.cmd` 必须存成纯 ASCII |
| 登录态突然没了 | 检查是不是某个实例用了**别的** user-data-dir 启动过 |
| 脚本跑不动，提示 `WebSocket is not defined` | Node 版本低于 22，升级 Node |

---

## 七、安全须知

装上这个 skill 意味着 agent 能**实时操作你带登录态的浏览器**，操作会直接显示在你屏幕上，是抢占式的、没有隔离。所以：

- 9222 端口只绑本机，但**没有鉴权**——本机上的任何程序都能连进来。不要把这个端口暴露到局域网/公网。
- 敏感动作（发消息、付款、删除）agent 应当先问你确认。
- 不要让它读取或导出 cookie / 密码。
- 用完想彻底断开：退出那个调试版浏览器即可。

---

> 需要从零搭建调试环境或遇到连不上、端口不通等问题？请看同仓库的 **`edge-cdp-setup`** 技能（内含一键诊断脚本 `diagnose.bat` 和详细踩坑记录），或直接加载它让 agent 带你排查。
