// Pictures of the assembled website for a human to look at: every page
// (the landing page and every chapter the assembly wrote) at 1280 and at
// 390 pixels wide, in the dark and the light scheme, after its demos had
// ten seconds, into obj/site-shots/<page>-<width>-<scheme>.png, through
// the DevTools protocol of a headless Chrome (no package). A story of the
// guide is then played to its end by its buttons, with a second picture at
// step 6 (<page>-<width>-<scheme>-step6.png); a story that stops on the
// way counts as a message. Every console
// message and exception of each page is printed, and every element wider
// than the window that no box of its own scrolls (OVERFLOW below); the
// exit status is 1 when there was one (or a page did not load), 0
// otherwise.
//
//   test/wasm/site.sh obj/site                    (after test/wasm/build.sh)
//   node test/wasm/site_shots.js obj/site [obj/site-shots]
//
// The pages are served by this process from 127.0.0.1 on a free port,
// Chrome runs with a temporary profile; both are stopped by this
// process when it ends. CHROME overrides the browser binary (default:
// Google Chrome on macOS); SHOT_WAIT the demos' time in ms (10000).
const { spawn } = require('child_process');
const fs = require('fs');
const http = require('http');
const os = require('os');
const path = require('path');

if (typeof WebSocket === 'undefined') {
  console.error('site_shots: this node has no WebSocket (the DevTools protocol needs it): node 22 or later');
  process.exit(2);
}
const root = path.resolve(process.argv[2] || 'obj/site');
const out = path.resolve(process.argv[3] || path.join(__dirname, '..', '..', 'obj', 'site-shots'));
const CHROME = process.env.CHROME || '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome';
const WAIT = Number(process.env.SHOT_WAIT || 10000);
const WIDTHS = [1280, 390];
const SCHEMES = ['dark', 'light'];
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const TYPES = {
  '.html': 'text/html', '.css': 'text/css', '.js': 'text/javascript', '.mjs': 'text/javascript',
  '.wasm': 'application/wasm', '.json': 'application/json', '.png': 'image/png',
  '.svg': 'image/svg+xml', '.wav': 'audio/wav', '.cfg': 'application/octet-stream',
};

// What is wider than the window: the page itself (a phone scrolls it
// sideways), or an element that reaches past the window's right edge with
// no box around it that scrolls or clips it (it is cut off); the outermost
// such element only, at most eight. Each is reported as a message.
const OVERFLOW = `(() => {
  const W = document.documentElement.clientWidth, out = [];
  if (document.documentElement.scrollWidth > W) {
    out.push('the page is ' + document.documentElement.scrollWidth + ' px wide in ' + W);
  }
  const held = (el) => {
    for (let p = el.parentElement; p && p !== document.body; p = p.parentElement) {
      if (['auto', 'scroll', 'hidden', 'clip'].includes(getComputedStyle(p).overflowX)) return true;
    }
    return false;
  };
  const over = (el) => el.getBoundingClientRect().right > W + 0.5 && !held(el);
  for (const el of document.body.querySelectorAll('*')) {
    if (out.length >= 8 || !over(el) || (el.parentElement !== document.body && over(el.parentElement))) continue;
    const r = el.getBoundingClientRect();
    out.push(el.tagName.toLowerCase() + (el.className ? '.' + String(el.className).split(' ')[0] : '')
      + ' "' + (el.textContent || '').trim().slice(0, 30) + '" reaches ' + Math.round(r.right) + ' px');
  }
  return out;
})()`;

// A story of the guide (the demo "scenario") by its first button, "Next" and
// "Skip to the end of this step" in turn, until step `last` has ended (0:
// the last one). Gives what is wrong, null when nothing is, 'no story' on a
// page without one
const STORY = `async (last) => {
  const el = document.querySelector('figure[data-demo="scenario"]');
  if (!el) return 'no story';
  const next = el.querySelector('button.primary');
  if (!next) return 'the demo has no button: ' + el.textContent.slice(0, 120);
  const title = () => el.querySelector('.scenario-title').textContent;
  for (let i = 0; i < 80; i++) {
    const m = /^Step (\\d+) of (\\d+)/.exec(title());
    const ended = el.querySelector('.scenario-caption ol') !== null;
    if (m && ended && Number(m[1]) === (last || Number(m[2]))) return null;
    if (!next.disabled) next.click();
    await new Promise((r) => setTimeout(r, 120));
  }
  return 'stopped at "' + title() + '": ' + el.querySelector('.scenario-caption').textContent.slice(0, 200);
}`;

// The pages: index.html at the root and every .html below it but the
// bench's own (test/wasm), whose page is not the site's
function pages(dir, rel = '') {
  const list = [];
  for (const e of fs.readdirSync(path.join(dir, rel), { withFileTypes: true })) {
    const r = path.join(rel, e.name);
    if (e.isDirectory()) {
      if (r !== path.join('test', 'wasm')) list.push(...pages(dir, r));
    } else if (e.name.endsWith('.html')) {
      list.push(r);
    }
  }
  return list.sort();
}

function serve() {
  const server = http.createServer((req, res) => {
    let p = decodeURIComponent(new URL(req.url, 'http://x').pathname);
    if (p.endsWith('/')) p += 'index.html';
    const file = path.join(root, path.normalize(p));
    if (!file.startsWith(root) || !fs.existsSync(file) || fs.statSync(file).isDirectory()) {
      res.writeHead(404); res.end(); return;
    }
    res.writeHead(200, { 'Content-Type': TYPES[path.extname(file)] || 'application/octet-stream' });
    fs.createReadStream(file).pipe(res);
  });
  return new Promise((r) => server.listen(0, '127.0.0.1', () => r(server)));
}

