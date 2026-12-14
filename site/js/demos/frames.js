// Demo "frames": the protocol frames on the wire between the DMI and the
// on-board while the mission of the demo "mission" runs, each decoded to
// its message and fields (protocol.js, from the table generated out of
// common/dmi_protocol.ads), the newest first. On the bench and in a train
// each frame travels in a frame of the link (common/dmi_link_frame.ads);
// here the two modules exchange the protocol frames directly.
import { decode, describe } from '../protocol.js';
import { Mission, CYCLE_MS, controls } from './mission.js';
import { makeScreen, note } from '../screen.js';

const ROWS = 200;

// The frames of a mission, decoded: the last ROWS as {cycle, direction,
// decoded}, and the count of every message by direction and name
export class FrameLog {
  constructor(mission) {
    this.entries = [];
    this.unknown = 0;
    this.total = 0;
    this.counts = new Map();
    mission.onFrame((direction, f, cycle) => {
      const d = decode(f);
      if (!d.name) this.unknown++;
      this.total++;
      const key = `${direction} ${d.name}`;
      this.counts.set(key, (this.counts.get(key) ?? 0) + 1);
      this.entries.push({ cycle, direction, decoded: d });
      if (this.entries.length > ROWS) this.entries.shift();
    });
  }
}

export function mount(el, modules, data) {
  const mission = new Mission(modules, { preset: data.preset,
                                         utc: () => Math.floor(Date.now() / 1000) - 946684800 });
  const log = new FrameLog(mission);
  const state = { running: true, pace: 1, acc: 0 };
  const row = document.createElement('div');
  row.className = 'demo-row';
  el.append(row);
  const screen = makeScreen(row, { onTouch: (e, x, y) => mission.touch(e, x, y), small: true });
  const filter = document.createElement('label');
  const box = document.createElement('input');
  box.type = 'checkbox';
  filter.append(box, ' only what changes (hide a frame equal to the last of its type)');
  const table = document.createElement('div');
  table.className = 'frames';
  table.setAttribute('role', 'log');
  table.tabIndex = 0;
  const redraw = () => {
    screen.draw(mission.render());
    const last = new Map();
    const rows = [];
    for (const e of log.entries) {
      const text = describe(e.decoded);
      const key = e.direction + e.decoded.code;
      const same = last.get(key) === text;
      last.set(key, text);
      if (box.checked && same) continue;
      rows.push(e.direction === 'to-dmi' ? ['on-board → DMI', e, text] : ['DMI → on-board', e, text]);
    }
    rows.reverse();
    table.textContent = '';
    for (const [dir, e, text] of rows.slice(0, 60)) {
      const line = document.createElement('div');
      line.className = e.direction;
      const t = document.createElement('span');
      t.textContent = `${(e.cycle * CYCLE_MS / 1000).toFixed(1)} s ${dir}`;
      const c = document.createElement('code');
      c.textContent = text;
      line.append(t, ' ', c);
      table.append(line);
    }
  };
  controls(el, state, () => { mission.cycle(); redraw(); },
           () => { mission.reset(); log.entries.length = 0; redraw(); });
  el.append(filter, table);
  const caption = document.createElement('figcaption');
  caption.textContent = 'The frames between the on-board and the DMI, the newest first, decoded'
    + ' after common/dmi_protocol.ads. Pause to read them.';
  el.append(caption);
  return {
    frame(dt) {
      if (state.running) {
        state.acc += dt * state.pace;
        let n = 0;
        while (state.acc >= CYCLE_MS && n < 50) { state.acc -= CYCLE_MS; mission.cycle(); n++; }
        if (n === 50) state.acc = 0;
        redraw();
      }
    },
    fail(e) { note(el, `The demo stopped: ${e.message}`); },
  };
}
