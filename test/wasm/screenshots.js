// Regenerates doc/images/bench.png: drives the browser bench in headless
// Chrome through the DevTools protocol with the page's default on-board,
// the ETCS on-board of evc/ (onboard.wasm), runs the start of mission by
// touch like a driver would (the driver ID, level 1, the train data, the
// train running number, 'Start', the acknowledgement of Staff Responsible
// held on C1 and of every brake release the on-board asks for), waits for
// the mode Full Supervision on the page's own readout of the on-board and
// takes the screenshot once the train has run in FS for a while of the
// page's simulated time (a few minutes, real time).
//
//   test/wasm/build.sh
//   node test/wasm/screenshots.js [output directory, default doc/images]
//
// The repository is served by this process from 127.0.0.1 on a free port;
// Chrome runs with a temporary profile; both are stopped by this process
// when it ends. CHROME overrides the browser binary (default: Google
// Chrome on macOS); SHOT_FS_SECONDS the simulated seconds in FS before the
// picture (45).
// The DMI-only images come from the regression runner instead:
//   DUMP=1 obj/dmi_test && test/tools/frame2png.py test/golden/<name>.actual out.png
const { spawn } = require('child_process');
const fs = require('fs');
const http = require('http');
const path = require('path');
const os = require('os');

if (typeof WebSocket === 'undefined') {
  console.error('screenshots: this node has no WebSocket (the DevTools protocol needs it): node 22 or later');
  process.exit(2);
}
const root = path.resolve(__dirname, '..', '..');
const out = path.resolve(process.argv[2] || path.join(root, 'doc', 'images'));
const CHROME = process.env.CHROME || '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome';
const FS_SECONDS = Number(process.env.SHOT_FS_SECONDS || 45);
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const TYPES = {
  '.html': 'text/html', '.css': 'text/css', '.js': 'text/javascript', '.wasm': 'application/wasm',
  '.json': 'application/json', '.png': 'image/png', '.wav': 'audio/wav', '.cfg': 'application/octet-stream',
};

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
  const server = await serve();
  const http_port = server.address().port;
  const port = 9400 + Math.floor(Math.random() * 400);
  const profile = fs.mkdtempSync(path.join(os.tmpdir(), 'dmi-shot-'));
  const chrome = spawn(CHROME, [
    '--headless=new', '--disable-gpu', '--hide-scrollbars',
    '--autoplay-policy=no-user-gesture-required', '--mute-audio',
    `--remote-debugging-port=${port}`, '--window-size=800,1700',
    `--user-data-dir=${profile}`, `http://127.0.0.1:${http_port}/test/wasm/`,
  ], { stdio: 'ignore' });
  try {
    let target;
    for (let i = 0; i < 40 && !target; i++) {
      await sleep(500);
      try {
        const list = await (await fetch(`http://127.0.0.1:${port}/json/list`)).json();
        target = list.find((t) => t.type === 'page' && t.url.includes('test/wasm'));
      } catch (e) { /* not up yet */ }
    }
    if (!target) throw new Error('Chrome did not start');
    const ws = new WebSocket(target.webSocketDebuggerUrl);
    await new Promise((r) => { ws.onopen = r; });
    let id = 0; const pending = new Map();
    ws.onmessage = (m) => { const d = JSON.parse(m.data); if (pending.has(d.id)) { pending.get(d.id)(d.result); pending.delete(d.id); } };
    const send = (method, params = {}) => new Promise((r) => { pending.set(++id, r); ws.send(JSON.stringify({ id, method, params })); });
    const evalJSON = async (expr) => JSON.parse((await send('Runtime.evaluate', { expression: `JSON.stringify(${expr})`, returnByValue: true })).result.value);

    await sleep(2500);
    const chosen = await evalJSON(`document.getElementById('onboard').value`);
    if (chosen !== 'etcs') throw new Error(`the page's on-board is ${chosen}, not the ETCS on-board`);
    const rect = await evalJSON(`document.getElementById('myCanvas').getBoundingClientRect()`);
    const press = async (x, y, hold = 160) => {
      const p = { x: rect.left + x, y: rect.top + y, button: 'left', clickCount: 1 };
      await send('Input.dispatchMouseEvent', { type: 'mousePressed', ...p });
      await sleep(hold);
      await send('Input.dispatchMouseEvent', { type: 'mouseReleased', ...p });
      await sleep(320);
    };
    // DMI_Windows.Window_ID_T, in its declaration order (dmi/dmi_windows.ads):
    // dmi.dmi_window_top() names the window a navigation touch reached, so a
    // stale coordinate fails loudly here instead of silently taking a wrong
    // screenshot
    const WINDOWS = ['Main', 'Override', 'Data_View', 'Special', 'Settings',
      'Driver_ID', 'Level', 'TRN', 'Train_Data', 'Train_Data_Validation',
      'SR_Data', 'Adhesion', 'Volume', 'Brightness', 'ATO_Selector',
      'Radio_Data', 'GSMR_Network', 'RBC_Data', 'Radio_Network_Type',
      'One_Radio', 'Set_VBC', 'Set_VBC_Validation', 'Remove_VBC',
      'Remove_VBC_Validation', 'System_Version', 'Language'];
    const expectWindow = async (name) => {
      const code = await evalJSON('window.dmi.dmi_window_top()');
      const got = code < 0 ? 'none' : (WINDOWS[code] ?? `#${code}`);
      if (got !== name) {
        throw new Error(`expected the ${name} window, the DMI shows ${got} `
          + `(dmi_window_top ${code}): a touch coordinate is stale`);
      }
    };
    // the page's readout of the on-board ("mode FS, level 1 | TIU ...")
    const state = async () => evalJSON(`document.getElementById('onboard_state').textContent`);
    const simTime = async () => parseFloat((await evalJSON(`document.getElementById('stats').textContent`)).match(/t=([0-9.]+)/)[1]);
    const until = async (what, done, act, limit) => {
      const end = (await simTime()) + limit;
      for (;;) {
        const s = await state();
        if (done(s)) return s;
        if (await simTime() > end) {
          await shot('bench-failed');
          throw new Error(`no ${what} after ${limit} s of the page's time: ${s}`);
        }
        if (act) await act(s);
        await sleep(500);
      }
    };
    const shot = async (name) => {
      const top = await evalJSON(`document.querySelector('.panel').getBoundingClientRect().top + window.scrollY`);
      const bottom = await evalJSON(`document.querySelector('.bezel').getBoundingClientRect().bottom + window.scrollY`);
      const r = await send('Page.captureScreenshot', { format: 'png', captureBeyondViewport: true,
        clip: { x: 0, y: Math.max(0, top - 8), width: 800, height: bottom - top + 24, scale: 1 } });
      fs.writeFileSync(`${out}/${name}.png`, Buffer.from(r.data, 'base64'));
      console.log('shot', name, '|', await state(), '|', await evalJSON(`document.getElementById('stats').textContent`));
    };

    // DMI Tables 49 and 50: the Driver ID window opens when the on-board
    // reports the start of mission possible (SB, the desk open)
    await until('Driver ID window', () => true, null, 10);
    for (let i = 0; i < 20 && await evalJSON('window.dmi.dmi_window_top()') !== WINDOWS.indexOf('Driver_ID'); i++) {
      await sleep(500);
    }
    await expectWindow('Driver_ID');
    // DMI 10.3.1.22: [Enter] is the data part of the input field itself
    const ENTER = [487, 90];                    // Table 22, merged data part
    const FIELD = i => [589, 40 + (i - 1) * 50]; // Table 23, data parts
    const NEXT = [539, 440];                    // Table 23, right of [Close]
    // DMI 10.3.5.17: the Driver ID keyboard is alphanumeric. Three
    // different keys in a row enter their numbers; the same key again
    // within 2 s would walk through its letters instead (10.3.2.5)
    for (const k of [[385, 240], [487, 240], [589, 240]]) await press(...k); // 123
    await press(...ENTER);                      // -> level
    await expectWindow('Level');
    await press(385, 240); await press(...ENTER); // Level 1, accepted
    await expectWindow('Main');
    // Table 33 #3 'Train data', enabled once the on-board confirms the
    // driver ID and the level
    await sleep(1500);
    await press(410, 140);                      // Train data (1/2)
    await expectWindow('Train_Data');
    await press(385, 240); await press(...FIELD(1)); // train category PASS 1
    for (const k of [[385, 290], [487, 390], [487, 390]]) await press(...k); // 400
    await press(...FIELD(2));
    for (const k of [[385, 240], [589, 240], [487, 290]]) await press(...k); // 135
    await press(...FIELD(3));
    for (const k of [[385, 240], [385, 290], [487, 390]]) await press(...k); // 140
    await press(...FIELD(4));
    await press(...NEXT);                       // Train data (2/2)
    await expectWindow('Train_Data');
    await press(385, 240); await press(...FIELD(1)); // axle load category A
    await press(385, 340); await press(...FIELD(2)); // airtight: No
    await press(487, 290); await press(...FIELD(3)); // loading gauge Out of GC
    await press(167, 440);                      // entry complete? -> validation
    await expectWindow('Train_Data_Validation');
    await press(487, 40);                       // validation: accept 'Yes'
    await expectWindow('TRN');                  // Table 50 D6, not yet valid
    for (const k of [[385, 290], [385, 340], [385, 240], [385, 240]]) await press(...k); // 4711
    await press(...ENTER);                      // -> Main window
    await expectWindow('Main');
    await sleep(1500);                          // 'Start' enabled once all is confirmed
    await press(410, 90);                       // Table 33 #1 'Start'
    // SUBSET-026 5.4.5.3 h): SR proposed in level 1 without a radio
    // session; its acknowledgement on C1 (DMI 5.4.1.4) is a delay-type
    // button (8.2.3.1.4, 5.3.2.6.6: held 2 s)
    // (C at 0, 315 of Display.Main_Layout, C1 at 165, 0 in it, 58 by 50)
    await until('mode SR', (s) => /^mode SR\b/.test(s),
      async () => { await sleep(1000); await press(165 + 29, 315 + 25, 2100); }, 60);
    // 4.6.3 [32]: FS at the movement authority of the first balise group;
    // a brake release the on-board asks for is acknowledged on its area
    // (DMI 8.2.2.3.5: C8, C9 and E1, from 0, 315 to 54, 390)
    const BRAKE_ACK = [27, 352];
    await until('mode FS', (s) => /^mode FS\b/.test(s),
      async (s) => { if (s.includes('brake release')) await press(...BRAKE_ACK); }, 600);
    const fsAt = await simTime();
    await until(`${FS_SECONDS} s in FS`, () => false,
      async (s) => {
        if (s.includes('brake release')) await press(...BRAKE_ACK);
        if (!/^mode FS\b/.test(s)) throw new Error(`FS left: ${s}`);
        if (await simTime() >= fsAt + FS_SECONDS) throw new Error('done');
      }, FS_SECONDS + 60).catch((e) => { if (e.message !== 'done') throw e; });
    await shot('bench');
    ws.close();
  } finally {
    // Chrome stopped by its process id, its profile removed once it has
    // exited; the server closed
    const exited = new Promise((r) => chrome.once('exit', r));
    chrome.kill();
    await Promise.race([exited, sleep(5000)]);
    server.close();
    fs.rmSync(profile, { recursive: true, force: true });
  }
})().catch((e) => { console.error(e); process.exit(1); });
