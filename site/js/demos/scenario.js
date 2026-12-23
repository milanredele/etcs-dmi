// Demo "scenario": a feature of ETCS told in steps the reader advances. A
// scenario is data, a file of its own in ../scenarios/ (its form: "Writing
// a scenario" of site/README.md); this file plays it on the DMI (dmi.wasm)
// and the on-board of evc/ (onboard.wasm), connected as in the demo
// "mission" but with nobody at the desk: the scenario moves the cab, the
// desk and a finger on the DMI's screen, the finger by the names of the
// generated tables (display.js, windows.js). A step ends with what must
// hold then; test/wasm/site_smoke.js plays every scenario and checks it.
import { Mission, CYCLE_MS, strip } from './mission.js';
import * as W from '../wasm.js';
import { makeScreen, note } from '../screen.js';
import { AREAS, SUB_AREAS, PALETTE } from '../generated/display.js';
import { WINDOWS, BUTTONS, MENUS, MODES, LEVELS } from '../generated/windows.js';

const MSG_SPEED_STATE = 0x01, MSG_MODE_LEVEL = 0x02, MSG_TEXT = 0x03, MSG_TEXT_REMOVE = 0x04;
const MSG_STATUS = 0x07, MSG_SOUND = 0x61;
const NONE = 0xFF;
export const MONITORING = ['CSM', 'TSM', 'RSM'];
export const STATUS = ['normal', 'indication', 'overspeed', 'warning', 'intervention'];
export const SOUNDS = ['click', 'Sinfo', 'S1', 'S2', 'S2 stop'];
const BRAKE_SIGN = ['none', 'shown', 'acknowledge', 'pending'];

// The place of a name: a sub-area or an area (C1, D), a button (key 1,
// field, next) or the label of a menu window's button (Main/Start)
export function placeOf(name) {
  if (name.includes('/')) {
    const [window, label] = name.split('/');
    const n = MENUS[window] && MENUS[window][label];
    if (!n) throw new Error(`no button "${name}"`);
    return BUTTONS[`menu ${n}`];
  }
  const r = BUTTONS[name] ?? SUB_AREAS[name] ?? AREAS[name];
  if (!r) throw new Error(`no area or button "${name}"`);
  return r;
}

const within = (v, [low, high]) => v !== null && v >= low && v <= high;

// One scenario on its own instances of the modules. The caller advances it
// by cycles of the on-board (100 ms): prepare() and play(k) are generators
// that give up control before each cycle, so that a page runs them at the
// pace it likes and a test at once.
export class Player {
  // scenarios: the scenarios by name (the one named by `after` among them)
  constructor(modules, scenarios, name, options = {}) {
    this.scenarios = scenarios;
    this.def = scenarios[name];
    if (!this.def) throw new Error(`no scenario ${name}`);
    this.mission = new Mission(modules, { preset: this.first().preset, utc: options.utc,
                                          scripted: false });
    this.mission.onFrame((direction, f) => this.listen(direction, f));
    this.reset();
  }

  // the scenario a chain of `after` begins with: its start is the start
  first() {
    let d = this.def;
    while (d.after) d = this.scenarios[d.after];
    return d;
  }

  reset() {
    this.modeAck = null;
    this.brakeSign = 'none';
    this.speeds = null;
    this.sounds = [];
    this.onSound = this.onSound ?? null;
    this.texts = new Map();
    this.finger = null;
    this.faster = 1;
    this.cruise = null;
    this.mission.reset();
    this.setCab(this.first().cab ?? 'A');
    this.setDesk(0);
  }

  setCab(cab) {
    this.cab = cab;
    this.mission.cabClosed = cab === 'none';
    this.mission.onboard.onboard_set_cab(cab === 'A' ? 1 : cab === 'B' ? 2 : 0);
  }

  // the desk: a demand of -100 (full brake) to 100 (full power), or 'auto'
  // for the bench's automatic driver, which follows the permitted speed
  setDesk(demand) {
    this.desk = demand;
    if (demand === 'auto') this.mission.onboard.onboard_set_desk(0, 1);
    else this.mission.onboard.onboard_set_desk(demand, 0);
  }

