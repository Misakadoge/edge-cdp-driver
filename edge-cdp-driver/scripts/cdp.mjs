#!/usr/bin/env node
// Edge CDP driver - zero dependency, uses Node 22+ global fetch/WebSocket.
// Connects to the user's Edge debug instance on the CDP port (default 9222).
//
// Port is configurable: set DSH_CDP_PORT (default 9222).
//   export DSH_CDP_PORT=9222

const PORT = process.env.DSH_CDP_PORT || '9222';
const BASE = 'http://127.0.0.1:' + PORT;

function usage() {
  console.log(`Edge CDP Driver 用法 (端口 ${PORT}，可用 DSH_CDP_PORT 覆盖):
  cdp.mjs tabs                              列出所有标签页
  cdp.mjs open <url>                        新标签页打开网址 (可省略 https://)
  cdp.mjs eval [tabIndex] <js>              在指定标签页执行 JS，打印结果(JSON)
  cdp.mjs screenshot [tabIndex] [file.png]  截指定标签页图 (默认 cdp-shot.png)

tabIndex 取自 "tabs" 输出的 [n]，省略则作用于第 0 个标签页。
多标签场景必须显式传索引，否则会一直打在第 0 个上。

提示：复杂 JS（含引号/正则/JSON）请改用 eval-file.mjs，避免 shell 引号问题。
`);
}

async function httpJson(path, opts) {
  const res = await fetch(BASE + path, opts);
  if (!res.ok) throw new Error('HTTP ' + res.status + ' ' + res.statusText);
  return res.json();
}

async function ensureAlive() {
  try {
    await httpJson('/json/version');
  } catch (e) {
    throw new Error(
      '连不上 Edge 调试端口 ' + PORT + '。请先用带 --remote-debugging-port=' + PORT +
      ' 的启动器（如桌面 "Edge - Agent" 快捷方式）启动浏览器，再重试。'
    );
  }
}

function cdpCall(wsUrl, method, params) {
  return new Promise((resolve, reject) => {
    const ws = new WebSocket(wsUrl);
    const id = Math.floor(Math.random() * 1e9);
    const timer = setTimeout(() => {
      try { ws.close(); } catch {}
      reject(new Error('CDP 调用超时: ' + method));
    }, 20000);
    ws.onopen = () => ws.send(JSON.stringify({ id, method, params: params || {} }));
    ws.onmessage = (ev) => {
      let msg;
      try { msg = JSON.parse(ev.data); } catch { return; }
      if (msg.id !== id) return;
      clearTimeout(timer);
      try { ws.close(); } catch {}
      if (msg.error) reject(new Error('CDP error: ' + JSON.stringify(msg.error)));
      else resolve(msg.result);
    };
    ws.onerror = () => { clearTimeout(timer); reject(new Error('WebSocket 连接失败')); };
  });
}

async function targetAt(idx) {
  const list = await httpJson('/json/list');
  const pages = list.filter((t) => t.type === 'page');
  if (!pages.length) throw new Error('没有打开的标签页');
  return pages[idx] || pages[0];
}

async function cmdTabs() {
  const list = await httpJson('/json/list');
  const pages = list.filter((t) => t.type === 'page');
  console.log('共 ' + pages.length + ' 个标签页:');
  pages.forEach((t, i) => {
    const title = (t.title || '(无标题)').replace(/\s+/g, ' ').slice(0, 60);
    console.log('[' + i + '] ' + title);
    console.log('    ' + t.url);
  });
}

async function cmdOpen(url) {
  if (!/^[a-zA-Z][a-zA-Z0-9+.-]*:\/\//.test(url)) url = 'https://' + url;
  const t = await httpJson('/json/new?' + encodeURIComponent(url), { method: 'PUT' });
  console.log('已打开: ' + t.url);
}

async function cmdEval(rest) {
  let idx = 0;
  let expr;
  if (rest.length && /^\d+$/.test(rest[0])) {
    idx = Number(rest[0]);
    expr = rest.slice(1).join(' ');
  } else {
    expr = rest.join(' ');
  }
  const page = await targetAt(idx);
  const r = await cdpCall(page.webSocketDebuggerUrl, 'Runtime.evaluate', {
    expression: expr,
    returnByValue: true,
    awaitPromise: true,
  });
  if (r.exceptionDetails) {
    const d = r.exceptionDetails.exception || {};
    console.error('JS 异常: ' + (d.description || r.exceptionDetails.text));
    process.exit(1);
  }
  const v = r.result;
  if (v.value !== undefined) {
    const s = typeof v.value === 'string' ? v.value : JSON.stringify(v.value, null, 2);
    console.log(s.length > 20000 ? s.slice(0, 20000) + '\n...(截断)' : s);
  } else if (v.type === 'undefined') {
    console.log('undefined');
  } else {
    console.log(JSON.stringify(v, null, 2));
  }
}

async function cmdScreenshot(rest) {
  let idx = 0;
  let file;
  if (rest.length && /^\d+$/.test(rest[0])) {
    idx = Number(rest[0]);
    file = rest[1];
  } else {
    file = rest[0];
  }
  const page = await targetAt(idx);
  const r = await cdpCall(page.webSocketDebuggerUrl, 'Page.captureScreenshot', { format: 'png' });
  const fs = await import('node:fs');
  const out = file || 'cdp-shot.png';
  fs.writeFileSync(out, Buffer.from(r.data, 'base64'));
  console.log('已保存截图: ' + out);
}

async function main() {
  const [, , cmd, ...rest] = process.argv;
  await ensureAlive();
  if (!cmd) return usage();
  switch (cmd) {
    case 'tabs':
      return cmdTabs();
    case 'open':
      if (!rest[0]) throw new Error('需要 url 参数');
      return cmdOpen(rest[0]);
    case 'eval':
      if (!rest.length) throw new Error('需要 JS 代码参数');
      return cmdEval(rest);
    case 'screenshot':
      return cmdScreenshot(rest);
    default:
      return usage();
  }
}

main().catch((e) => {
  console.error('错误: ' + e.message);
  process.exit(1);
});
