---
name: edge-cdp-driver
description: "Drive the user's real Edge browser over CDP (debug profile + remote debugging port, inherits login state). Use when the user asks to open a website in the browser, operate/interact with web pages, read login-gated content, fill forms, take screenshots, or run JS in the live browser. Prerequisite: Edge must be started with --remote-debugging-port and a dedicated --user-data-dir. Do NOT use for general questions about HTML/CSS/JS without an actual browser task."
version: 1.1.0
disable-model-invocation: false
---

# Edge CDP Driver

通过 CDP (Chrome DevTools Protocol) 驱动用户自己的 Edge 浏览器（独立调试 profile + 固定调试端口），**继承用户登录态**。用户说"用浏览器打开 XX / 帮我操作网页 / 抓取登录后的页面 / 填表"时使用。

## 本机参数（安装后先确认这三个值）

本 skill 不写死任何路径，运行前确认下面三项，其它地方都引用它们：

| 参数 | 默认值 | 说明 |
|---|---|---|
| `CDP_PORT` | `9222` | 调试端口 |
| `DEBUG_PROFILE` | 安装时自选，建议 `D:\edge-debug` | 专用调试 profile 目录 |
| `EDGE_EXE` | `C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe` | Edge 主程序 |

脚本通过环境变量读取，未设置时用默认值：

```bash
export DSH_CDP_PORT=9222        # 可选，默认 9222
```

## 前置条件（必须满足）

- 调试实例必须正在运行，命令行形如：
  ```cmd
  "C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe" --remote-debugging-port=9222 --user-data-dir=D:\edge-debug
  ```
  建议做成桌面快捷方式（例如命名 **"Edge - Agent"**），日常只用它开调试版。
- 检查端口是否可用：
  ```bash
  curl http://127.0.0.1:9222/json/version
  ```
- 端口没通 → **不要自行启动浏览器**，告诉用户："请双击桌面上的 'Edge - Agent' 快捷方式启动浏览器，然后我再继续"。若快捷方式丢失，启动命令同上（先结束旧实例再启动）。
- **冷启动铁律**：`--remote-debugging-port` 是**进程**属性，Edge 对同一 `--user-data-dir` 是单例——**谁第一个打开该 profile，谁决定有没有调试端口**。用户若从任务栏固定图标 / 开始菜单冷启动，会起一个无端口的进程并占住 profile，此后连桌面启动器也救不回来，必须彻底关掉全部 Edge 进程后重启。
  - 判定方法：看正在运行的 msedge 主进程命令行里有没有 `--remote-debugging-port`。
  - 常见根因：任务栏"固定到任务栏"的站点 pin 只会带上 `--user-data-dir`，**必然丢掉** `--remote-debugging-port`。

## 用法

脚本：`node <SKILL_ROOT>/scripts/cdp.mjs <命令> [参数]`

| 命令 | 说明 | 示例 |
|---|---|---|
| `tabs` | 列出所有打开的标签页 | `node cdp.mjs tabs` |
| `open <url>` | 新标签页打开网址（可省略 https://） | `node cdp.mjs open bilibili.com` |
| `eval [tabIndex] <js>` | 在指定标签页执行 JS，打印结果（JSON）。**省略索引 = 第 0 个** | `node cdp.mjs eval 2 "document.title"` |
| `screenshot [tabIndex] [文件名]` | 截指定标签页图（PNG），默认 cdp-shot.png | `node cdp.mjs screenshot 1 page.png` |

`tabIndex` 取自 `tabs` 输出的 `[n]`。**多标签场景必须显式传索引**——这是最容易踩的坑：
想查后台某个标签页的状态却忘了传索引，会一直打到第 0 个上，拿到的还是同一个页面的数据。

### 复杂 JS 用 `eval-file.mjs`（躲开 shell 引号地狱）

`cdp.mjs eval` 把 JS 当命令行参数传——表达式里一旦出现引号（正则、字符串、JSON.stringify），
shell 会吃掉或截断，报引号相关的语法错。**把表达式写进文件**再用：

```bash
node <SKILL_ROOT>/scripts/eval-file.mjs <url子串> <expr文件>
```

例：`expr.js` 里写 `fetch("/assets/index.js").then(r=>r.text()).then(t=>t.match(/path:"[^"]{1,60}"/g))`，
执行 `node scripts/eval-file.mjs some-site.example.com expr.js`。
匹配的是**标签页 URL 子串**（不是 `tabs` 的 `[n]` 索引），多标签场景更稳，不会打错页面。

复杂任务由 agent 组合这些原语完成：
- 读页面文本/数据：`eval "document.body.innerText.slice(0,5000)"` 或按需选择器
- **读同源的原始文件/接口**（页面本身没展示出来的内容，如仓库 README、raw 文件、JSON API）：
  在页面上下文里 `fetch('./some/path').then(r=>r.text())`，**用用户本机的 IP + 登录态**。
  这能绕开 **agent 沙箱出口 IP 与用户真实网络出口不一致**导致的风控 / 镜像站拦截——
  典型现象：agent 侧直连某些源站会因出口地区不符被跳转或拒绝，改由浏览器 fetch 同一路径即正常返回。
  表达式较长时同样走 `eval-file.mjs`。