  listen(direction, f) {
    const p = new DataView(f.buffer, f.byteOffset + W.HEADER_LENGTH, f.length - W.HEADER_LENGTH);
    if (direction === 'to-onboard') {
      if (f[0] === MSG_SOUND) {
        this.sounds.push(SOUNDS[p.getUint8(0)]);
        if (this.onSound) this.onSound(p.getUint8(0));
      }
    } else if (f[0] === MSG_SPEED_STATE) {
      const flags = p.getUint8(18);
      this.speeds = { train: p.getUint16(0, true), permitted: p.getUint16(2, true),
                      target: p.getUint16(4, true),
                      release: flags & 1 ? p.getUint16(6, true) : null,
                      intervention: p.getUint16(8, true), distance: p.getUint32(12, true),
                      monitoring: MONITORING[p.getUint8(16)], status: STATUS[p.getUint8(19)] };
    } else if (f[0] === MSG_MODE_LEVEL) {
      this.modeAck = p.getUint8(2) === NONE ? null : MODES[p.getUint8(2)];
    } else if (f[0] === MSG_STATUS) {
      this.brakeSign = BRAKE_SIGN[p.getUint8(0)];
    } else if (f[0] === MSG_TEXT) {
      let text = '';
      for (let i = 0; i < p.getUint8(5); i++) text += String.fromCharCode(p.getUint8(6 + i));
      this.texts.set(p.getUint16(0, true), text);
    } else if (f[0] === MSG_TEXT_REMOVE) {
      this.texts.delete(p.getUint16(0, true));
    }
  }

  // One cycle: the driver who holds a speed (action `speed`) sets the desk
  cycle() {
    if (this.cruise !== null) {
      const off = this.cruise - this.mission.onboard.onboard_speed();
      this.setDesk(Math.max(-100, Math.min(100, off * 25)));
    }
    this.mission.cycle();
  }

  // What the on-board and the DMI show now
  state() {
    const ob = this.mission.onboard, commands = ob.onboard_tiu_commands();
    const top = this.mission.dmi.dmi_window_top();
    const s = this.speeds ?? {};
    return {
      mode: MODES[ob.onboard_mode()] ?? 'none', level: LEVELS[ob.onboard_level()] ?? 'none',
      window: top < 0 ? 'none' : WINDOWS[top],
      ack: this.modeAck ?? 'none',
      speed: ob.onboard_speed(), position: ob.onboard_position(),
      permitted: s.permitted ?? null, target: s.target ?? null, release: s.release ?? null,
      distance: s.distance ?? null, intervention: s.intervention ?? null,
      monitoring: s.monitoring ?? 'none', status: s.status ?? 'none',
      brake: commands & 1 ? 'emergency' : commands & 2 ? 'service' : 'none',
      brakeSign: this.brakeSign,
      time: this.mission.cycles * CYCLE_MS / 1000,
    };
  }

  // Does a condition hold? The list of what does not (empty: it holds).
  // Keys: those of state() (a value, or [low, high] for a number), sound
  // (heard since the step began), text (on the DMI), picture (colours an
  // area shows: { B0: 'ORANGE' }), enabled and disabled (a button by the
  // colour of its label), dark (the DMI's screen is one colour)
  unmet(condition) {
    const s = this.state(), bad = [];
    for (const [key, want] of Object.entries(condition)) {
      if (key === 'sound') {
        if (!this.sounds.includes(want)) bad.push(`no sound ${want} (${this.sounds.join(', ') || 'none'})`);
      } else if (key === 'text') {
        const all = [...this.texts.values()];
        if (!all.some((t) => t.includes(want))) bad.push(`no text "${want}" (${all.join(' | ') || 'none'})`);
      } else if (key === 'picture') {
        for (const [area, colour] of Object.entries(want)) {
          if (!this.shows(area, colour)) bad.push(`${area} shows no ${colour}`);
        }
      } else if (key === 'enabled') {
        if (!this.shows(want, 'GREY')) bad.push(`${want} is not enabled`);
      } else if (key === 'disabled') {
        if (this.shows(want, 'GREY')) bad.push(`${want} is enabled`);
      } else if (key === 'dark') {
        const { pixels } = this.mission.render();
        if (pixels.every((c) => c === pixels[0]) !== want) bad.push(`the screen is ${want ? 'not ' : ''}dark`);
      } else if (!(key in s)) {
        throw new Error(`a condition on "${key}", which is not known`);
      } else if (Array.isArray(want) ? !within(s[key], want) : s[key] !== want) {
        bad.push(`${key} is ${s[key]}, not ${Array.isArray(want) ? want.join(' to ') : want}`);
      }
    }
    return bad;
  }

