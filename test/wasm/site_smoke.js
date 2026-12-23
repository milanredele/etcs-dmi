// The website, headless: assembles it (test/wasm/site.sh) into obj/,
// checks every page well formed and every relative link of every page
// resolved (test/tools/site_docs.py --lint), then runs each demo's logic
// on the modules as test/wasm/smoke.js does, without a browser:
//   dmi-frame  the first picture of each scenario has its golden's hash,
//              and the scenario runs on live;
//   mission    its cycles give the train the speeds of onboard_smoke.js's
//              run (the same start of mission, the same acknowledgements),
//              and on to the stop a braking curve: the permitted speed
//              comes down before the end of authority;
//   frames     every frame of those cycles decodes to a named message;
//   scenario   every scenario of the guide to its end, what each step says
//              must hold there; copies with a wrong expectation fail;
//   touch-map  the areas of the generated table where display.ads has them.
// Without the modules (test/wasm/build.sh not run) it says so and passes.
// Run from the repository root: node test/wasm/site_smoke.js
const fs = require('fs');
const path = require('path');
const crypto = require('crypto');
const { execFileSync } = require('child_process');
const { pathToFileURL } = require('url');

const root = path.resolve(__dirname, '..', '..');
const out = path.join(root, 'obj', 'site_smoke');
const CYCLES = 600;   // onboard_smoke.js's golden run

let failures = 0;
function check(ok, what) {
  if (ok) console.log(`pass: ${what}`);
  else { failures++; console.log(`FAIL: ${what}`); }
}