(async () => {
  if (!fs.existsSync(path.join(root, 'index.html'))) {
    console.log(`site_shots: no ${root}/index.html (test/wasm/site.sh ${root})`);
    process.exit(1);
  }
  fs.mkdirSync(out, { recursive: true });
  const server = await serve();
  const base = `http://127.0.0.1:${server.address().port}/`;
  const debugPort = 9400 + Math.floor(Math.random() * 400);
  const profile = fs.mkdtempSync(path.join(os.tmpdir(), 'site-shots-'));
  const chrome = spawn(CHROME, [
    '--headless=new', '--disable-gpu', '--hide-scrollbars', '--mute-audio',
    `--remote-debugging-port=${debugPort}`, '--window-size=1200,900',
    `--user-data-dir=${profile}`, 'about:blank',
  ], { stdio: 'ignore' });
  let problems = 0;
  try {
    let target;
    for (let i = 0; i < 40 && !target; i++) {
      await sleep(500);
      try {
        const list = await (await fetch(`http://127.0.0.1:${debugPort}/json/list`)).json();
        target = list.find((t) => t.type === 'page');
      } catch (e) { /* not up yet */ }
    }
    if (!target) throw new Error('Chrome did not start');
    const ws = new WebSocket(target.webSocketDebuggerUrl);
    await new Promise((r) => { ws.onopen = r; });
    let id = 0; const pending = new Map(); let logs = [];
    ws.onmessage = (m) => {
      const d = JSON.parse(m.data);
      if (d.method === 'Runtime.consoleAPICalled') {
        logs.push(`console.${d.params.type}: ` + d.params.args.map((a) => a.value ?? a.description).join(' '));
      } else if (d.method === 'Runtime.exceptionThrown') {
        const x = d.params.exceptionDetails;
        logs.push(`exception: ${(x.exception && x.exception.description) || x.text} (${x.url || ''}:${x.lineNumber})`);
      } else if (d.method === 'Log.entryAdded') {
        logs.push(`log.${d.params.entry.level}: ${d.params.entry.text} ${d.params.entry.url || ''}`);
      }
      if (pending.has(d.id)) { pending.get(d.id)(d); pending.delete(d.id); }
    };
    const send = (method, params = {}) => new Promise((r) => {
      const i = ++id; pending.set(i, r); ws.send(JSON.stringify({ id: i, method, params }));
    });
    await send('Runtime.enable'); await send('Page.enable'); await send('Log.enable');
    for (const page of pages(root)) {
      for (const width of WIDTHS) {
        for (const scheme of SCHEMES) {
          logs = [];
          await send('Emulation.setEmulatedMedia', { features: [{ name: 'prefers-color-scheme', value: scheme }] });
          await send('Emulation.setDeviceMetricsOverride',
            { width, height: 900, deviceScaleFactor: 1, mobile: width < 600 });
          const nav = await send('Page.navigate', { url: base + page.split(path.sep).join('/') });
          if (nav.error || nav.result.errorText) logs.push(`navigation: ${JSON.stringify(nav.error || nav.result.errorText)}`);
          await sleep(1500);
          // the whole page in the viewport, so that every demo is in view
          // and runs (they start when scrolled into view)
          const m = (await send('Page.getLayoutMetrics')).result;
          const height = Math.min(Math.ceil((m.cssContentSize || m.contentSize).height), 12000);
          await send('Emulation.setDeviceMetricsOverride',
            { width, height, deviceScaleFactor: 1, mobile: width < 600 });
          await sleep(WAIT);
          const layout = (await send('Runtime.evaluate', { expression: OVERFLOW, returnByValue: true }))
            .result.result.value || [];
          for (const l of layout) logs.push(`layout: ${l}`);
          const shot = await send('Page.captureScreenshot', { format: 'png' });
          const name = `${page.replace(/\.html$/, '').split(path.sep).join('_')}-${width}-${scheme}.png`;
          fs.writeFileSync(path.join(out, name), Buffer.from(shot.result.data, 'base64'));
          // a story of the guide, its buttons pressed as a reader does: a
          // second picture at step 6, then on to its last step
          for (const last of [6, 0]) {
            const r = (await send('Runtime.evaluate',
              { expression: `(${STORY})(${last})`, awaitPromise: true, returnByValue: true })).result.result.value;
            if (r === 'no story') break;
            if (r) logs.push(`story: ${r}`);
            if (last === 0) break;
            const step = await send('Page.captureScreenshot', { format: 'png' });
            fs.writeFileSync(path.join(out, name.replace(/\.png$/, '-step6.png')), Buffer.from(step.result.data, 'base64'));
          }
          console.log(`${name}: ${width} x ${height}, ${logs.length} messages`);
          for (const l of logs) console.log('  ' + l);
          problems += logs.length;
        }
      }
    }
    ws.close();
  } catch (e) {
    console.log('site_shots: ' + e.message);
    problems += 1;
  } finally {
    // Chrome stopped by its process id; its profile removed once it has
    // exited (it writes its cache until then)
    const exited = new Promise((r) => chrome.once('exit', r));
    chrome.kill();
    await Promise.race([exited, sleep(5000)]);
    server.close();
    try {
      fs.rmSync(profile, { recursive: true, force: true });
    } catch (e) {
      console.log(`site_shots: the temporary profile ${profile} left: ${e.code}`);
    }
  }
  console.log(`site_shots: ${problems} console messages or exceptions; pictures in ${out}`);
  process.exit(problems ? 1 : 0);
})();