  shows(area, colour) {
    const index = PALETTE.findIndex((p) => p[0] === colour);
    if (index < 0) throw new Error(`no colour "${colour}"`);
    const [x, y, w, h] = placeOf(area);
    const { width, pixels } = this.mission.render();
    for (let j = y; j < y + h; j++) {
      if (pixels.subarray(j * width + x, j * width + x + w).includes(index)) return true;
    }
    return false;
  }

  * wait(seconds) {
    for (let i = 0; i < Math.round(seconds * 1000 / CYCLE_MS); i++) { yield; this.cycle(); }
  }

  * press(name, seconds = 0.2) {
    const [x, y, w, h] = placeOf(name);
    this.finger = { x: x + w / 2, y: y + h / 2, down: true };
    this.mission.touch(0, this.finger.x, this.finger.y);
    yield* this.wait(seconds);
    this.mission.touch(1, this.finger.x, this.finger.y);
    this.finger.down = false;
    yield* this.wait(0.2);
    this.finger = null;
  }

  * act(a) {
    this.faster = a.faster ?? 1;
    if ('cab' in a) this.setCab(a.cab);
    else if ('desk' in a) { this.cruise = null; this.setDesk(a.desk); }
    else if ('speed' in a) this.cruise = a.speed;
    else if ('touch' in a) yield* this.press(a.touch, a.seconds);
    else if ('type' in a) for (const c of a.type) yield* this.press(`key ${c === '0' ? 11 : c}`);
    else if ('wait' in a) yield* this.wait(a.wait);
    else if ('until' in a) {
      const end = this.mission.cycles + a.within * 1000 / CYCLE_MS;
      let bad;
      while ((bad = this.unmet(a.until)).length) {
        if (this.mission.cycles >= end) throw new Error(`after ${a.within} s ${bad.join(', ')}`);
        yield;
        this.cycle();
      }
    } else throw new Error(`an action that is not known: ${JSON.stringify(a)}`);
    this.faster = 1;
  }

  // The way to the scenario's start: every step of the scenario it comes
  // after, and its own `before`
  * prepare(def = this.def) {
    if (def.after) {
      const earlier = this.scenarios[def.after];
      yield* this.prepare(earlier);
      for (const step of earlier.steps) for (const a of step.do) yield* this.act(a);
    }
    for (const a of def.before ?? []) yield* this.act(a);
  }

  // The way to the start at once; what does not hold there
  arrive() {
    try {
      for (const _ of this.prepare()) { /* a cycle each */ }
    } catch (e) {
      return [`on the way to the start, ${e.message}`];
    }
    return this.unmet(this.def.starts);
  }

  // The train stands and nobody asks for power: time may go on while the
  // reader reads, without the train leaving the place the step brought it to
  stands() {
    return this.mission.onboard.onboard_speed() === 0 && this.desk !== 'auto'
      && this.desk <= 0 && this.cruise === null;
  }

  // Step k; its result is what does not hold at its end (empty: all does)
  * play(k) {
    const step = this.def.steps[k];
    this.sounds = [];
    try {
      for (const a of step.do) yield* this.act(a);
    } catch (e) {
      return [e.message];
    }
    return this.unmet(step.holds);
  }
}