async function main() {
  for (const f of ['dmi.wasm', 'evc.wasm', 'onboard.wasm']) {
    if (!fs.existsSync(path.join(__dirname, f))) {
      console.log(`site_smoke.js: skipped, test/wasm/${f} is not built (test/wasm/build.sh)`);
      return 0;
    }
  }
  // --- the site assembled, its pages and links ---------------------------
  execFileSync('sh', [path.join(__dirname, 'site.sh'), out], { stdio: 'inherit' });
  let lint = '';
  try {
    lint = execFileSync('python3', [path.join(root, 'test/tools/site_docs.py'), '--lint', out]).toString();
    check(true, lint.trim().split('\n').pop());
  } catch (e) {
    console.log(e.stdout.toString());
    check(false, 'the assembled site\'s pages and links');
  }
  for (const page of ['index.html', 'docs/index.html', 'docs/tour.html', 'guide/index.html',
                      'guide/start-of-mission.html', 'guide/braking.html', 'test/wasm/index.html']) {
    check(fs.existsSync(path.join(out, page)), `the site has ${page}`);
  }
  const landing = fs.readFileSync(path.join(out, 'index.html'), 'utf8');
  check(!/http-equiv="refresh"/.test(landing) && /data-demo="mission"/.test(landing)
        && !/\{\{/.test(landing),
        'the landing page is the root (no redirect), with the mission demo, every field filled');

  // --- the demos' code as the site serves it -----------------------------
  // the site's scripts are ES modules in .js files: a browser knows by the
  // script tag, node by this package.json in the test's own assembly (a
  // node before 22.7 takes a .js file without it for CommonJS and fails)
  fs.writeFileSync(path.join(out, 'js', 'package.json'), '{"type": "module"}\n');
  const load = (p) => import(pathToFileURL(path.join(out, 'js', p)).href);
  const W = await load('wasm.js');
  const { SCENARIOS, Scenario } = await load('demos/dmi-frame.js');
  const { Mission, SOM, ACK } = await load('demos/mission.js');
  const { FrameLog } = await load('demos/frames.js');
  const { areaAt } = await load('demos/touch-map.js');
  const { DEMOS } = await load('generated/demos.js');
  const { MESSAGES } = await load('generated/protocol.js');
  const { SUB_AREAS, AREAS } = await load('generated/display.js');
  const modules = {};
  for (const m of ['dmi', 'evc', 'onboard']) {
    modules[m] = new WebAssembly.Module(fs.readFileSync(path.join(out, 'test', 'wasm', `${m}.wasm`)));
  }
  const golden = (n) => fs.readFileSync(path.join(root, 'test', 'golden', n + '.sha256'), 'utf8').trim();
  const hash = (f) => crypto.createHash('sha256').update(f.pixels).digest('hex');

  check(JSON.stringify(Object.keys(SCENARIOS)) === JSON.stringify(DEMOS['dmi-frame'].scenario)
        && DEMOS['touch-map'].scenario.every((s) => s in SCENARIOS),
        'the scenarios of dmi-frame.js are those the generator knows');
  for (const [name, def] of Object.entries(SCENARIOS)) {
    const s = new Scenario(modules, name);
    s.start();
    const actual = hash(s.render());
    check(actual === golden(def.golden), `dmi-frame ${name}: the first picture is the golden ${def.golden}`
          + (actual === golden(def.golden) ? '' : ` (got ${actual})`));
    for (let i = 0; i < 40; i++) s.advance(50);
    s.touch(0, 320, 240); s.touch(1, 320, 240);
    s.advance(100);
    s.render();
    if (name === 'fs-csm') {
      check(s.dmi.dmi_link_lost() === 0, 'dmi-frame fs-csm: live for 2 s, the link stays up');
    } else {
      check(true, `dmi-frame ${name}: live for 2 s and a touch without a trap`);
    }
  }

  // the reference: onboard_smoke.js's loop, the train's speed per cycle
  const reference = [];
  {
    const ob = W.instantiate(modules.onboard, 'onboard.wasm');
    ob.onboard_reset();
    ob.onboard_set_desk(0, 1);
    for (let i = 0; i < CYCLES; i++) {
      ob.onboard_step(100);
      W.transmit(ob, 'onboard');
      if (ob.onboard_ack_requested()) W.receive(ob, 'onboard', ACK);
      if (i < SOM.length) W.receive(ob, 'onboard', SOM[i]);
      reference.push(ob.onboard_speed());
    }
  }
  const mission = new Mission(modules);
  const log = new FrameLog(mission);
  for (let i = 0; i < CYCLES; i++) mission.cycle();
  const speeds = mission.samples.map((s) => s.speed);
  const first = speeds.findIndex((v, i) => v !== reference[i]);
  check(first === -1 && Math.max(...speeds) > 0,
        `mission: ${CYCLES} cycles give the speeds of onboard_smoke.js's run`
        + ` (top ${Math.max(...speeds)} km/h)` + (first === -1 ? '' : `, first difference at cycle ${first}`));
  const modes = new Set(mission.samples.map((s) => s.mode));
  check(modes.has(7) && modes.has(2), `mission: SR then FS (modes ${[...modes].sort().join(',')})`);
  const lastSample = mission.samples[mission.samples.length - 1];
  check(lastSample.vTrain !== null && lastSample.vPerm !== null
        && Math.abs(lastSample.vTrain - lastSample.speed) <= 1,
        `mission: the speed state's train speed is the train's (${lastSample.vTrain} km/h,`
        + ` permitted ${lastSample.vPerm})`);
  const counts = [...log.counts].sort().map(([k, n]) => `${k} ${n}`).join(', ');
  check(log.total > 0 && log.unknown === 0,
        `frames: ${log.total} frames of ${CYCLES} cycles, every one a named message (${counts})`);
  check(log.counts.get('to-onboard MSG_DRIVER_DATA') === 3 && log.counts.get('to-onboard MSG_DMI_HELLO') >= 1,
        'frames: the start of mission\'s three data frames and the DMI\'s hello to the on-board among them');
  let fixed = true;
  for (const m of Object.values(MESSAGES)) {
    const size = m.fields.reduce((n, [, t]) => n + parseInt(t.slice(1), 10) / 8, 0);
    if (m.length !== null && size > m.length) fixed = false;
  }
  check(fixed && MESSAGES[0x01].name === 'MSG_SPEED_STATE' && MESSAGES[0x01].fields.length === 12,
        'frames: the generated table, MSG_SPEED_STATE\'s twelve fields, none beyond a fixed length');

  // on to the stop: the permitted speed comes down before the end
  let peak = 0, lowered = false;
  for (let i = 0; i < 20000; i++) {
    mission.cycle();
    const s = mission.samples[mission.samples.length - 1];
    if (s.vPerm !== null) peak = Math.max(peak, s.vPerm);
    if (s.vPerm !== null && s.vPerm < peak && s.vTrain > 0) lowered = true;
    if (s.speed === 0 && i > 100) break;
  }
  const pos = mission.onboard.onboard_position();
  check(lowered && pos > 0 && pos < 10000,
        `mission: the permitted speed comes down from ${peak} km/h and the train stops at ${pos} m,`
        + ' before the end of authority (10 000 m)');
  const features = new Mission(modules, { preset: 'features' });
  for (let i = 0; i < 300; i++) features.cycle();
  check(features.onboard.onboard_failed() === 0, 'mission preset=features: 300 cycles without a trap');

  // scenario: every one to its end, each step's "must hold" at its end, a
  // reader who goes on at once and one who reads for a minute where the
  // train stands
  const { Player, playAll, load: loadScenario, placeOf } = await load('demos/scenario.js');
  for (const name of DEMOS.scenario.name) {
    const all = await loadScenario(name);
    for (const step of all[name].steps) for (const m of step.look) placeOf(m.at);
    for (const pause of [0, 60]) {
      const results = playAll(new Player(modules, all, name), pause);
      for (const r of results) {
        const s = r.state;
        check(r.bad.length === 0, `scenario ${name}${pause ? `, ${pause} s between steps` : ''}: ${r.title}`
              + (r.bad.length ? `: ${r.bad.join('; ')}`
                : ` (${s.mode} ${s.level}, ${s.speed} km/h at ${s.position} m, ${s.status})`));
      }
      check(results.length === all[name].steps.length + 1,
            `scenario ${name}: ${results.length - 1} of ${all[name].steps.length} steps played`);
    }
  }
  // the control: a copy that expects what does not come fails, at the step
  // that expects it and with what is wrong; and a condition that never
  // holds ends at its bound
  {
    const name = 'braking-to-a-target', all = await loadScenario(name);
    const copy = (k, change) => ({ ...all, [name]: { ...all[name], steps: all[name].steps.map(
      (s, i) => (i === k ? { ...s, ...change } : s)) } });
    const wrong = (k, change) => playAll(new Player(modules, copy(k, change), name));
    const steps = all[name].steps;
    const fails = (results, k, what) => results.length === k + 2 && results[k + 1].title === steps[k].title
      && results.slice(0, -1).every((r) => r.bad.length === 0)
      && results[k + 1].bad.length === 1 && results[k + 1].bad[0].includes(what);
    const mode = wrong(1, { holds: { ...steps[1].holds, mode: 'SR' } });
    check(fails(mode, 1, 'mode is FS, not SR'), `the control: a wrong mode fails the step "${mode.at(-1).title}": ${mode.at(-1).bad}`);
    const colour = wrong(3, { holds: { ...steps[3].holds, picture: { B1: 'RED' } } });
    check(fails(colour, 3, 'B1 shows no RED'), `the control: a wrong colour fails the step "${colour.at(-1).title}": ${colour.at(-1).bad}`);
    const never = wrong(0, { do: [{ until: { status: 'intervention' }, within: 5 }] });
    check(fails(never, 0, 'after 5 s'), `the control: a wait past its bound fails the step "${never.at(-1).title}": ${never.at(-1).bad}`);
  }
  // what the chapters' "Try it" promise the reader who takes over
  {
    const upTo = async (name, title) => {
      const p = new Player(modules, await loadScenario(name), name);
      p.arrive();
      for (let k = 0; ; k++) {
        for (const _ of p.play(k)) { /* a cycle each */ }
        if (p.def.steps[k].title === title) return p;
      }
    };
    const run = (g) => { for (const _ of g) { /* a cycle each */ } };
    const no = await upTo('start-of-mission', 'Complete the train data');
    run(no.press('key 7')); run(no.press('validation field')); run(no.wait(1));
    check(no.state().window === 'Train_Data', `guide: 'No' to the validation goes back to the train data (${no.state().window})`);
    const brief = await upTo('start-of-mission', 'Press Start');
    run(brief.press('C1', 0.5)); run(brief.wait(3));
    check(brief.state().mode === 'SB' && brief.state().ack === 'SR', 'guide: a short touch does not acknowledge Staff Responsible');
    const brakes = async (name, title, demand) => {
      const p = await upTo(name, title), seen = new Set();
      p.setDesk(demand);
      for (let i = 0; i < 200; i++) { p.cycle(); seen.add(p.state().brake); }
      return [...seen].join(', ');
    };
    const quick = await brakes('braking-to-a-target', 'The warning', -60);
    check(quick === 'none', `guide: braking at the warning, no brake command follows (${quick})`);
    const power = await brakes('braking-to-a-target', 'The release speed', 60);
    check(power.includes('emergency'), `guide: above the release speed the emergency brake (${power})`);
  }

  // touch-map: the sub-areas of display.adb at their places
  check(Object.keys(SUB_AREAS).length === 69 && Object.keys(AREAS).length === 9,
        `touch-map: ${Object.keys(SUB_AREAS).length} sub-areas, ${Object.keys(AREAS).length} areas`);
  const b8 = areaAt(54 + 140, 15 + 216), g13 = areaAt(600, 460), c = areaAt(30, 330);
  check(b8 && b8[0] === 'B8' && g13 && g13[0] === 'F9' && c && c[0] === 'C8',
        `touch-map: the centre of B8 (DMI 6.3.1.2 g) is in B8 (${b8 && b8[0]}),`
        + ` (600, 460) in ${g13 && g13[0]}, (30, 330) in ${c && c[0]}`);

  console.log(`failures: ${failures}`);
  return failures ? 1 : 0;
}

main().then((code) => process.exit(code), (e) => { console.log(`FAIL: ${e.stack}`); process.exit(1); });
