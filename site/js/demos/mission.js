// Demo "mission": the DMI (dmi.wasm) and the ETCS on-board of evc/ in the
// bench's environment (onboard.wasm) on the bench's line, the automatic
// driver at the desk. The driver's start of mission in level 1 is the one
// of test/wasm/onboard_smoke.js and evc_test's Scenario_Bench_Onboard (the
// frames of Sim_Onboard_Env.SoM_Frame, one a cycle), and a brake release
// the on-board asks for is acknowledged at once; the DMI's own frames go
// to the on-board as on the bench page. Beside the DMI a strip plots the
// train's speed and the permitted speed of the on-board's speed state
// (MSG_SPEED_STATE) against time.
import * as W from '../wasm.js';
import { makeScreen, note } from '../screen.js';
import { PALETTE } from '../generated/display.js';

export const CYCLE_MS = 100;           // the on-board's cycle on the bench
const DMI_TICK_MS = 50;
const MSG_TRACK_LAYOUT = 0x08;         // the page's frames, not the DMI's
const MSG_SIM_STATE = 0x09;
const MSG_SPEED_STATE = 0x01;
const MSG_DARK_SCREEN = 0x13;
const TO_ONBOARD = new Set([0x40, 0x41, 0x42, 0x43, 0x61]);

// MSG_DRIVER_ACTION 2 (acknowledgement) of kind 5 (the brake release)
export const ACK = new Uint8Array([0x40, 5, 0, 0, 0, 2, 5, 0, 0, 0]);
// The start of mission: driver ID "1234", level 1, the train data, the
// train running number "5678", Start, the acknowledgement of SR
export const SOM = [
  [0x41, 6, 0, 0, 0, 0, 4, 0x31, 0x32, 0x33, 0x34],
  [0x40, 3, 0, 0, 0, 11, 4, 0],
  [0x41, 13, 0, 0, 0, 2, 200, 0, 135, 0, 160, 0, 2, 4, 0, 0, 0, 1],
  [0x41, 6, 0, 0, 0, 1, 4, 0x35, 0x36, 0x37, 0x38],
  [0x40, 3, 0, 0, 0, 5, 0, 0],
  [0x40, 5, 0, 0, 0, 2, 1, 0, 0, 0],
].map((f) => new Uint8Array(f));

export class Mission {
  // options: preset 'default' or 'features' (EVC_Track.Preset_T), utc a
  // function giving the UTC seconds since 2000 for the on-board's clock
  // (none: the reset's fixed reference, as the goldens)
  constructor(modules, options = {}) {
    this.dmi = W.instantiate(modules.dmi, 'dmi.wasm');
    this.onboard = W.instantiate(modules.onboard, 'onboard.wasm');
    this.preset = options.preset === 'features' ? 1 : 0;
    this.utc = options.utc ?? null;
    // scripted: false (the demo "scenario"): no start of mission and no
    // acknowledgement of its own, the driver does both on the DMI
    this.scripted = options.scripted ?? true;
    // while the cab is closed the on-board's host sends its DMI the dark
    // screen after every cycle in place of the picture (MSG_DARK_SCREEN of
    // common/dmi_protocol.ads): here the page is that host
    this.cabClosed = false;
    this.listeners = [];
    this.reset();
  }

  reset() {
    this.dmi.dmi_initialise();
    this.onboard.onboard_set_track_preset(this.preset);
    this.onboard.onboard_reset();
    if (this.utc) this.onboard.onboard_set_utc(this.utc());
    this.onboard.onboard_set_desk(0, 1);
    this.cycles = 0;
    this.samples = [];
    this.speedState = null;
  }

  // a listener (direction 'to-dmi' or 'to-onboard', frame, cycle) sees
  // every frame on the wire between the two
  onFrame(fn) { this.listeners.push(fn); }

  emit(direction, f) {
    for (const fn of this.listeners) fn(direction, f, this.cycles);
  }