// Without a page: to the scenario's start, then every step to its end, a
// pause of the reader between them where the train stands. Gives the
// steps' titles with what did not hold; stops at the first that fails.
export function playAll(player, pause = 0) {
  const start = player.arrive();
  const results = [{ title: 'the start', bad: start, state: player.state() }];
  if (start.length) return results;
  for (let k = 0; k < player.def.steps.length; k++) {
    const run = player.play(k);
    let r = run.next();
    while (!r.done) r = run.next();
    results.push({ title: player.def.steps[k].title, bad: r.value, state: player.state() });
    if (r.value.length) break;
    if (player.stands()) for (const _ of player.wait(pause)) { /* a cycle each */ }
  }
  return results;
}

// ---------------------------------------------------------------------------
// The demo on the page
// ---------------------------------------------------------------------------

const MODE_NAMES = {
  SB: 'Stand By', FS: 'Full Supervision', SR: 'Staff Responsible', OS: 'On Sight', SH: 'Shunting',
  LS: 'Limited Supervision', UN: 'Unfitted', TR: 'Trip', PT: 'Post Trip', RV: 'Reversing',
  NL: 'Non Leading', SL: 'Sleeping', SF: 'System Failure', IS: 'Isolation', AD: 'Automatic Driving',
  SM: 'Supervised Manoeuvre', NP: 'No Power', SN: 'National System',
};
const MONITORING_NAMES = { CSM: 'ceiling speed', TSM: 'target speed', RSM: 'release speed' };
const MARK = 'rgb(0, 200, 255)';     // a colour the DMI does not use
const SOUND_FILES = [null, 'S_info', 'S1_toofast', 'S2_warning'];
const SOUND_DIR = new URL('../../doc/SRS/ERA_ERTMS_015560_v400/sounds/', import.meta.url);

function button(bar, text, act) {
  const b = document.createElement('button');
  b.type = 'button';
  b.textContent = text;
  b.addEventListener('click', act);
  bar.append(b);
  return b;
}

// The DMI's sounds, off until the reader asks for them; the warning is
// played as long as it lasts, and not while time stands still
function loudspeaker() {
  let on = false, warning = null, lasting = false, still = false;
  const play = (id) => {
    const a = new Audio(new URL(`${SOUND_FILES[id]}.wav`, SOUND_DIR));
    a.play().catch(() => {});
    return a;
  };
  const settle = () => {
    if (on && lasting && !still) {
      if (!warning) { warning = play(3); warning.loop = true; }
    } else if (warning) { warning.pause(); warning = null; }
  };
  return {
    sound(id) {
      if (id === 3 || id === 4) { lasting = id === 3; settle(); } else if (on && SOUND_FILES[id]) play(id);
    },
    toggle() { on = !on; settle(); return on; },
    hold(h) { if (h !== still) { still = h; settle(); } },
    silence() { lasting = false; settle(); },
  };
}

export async function load(name) {
  const scenarios = {};
  for (let n = name; n; n = scenarios[n].after) {
    scenarios[n] = (await import(`../scenarios/${n}.js`)).SCENARIO;
  }
  return scenarios;
}

