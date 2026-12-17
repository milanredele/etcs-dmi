// Demo "touch-map": the DMI's picture of a scenario of the demo
// "dmi-frame" with its areas A to G outlined and named (Display.Main_Layout
// of dmi/display.ads) and the sub-area under the pointer named
// (Display.Relative_Layout of dmi/display.adb), from the table generated
// out of those files.
import { AREAS, SUB_AREAS } from '../generated/display.js';
import { Scenario } from './dmi-frame.js';
import { makeScreen, note } from '../screen.js';

const MAIN = ['A', 'B', 'C', 'D', 'E', 'F', 'G'];

// The name of the smallest sub-area that holds a point, else of its area
export function areaAt(x, y) {
  let best = null;
  const inside = ([ax, ay, w, h]) => x >= ax && x < ax + w && y >= ay && y < ay + h;
  for (const [name, r] of Object.entries(SUB_AREAS)) {
    if (inside(r) && (!best || r[2] * r[3] < best[1][2] * best[1][3])) best = [name, r];
  }
  if (best) return best;
  for (const name of MAIN) if (inside(AREAS[name])) return [name, AREAS[name]];
  return null;
}

export function mount(el, modules, data) {
  const scenario = new Scenario(modules, data.scenario, { clock: () => new Date() });
  scenario.start();
  let hover = null;
  const label = document.createElement('p');
  label.className = 'demo-readout';
  label.setAttribute('aria-live', 'polite');
  label.textContent = 'Point at the screen to name an area.';
  const screen = makeScreen(el, {
    onTouch: (e, x, y) => scenario.touch(e, x, y),
    onHover: (x, y) => {
      hover = areaAt(x, y);
      label.textContent = hover
        ? `${hover[0]}: x ${hover[1][0]}, y ${hover[1][1]}, ${hover[1][2]} by ${hover[1][3]} pixels`
        : 'Outside the areas A to G.';
    },
    overlay: (g) => {
      g.lineWidth = 1;
      g.font = 'bold 14px sans-serif';
      for (const name of MAIN) {
        const [x, y, w, h] = AREAS[name];
        // each edge on a pixel row or column of its own: the left and the
        // top on the area's first, the right and the bottom on the first
        // after it (where the neighbour's own left or top edge is), so that
        // no outline covers the area's last column or row (G's clock
        // ends there)
        const right = x + w < g.canvas.width ? x + w + 0.5 : x + w - 0.5;
        const bottom = y + h < g.canvas.height ? y + h + 0.5 : y + h - 0.5;
        g.strokeStyle = 'rgba(234, 145, 0, 0.9)';
        g.strokeRect(x + 0.5, y + 0.5, right - x - 0.5, bottom - y - 0.5);
        g.fillStyle = 'rgba(234, 145, 0, 0.95)';
        // C's top-left corner holds the level's symbol (C8): its name at
        // the top-right, where the area is empty
        g.textAlign = name === 'C' ? 'right' : 'left';
        g.fillText(name, name === 'C' ? x + w - 4 : x + 4, y + 16);
      }
      if (hover) {
        const [x, y, w, h] = hover[1];
        g.fillStyle = 'rgba(223, 223, 0, 0.25)';
        g.fillRect(x, y, w, h);
      }
    },
  });
  const list = document.createElement('p');
  list.className = 'demo-legend';
  list.textContent = 'Areas: ' + MAIN.map((n) => `${n} (${AREAS[n][2]} by ${AREAS[n][3]} at ${AREAS[n][0]}, ${AREAS[n][1]})`).join(', ') + '.';
  el.append(label, list);
  return {
    frame(dt) {
      scenario.advance(dt);
      screen.draw(scenario.render());
    },
    fail(e) { note(el, `The demo stopped: ${e.message}`); },
  };
}
