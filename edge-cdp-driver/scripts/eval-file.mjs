// CDP evaluate helper that reads the JS expression from a FILE.
// Why: `cdp.mjs eval` takes the JS as a CLI argument, which breaks as soon as the
// expression contains quotes (regex literals, string literals, JSON) — the shell eats
// them and you get a quoting/syntax error. Writing the expression to a file sidesteps
// all shell quoting.
//
// usage: node eval-file.mjs <urlSubstring> <exprFile>
//   urlSubstring : substring matched against tab URLs (from /json/list)
//   exprFile     : file containing the JS expression; may contain top-level await,
//                  but a plain returned value / promise also works
//
// port: DSH_CDP_PORT env var (default 9222)
//
// example:
//   DSH_CDP_PORT=9222 node eval-file.mjs bilibili.com expr.js

import fs from 'node:fs';

const PORT = process.env.DSH_CDP_PORT || '9222';
const [, , urlSub, exprFile] = process.argv;
if (!urlSub || !exprFile) {
  console.error('usage: node eval-file.mjs <urlSubstring> <exprFile>');
  process.exit(2);
}
const expr = fs.readFileSync(exprFile, 'utf8');

const list = await (await fetch('http://127.0.0.1:' + PORT + '/json/list')).json();
const pages = list.filter((t) => t.type === 'page');
const target = pages.find((t) => t.url.includes(urlSub));
if (!target) {
  console.error('no page matched. open pages:');
  for (const p of pages) console.error('  ' + p.url);
  process.exit(3);
}

const ws = new WebSocket(target.webSocketDebuggerUrl);
let id = 0;
const pending = new Map();

function send(method, params) {
  const msgId = ++id;
  return new Promise((resolve, reject) => {
    pending.set(msgId, { resolve, reject });
    ws.send(JSON.stringify({ id: msgId, method, params }));
  });
}

ws.addEventListener('message', (ev) => {
  const msg = JSON.parse(ev.data);
  if (msg.id && pending.has(msg.id)) {
    const { resolve, reject } = pending.get(msg.id);
    pending.delete(msg.id);
    if (msg.error) reject(new Error(JSON.stringify(msg.error)));
    else resolve(msg.result);
  }
});

await new Promise((r) => ws.addEventListener('open', r));

const res = await send('Runtime.evaluate', {
  expression: expr,
  awaitPromise: true,
  returnByValue: true,
  userGesture: true,
});

if (res.exceptionDetails) {
  console.error('EXCEPTION: ' + JSON.stringify(res.exceptionDetails).slice(0, 1500));
  ws.close();
  process.exit(1);
}
const v = res.result && res.result.value;
console.log(typeof v === 'string' ? v : JSON.stringify(v, null, 2));
ws.close();
process.exit(0);
