// Demo "dmi-frame": the DMI's picture of a named situation, drawn by
// dmi.wasm, live: the DMI ticks, a touch on its screen acts. Each
// scenario's start is the state of a golden frame of the regression
// runners (test/golden/<golden>.sha256, the hash test/wasm/site_smoke.js
// checks), set up from the page's side through the modules' exports only.
import * as W from '../wasm.js';
import { makeScreen, note } from '../screen.js';

const DMI_TICK_MS = 50;
const CYCLE_MS = 100;

// MSG_MODE_LEVEL: FS (2), level 1 (4), no acknowledgement, no
// announcement; MSG_SPEED_STATE: 100 km/h, permitted 120, CSM, NoS (as
// test/wasm/smoke.js and dmi_test's Scenario_FS_CSM)
function fsMessages() {
  const ml = W.frame(0x02, new Uint8Array([2, 4, 0xFF, 0xFF, 0, 0, 0, 0xFF, 0xFF]));
  const ss = new Uint8Array(21);
  const dv = new DataView(ss.buffer);
  [100, 120, 0, 0, 135, 125].forEach((v, i) => dv.setUint16(2 * i, v, true));
  ss[17] = 1;   // dial_range 1: 180 km/h
  return [ml, W.frame(0x01, ss)];
}

// MSG_STATUS with the reader's time of day: the clock of area G13
function statusWithClock(date) {
  const p = new Uint8Array(23);
  const dv = new DataView(p.buffer);
  dv.setUint16(6, 0xFFFF, true);         // set_speed: none
  dv.setUint16(8, 0xFFFF, true);         // tti: none
  dv.setUint32(16, 0xFFFFFFFF, true);    // geo_pos: unknown
  p[20] = date.getHours(); p[21] = date.getMinutes(); p[22] = date.getSeconds();
  return W.frame(0x07, p);
}

export const SCENARIOS = {
  'fs-csm': {
    title: 'Full Supervision in level 1, ceiling speed monitoring: 100 km/h of 120',
    golden: 'fs_csm_nos',
    modules: ['dmi'],
    start(s) {
      s.dmi.dmi_initialise();
      for (const f of fsMessages()) W.receive(s.dmi, 'dmi', f);
      W.transmit(s.dmi, 'dmi');
      s.dmi.dmi_tick(DMI_TICK_MS);
    },
    // the on-board's side: the same state every cycle (the DMI's link
    // supervision needs its speed state), the clock every cycle
    cycle(s) {
      for (const f of fsMessages()) W.receive(s.dmi, 'dmi', f);
      if (s.clock) W.receive(s.dmi, 'dmi', statusWithClock(s.clock()));
    },
  },
  'start-up': {
    title: 'Start of mission with the simplified on-board EVC_Mock: the Driver ID window',
    golden: 'mission_sb',
    modules: ['dmi', 'evc'],
    start(s) {
      s.dmi.dmi_initialise();
      s.evc.evc_reset();
      for (let i = 0; i < 5; i++) {
        s.evc.evc_step(100);
        W.receive(s.dmi, 'dmi', W.transmit(s.evc, 'evc'));
        s.dmi.dmi_tick(100);
      }
    },
    cycle(s) {
      s.evc.evc_step(CYCLE_MS);
      W.receive(s.dmi, 'dmi', W.transmit(s.evc, 'evc'));
    },
    fromDmi(s, bytes) { W.receive(s.evc, 'evc', bytes); },
  },
  'no-mode': {
    title: 'A DMI that has not heard the on-board yet: no mode shown (and after a second, the failure picture)',
    golden: 'start_no_mode',
    modules: ['dmi'],
    start(s) {
      s.dmi.dmi_initialise();
      s.dmi.dmi_tick(DMI_TICK_MS);
    },
  },
  'link-lost': {
    title: 'The on-board silent for a second: the failure picture of a lost link',
    golden: 'evc_link_lost',
    modules: ['dmi'],
    start(s) {
      s.dmi.dmi_initialise();
      for (let i = 0; i < 20; i++) s.dmi.dmi_tick(DMI_TICK_MS);
    },
  },
  'failure': {
    title: 'The DMI failed (DMI_Core.Enter_Failure): its failure picture',
    golden: 'dmi_failure',
    modules: ['dmi'],
    start(s) {
      s.dmi.dmi_initialise();
      s.dmi.dmi_enter_failure();
    },
  },
};

// One scenario on its own instances of the modules: start() sets the
// golden's state, advance(ms) runs it on, touch() is the reader's finger
export class Scenario {
  constructor(modules, name, options = {}) {
    this.def = SCENARIOS[name];
    if (!this.def) throw new Error(`no scenario ${name}`);
    for (const m of this.def.modules) this[m] = W.instantiate(modules[m], `${m}.wasm`);
    this.clock = options.clock ?? null;
    this.acc = 0;
    this.cycleAcc = 0;
  }

  start() {
    this.def.start(this);
    this.acc = 0;
    this.cycleAcc = 0;
  }

  // the DMI's frames to the on-board's side, if the scenario has one
  route() {
    const out = W.transmit(this.dmi, 'dmi');
    if (this.def.fromDmi && out.length) this.def.fromDmi(this, out);
  }

  advance(ms) {
    this.cycleAcc += ms;
    this.acc += ms;
    while (this.cycleAcc >= CYCLE_MS) {
      this.cycleAcc -= CYCLE_MS;
      if (this.def.cycle) this.def.cycle(this);
    }
    while (this.acc >= DMI_TICK_MS) {
      this.acc -= DMI_TICK_MS;
      this.dmi.dmi_tick(DMI_TICK_MS);
      this.route();
    }
  }

  touch(event, x, y) {
    W.receive(this.dmi, 'dmi', W.pointerFrame(event, x, y));
  }

  render() {
    this.dmi.dmi_render();
    return W.framePixels(this.dmi);
  }
}

// The demo on the page: the DMI's screen, live while it is in view
export function mount(el, modules, data) {
  const scenario = new Scenario(modules, data.scenario, { clock: () => new Date() });
  scenario.start();
  const caption = document.createElement('figcaption');
  caption.textContent = scenario.def.title + '. Touch the screen to act.';
  const screen = makeScreen(el, { onTouch: (e, x, y) => scenario.touch(e, x, y) });
  const restart = document.createElement('button');
  restart.type = 'button';
  restart.textContent = 'Start again';
  restart.addEventListener('click', () => scenario.start());
  const bar = document.createElement('div');
  bar.className = 'demo-controls';
  bar.append(restart);
  el.append(bar, caption);
  return {
    frame(dt) {
      scenario.advance(dt);
      screen.draw(scenario.render());
    },
    fail(e) { note(el, `The demo stopped: ${e.message}`); },
  };
}