- 点击/填表：`eval` 执行 DOM 操作（如 `document.querySelector('...').click()`），**优先使用页面的无障碍/可见文本定位**，必要时先 `screenshot` 看页面再操作
- 等待加载：先 `eval "document.readyState"` 轮询或 sleep 后重试
- **判断"哪个页面正在前台/正在播放"**：逐个 tab 查
  `JSON.stringify({vis:document.visibilityState, focus:document.hasFocus(), videos:Array.from(document.querySelectorAll('video')).map(v=>({cur:Math.round(v.currentTime),dur:Math.round(v.duration),paused:v.paused}))})`
  注意 `visibilityState === 'hidden'` 不只代表切到别的标签页——**浏览器窗口被最小化或被完全遮挡时，所有标签页都会是 hidden**。
  别把"有 video 元素"当成"正在播放"，一定要看 `paused`。

## 关键约束（务必遵守）

1. **这是用户的真实浏览器，带登录态**，操作**实时显示在用户屏幕上**——抢占式，无隔离。执行前想清楚每一步，避免误点/误操作造成不可逆后果（如删除、下单、发送）。
2. 只做用户明确要求的事。涉及敏感动作（发消息、付款、删除）先向用户确认。
3. **不要读取/导出 cookie 或密码**。
4. 用户可能正在使用浏览器——`open` 会在他眼前开新标签页，操作前说明你要做什么。
5. 抓取登录后才可见的数据时，先 `tabs`/`eval document.title` 确认登录态正常。

## 故障排查

| 现象 | 处理 |
|---|---|
| 连不上调试端口 | Edge 没带 `--remote-debugging-port` 启动，提醒用户用专用启动器 |
| Edge 明明在跑但端口不通 | 常见原因：用户从任务栏固定图标 / 开始菜单启动，命令行只有 `--user-data-dir`。判定：查 msedge 主进程 CommandLine（Windows 可用 `Get-CimInstance Win32_Process -Filter "Name='msedge.exe'"`，注意部分终端不回传 stdout，需把输出写文件再读）。处置：请用户彻底退出 Edge 后改用专用启动器；或用下面的离线兜底 |
| eval 返回异常 | 读 `exceptionDetails` 输出；检查选择器是否正确，先 screenshot 看实际页面 |
| 标签页被用户关了 | 重新 `open` 即可 |
| profile 相关问题 | 这是用户的日常 profile，由 Edge 正常管理，不要手动改其中的文件 |

## 离线兜底：CDP 不通时怎么知道用户"现在开着什么页面"

不用重启浏览器、不打扰用户正在看的页面。两条路，都只读：

1. **历史数据库（最可靠）**——`History` 文件虽然被 Edge 打开，但**可以复制**：
   ```bash
   cp "<DEBUG_PROFILE>/Default/History" ./hist_debug.db
   ```
   然后用 Python 只读打开（`sqlite3.connect("file:hist_debug.db?mode=ro", uri=True)`）：
   ```sql
   SELECT url, title, last_visit_time FROM urls
   WHERE url LIKE '%关键词%' ORDER BY last_visit_time DESC LIMIT 25;
   ```
   `last_visit_time` 是 **WebKit 时间戳**：1601-01-01 起算的微秒数（不是 Unix 秒），
   换算 `datetime(1601,1,1) + timedelta(microseconds=lt)`。

2. **会话文件（当前标签页，但通常被锁）**——`<DEBUG_PROFILE>/Default/Sessions/Tabs_*` 与 `Session_*`，
   二进制但 URL 以明文存放，用正则 `https?://[^\x00-\x1f\s"'<>]{4,200}` 抽即可。
   **正在写入的那一组（mtime 最新）会被 Edge 独占锁死**，`cp` 会报
   `Permission denied` / `Device or resource busy`，部分环境下 .NET `FileShare.ReadWrite` 也打不开。
   只能退而读上一轮会话（mtime 较旧的那一组），或直接用方法 1。

注意：用户可能同时还在跑**默认 profile** 的浏览器
（Windows 上通常是 `%LOCALAPPDATA%\Microsoft\Edge\User Data`），
两个 profile 都要查，用 `last_visit_time` 谁更新判断哪个是当前活跃的那个。

## 背景（为什么存在）

新版 Edge（152+）的 App-Bound Encryption 封死了"复制 profile 迁移登录态"，
且默认 profile 无法开调试端口。故方案为：独立调试 profile（空目录起步，靠日常重新登录积累登录态）+ 常开调试端口。
**不要试图复制旧 profile 来搬登录态**——搬过来的 cookie 会被自动清空。