export async function mount(el, modules, data) {
  const scenarios = await load(data.name);
  const utc = () => Math.floor(Date.now() / 1000) - 946684800;
  const player = new Player(modules, scenarios, data.name, { utc });
  const { def } = player;
  const speaker = loudspeaker();
  player.onSound = (id) => speaker.sound(id);

  // phase: 'prepare' (on the way to the start), 'rest' (a step ended, or
  // the start), 'step' (one runs), 'own' (the reader drives), 'broken'
  let phase, run, done, look, acc, rest, playOn = false;

  const row = document.createElement('div');
  row.className = 'demo-row';
  const side = document.createElement('div');
  side.className = 'demo-side scenario';
  const screenBox = document.createElement('div');
  screenBox.className = 'demo-screen';
  row.append(screenBox, side);
  el.append(row);

  const screen = makeScreen(screenBox, {
    onTouch(event, x, y) {
      if (phase === 'rest' && event === 0) takeOver();
      if (phase === 'own') player.mission.touch(event, x, y);
    },
    overlay(g) {
      if (phase === 'rest') {
        g.lineWidth = 3;
        g.font = 'bold 15px sans-serif';
        g.textAlign = 'center';
        look.forEach(({ at }, i) => {
          const [x, y, w, h] = placeOf(at);
          g.strokeStyle = MARK;
          g.strokeRect(x + 1.5, y + 1.5, w - 3, h - 3);
          g.fillStyle = MARK;
          g.fillRect(x + w - 19, y, 19, 19);
          g.fillStyle = 'black';
          g.fillText(String(i + 1), x + w - 9.5, y + 15);
        });
      } else if (phase === 'step' && player.finger) {
        g.beginPath();
        g.arc(player.finger.x, player.finger.y, 16, 0, 2 * Math.PI);
        g.fillStyle = player.finger.down ? 'rgba(0, 200, 255, 0.55)' : 'rgba(0, 200, 255, 0.2)';
        g.fill();
      }
    },
  });

  const controls = document.createElement('div');
  controls.className = 'demo-controls';
  const next = button(controls, '', () => {
    if (phase === 'rest' && done < def.steps.length) begin();
    else if (phase === 'step') { while (phase === 'step') advance(); }
  });
  next.className = 'primary';
  button(controls, 'From the start', () => restart());
  const auto = button(controls, 'Run on by itself', () => {
    playOn = !playOn;
    auto.setAttribute('aria-pressed', String(playOn));
    rest = 0;
  });
  auto.setAttribute('aria-pressed', 'false');
  const sound = button(controls, 'Sound', () => sound.setAttribute('aria-pressed', String(speaker.toggle())));
  sound.setAttribute('aria-pressed', 'false');

  const desk = document.createElement('div');
  desk.className = 'demo-controls';
  desk.append('Your desk:');
  for (const [text, demand] of [['Power', 60], ['Coast', 0], ['Brake', -60], ['Automatic driver', 'auto']]) {
    button(desk, text, () => player.setDesk(demand));
  }

  const caption = document.createElement('div');
  caption.className = 'scenario-caption';
  caption.setAttribute('aria-live', 'polite');
  const state = document.createElement('dl');
  state.className = 'scenario-state';
  side.append(controls, desk, caption, state);
  const plot = strip(side);

  function say(title, text, marks = []) {
    caption.textContent = '';
    const h = document.createElement('p');
    h.className = 'scenario-title';
    h.textContent = title;
    const p = document.createElement('p');
    p.textContent = text;
    caption.append(h, p);
    if (marks.length) {
      const ol = document.createElement('ol');
      for (const m of marks) {
        const li = document.createElement('li');
        li.textContent = m.says;
        ol.append(li);
      }
      caption.append(ol);
    }
  }

  function label() {
    next.disabled = phase === 'prepare' || phase === 'own' || phase === 'broken'
      || (phase === 'rest' && done === def.steps.length);
    next.textContent = phase === 'step' ? 'Skip to the end of this step'
      : phase === 'rest' && done < def.steps.length ? `Next: ${def.steps[done].title}`
        : phase === 'rest' ? 'The last step' : 'Next';
    desk.hidden = phase !== 'own';
  }

  const heading = (k) => `Step ${k + 1} of ${def.steps.length}: ${def.steps[k].title}`;

  function restart() {
    speaker.silence();
    player.reset();
    phase = 'prepare';
    run = player.prepare();
    done = 0;
    look = [];
    acc = 0;
    rest = 0;
    say(def.title, 'The train is on its way to where this story begins.');
    label();
  }

  function begin() {
    const step = def.steps[done];
    phase = 'step';
    run = player.play(done);
    acc = 0;
    say(heading(done), step.text);
    label();
  }

  function broken(where, bad) {
    phase = 'broken';
    say(where, `This did not end as written (${bad.join('; ')}). Start again from the start.`);
    label();
  }

  // one cycle of the step, or of the way to the start
  function advance() {
    const r = run.next();
    if (!r.done) return;
    rest = 0;
    if (phase === 'prepare') {
      phase = 'rest';
      say(def.title, def.intro);
    } else if (r.value.length) {
      broken(heading(done), r.value);
      return;
    } else {
      phase = 'rest';
      look = def.steps[done].look;
      say(heading(done), def.steps[done].text, look);
      done++;
    }
    label();
  }

  function takeOver() {
    phase = 'own';
    player.finger = null;
    player.cruise = null;
    if (player.desk !== 'auto') player.setDesk(Math.round(player.desk));
    say('The train is yours', 'You touched the screen: from here on you drive. Time runs on, the '
      + 'desk is below, and the screen takes your touches. "From the start" brings the steps back.');
    label();
  }

  function show() {
    const s = player.state(), kmh = (v) => `${v} km/h`;
    const target = s.monitoring === 'TSM' || s.monitoring === 'RSM';
    const rows = [
      ['Mode', MODE_NAMES[s.mode] ?? '-'], ['Level', /^L\d/.test(s.level) ? s.level.slice(1) : s.level === 'NTC' ? 'NTC' : '-'],
      ['Speed', kmh(s.speed)], ['Permitted', s.permitted ? kmh(s.permitted) : '-'],
      ['Target', target ? `${kmh(s.target)} in ${s.distance} m` : '-'],
      ['Release speed', s.release ? kmh(s.release) : '-'],
      ['Monitoring', s.mode === 'SB' ? '-' : MONITORING_NAMES[s.monitoring] ?? '-'],
      ['Status', s.mode === 'SB' ? '-' : s.status], ['Brake command', s.brake],
      ['Desk', player.cab === 'none' ? 'closed' : player.desk === 'auto' ? 'automatic driver'
        : player.desk > 0 ? `power ${Math.round(player.desk)} %`
          : player.desk < 0 ? `brake ${Math.round(-player.desk)} %` : 'no power, no brake'],
    ];
    if (state.childElementCount !== rows.length) {
      state.textContent = '';
      for (const [name] of rows) {
        const div = document.createElement('div'), dt = document.createElement('dt');
        dt.textContent = name;
        div.append(dt, document.createElement('dd'));
        state.append(div);
      }
    }
    rows.forEach(([, value], i) => {
      const dd = state.children[i].lastChild;
      if (dd.textContent !== value) dd.textContent = value;
    });
  }

  const legend = document.createElement('figcaption');
  legend.textContent = 'The DMI and the on-board run in this page, on the test bench\'s line. The strip: the '
    + 'train\'s speed (white), the permitted speed (orange) and the target speed (yellow, dashed).';
  el.append(legend);
  restart();

  return {
    frame(dt) {
      if (phase === 'prepare') {
        // the way to the start as fast as the machine goes, a slice a frame
        const end = performance.now() + 30;
        while (phase === 'prepare' && performance.now() < end) advance();
      } else {
        const live = phase === 'step' || phase === 'own' || (phase === 'rest' && player.stands());
        speaker.hold(!live);
        acc = live ? acc + dt * (phase === 'step' ? player.faster : 1) : 0;
        for (let n = 0; acc >= CYCLE_MS && n < 40; n++) {
          acc -= CYCLE_MS;
          if (phase === 'step') advance();
          else player.cycle();
        }
        if (phase === 'rest' && playOn && done < def.steps.length) {
          rest += dt;
          if (rest > 2500 + 45 * caption.textContent.length) begin();
        }
      }
      screen.draw(player.mission.render());
      show();
      plot(player.mission.samples);
    },
    fail(e) { speaker.silence(); note(el, `The demo stopped: ${e.message}`); },
  };
}