  // One cycle of the on-board (100 ms) and two ticks of the DMI
  cycle() {
    const ob = this.onboard;
    ob.onboard_step(CYCLE_MS);
    for (const f of W.splitFrames(W.transmit(ob, 'onboard'))) {
      if (f[0] === MSG_TRACK_LAYOUT || f[0] === MSG_SIM_STATE) continue;
      if (f[0] === MSG_SPEED_STATE && f.length >= W.HEADER_LENGTH + 4) {
        const dv = new DataView(f.buffer, f.byteOffset + W.HEADER_LENGTH);
        this.speedState = { vTrain: dv.getUint16(0, true), vPerm: dv.getUint16(2, true),
                            vTarget: dv.getUint16(4, true),
                            status: f.length >= W.HEADER_LENGTH + 20 ? dv.getUint8(19) : 0 };
      }
      if (this.cabClosed) continue;
      this.emit('to-dmi', f);
      W.receive(this.dmi, 'dmi', f);
    }
    if (this.cabClosed) W.receive(this.dmi, 'dmi', W.frame(MSG_DARK_SCREEN, new Uint8Array(0)));
    if (this.scripted && ob.onboard_ack_requested()) this.toOnboard(ACK);
    if (this.scripted && this.cycles < SOM.length) this.toOnboard(SOM[this.cycles]);
    for (let k = 0; k < CYCLE_MS / DMI_TICK_MS; k++) {
      this.dmi.dmi_tick(DMI_TICK_MS);
      for (const f of W.splitFrames(W.transmit(this.dmi, 'dmi'))) {
        if (TO_ONBOARD.has(f[0])) this.toOnboard(f);
      }
    }
    this.cycles++;
    const s = this.speedState;
    this.samples.push({ t: this.cycles * CYCLE_MS / 1000, speed: ob.onboard_speed(),
                        vTrain: s ? s.vTrain : null, vPerm: s ? s.vPerm : null,
                        vTarget: s ? s.vTarget : null, status: s ? s.status : 0,
                        mode: ob.onboard_mode() });
  }

  toOnboard(f) {
    this.emit('to-onboard', f);
    W.receive(this.onboard, 'onboard', f);
  }

  touch(event, x, y) {
    W.receive(this.dmi, 'dmi', W.pointerFrame(event, x, y));
  }

  render() {
    this.dmi.dmi_render();
    return W.framePixels(this.dmi);
  }
}

// The run's controls: pause and run, one cycle, the pace (cycles of the
// on-board per 100 ms of the reader's time)
export function controls(el, state, onStep, onReset) {
  const bar = document.createElement('div');
  bar.className = 'demo-controls';
  const run = document.createElement('button');
  run.type = 'button';
  run.textContent = 'Pause';
  run.addEventListener('click', () => {
    state.running = !state.running;
    run.textContent = state.running ? 'Pause' : 'Run';
  });
  const step = document.createElement('button');
  step.type = 'button';
  step.textContent = 'Step one cycle';
  step.addEventListener('click', onStep);
  const pace = document.createElement('select');
  pace.setAttribute('aria-label', 'Pace');
  for (const k of [1, 2, 5, 10]) {
    const o = document.createElement('option');
    o.value = String(k);
    o.textContent = k === 1 ? 'real time' : `${k} times faster`;
    pace.append(o);
  }
  pace.addEventListener('input', () => { state.pace = parseInt(pace.value, 10); });
  const again = document.createElement('button');
  again.type = 'button';
  again.textContent = 'Start again';
  again.addEventListener('click', onReset);
  bar.append(run, step, pace, again);
  el.append(bar);
}

const rgb = (name) => {
  const c = PALETTE.find((p) => p[0] === name);
  return `rgb(${c[1]}, ${c[2]}, ${c[3]})`;
};

// The strip: the last WINDOW_S seconds of the train's speed (white) and
// the permitted speed (orange) of the speed state, the target speed
// (yellow, dashed)
const WINDOW_S = 120;
export function strip(el) {
  const canvas = document.createElement('canvas');
  canvas.className = 'strip';
  canvas.width = 640;
  canvas.height = 160;
  canvas.setAttribute('role', 'img');
  canvas.setAttribute('aria-label', 'The train\'s speed and the permitted speed against time');
  el.append(canvas);
  const g = canvas.getContext('2d');
  return (samples) => {
    const w = canvas.width, h = canvas.height, left = 40, bottom = 18;
    g.fillStyle = rgb('DARK_BLUE');
    g.fillRect(0, 0, w, h);
    const last = samples.length ? samples[samples.length - 1].t : 0;
    const t0 = Math.max(0, last - WINDOW_S);
    let vmax = 40;
    for (const s of samples) if (s.t >= t0) vmax = Math.max(vmax, s.vPerm ?? 0, s.vTrain ?? 0);
    vmax = Math.ceil(vmax / 40) * 40;
    const x = (t) => left + (t - t0) / WINDOW_S * (w - left - 8);
    const y = (v) => h - bottom - v / vmax * (h - bottom - 8);
    g.strokeStyle = rgb('DARK_GREY');
    g.fillStyle = rgb('GREY');
    g.font = '11px sans-serif';
    g.lineWidth = 1;
    for (let v = 0; v <= vmax; v += vmax / 4) {
      g.beginPath(); g.moveTo(left, y(v) + 0.5); g.lineTo(w - 8, y(v) + 0.5); g.stroke();
      g.fillText(`${v}`, 4, y(v) + 4);
    }
    g.fillText(`km/h, the last ${WINDOW_S} s; t = ${last.toFixed(1)} s`, left + 4, h - 4);
    const line = (key, colour, dash) => {
      g.strokeStyle = colour;
      g.setLineDash(dash);
      g.lineWidth = 2;
      g.beginPath();
      let pen = false;
      for (const s of samples) {
        if (s.t < t0 || s[key] === null) { pen = false; continue; }
        if (pen) g.lineTo(x(s.t), y(s[key])); else g.moveTo(x(s.t), y(s[key]));
        pen = true;
      }
      g.stroke();
      g.setLineDash([]);
    };
    line('vTarget', rgb('YELLOW'), [4, 4]);
    line('vPerm', rgb('ORANGE'), []);
    line('vTrain', rgb('WHITE'), []);
  };
}

export function mount(el, modules, data) {
  const utc = () => Math.floor(Date.now() / 1000) - 946684800;
  const mission = new Mission(modules, { preset: data.preset, utc });
  const state = { running: true, pace: 1, acc: 0 };
  const row = document.createElement('div');
  row.className = 'demo-row';
  el.append(row);
  const screen = makeScreen(row, { onTouch: (e, x, y) => mission.touch(e, x, y),
                                   small: data.size === 'small' });
  // the strip and the controls beside the picture where the box is wide
  // enough, under it where it is not (.demo-side)
  const side = document.createElement('div');
  side.className = 'demo-side';
  row.append(side);
  const plot = strip(side);
  const redraw = () => { screen.draw(mission.render()); plot(mission.samples); };
  controls(side, state, () => { mission.cycle(); redraw(); }, () => { mission.reset(); redraw(); });
  const legend = document.createElement('figcaption');
  legend.textContent = 'The DMI and the on-board on the bench\'s line ('
    + (data.preset === 'features' ? 'the features track' : 'the default mission')
    + '), the automatic driver at the desk. The strip: the train\'s speed (white), the'
    + ' permitted speed (orange) and the target speed (yellow, dashed) of the on-board\'s'
    + ' speed state.';
  el.append(legend);
  return {
    frame(dt) {
      if (state.running) {
        state.acc += dt * state.pace;
        let n = 0;
        while (state.acc >= CYCLE_MS && n < 50) { state.acc -= CYCLE_MS; mission.cycle(); n++; }
        if (n === 50) state.acc = 0;
      }
      redraw();
    },
    fail(e) { note(el, `The demo stopped: ${e.message}`); },
  };
}
