// The live demos of the site's pages: every <figure class="demo"> the
// generator (test/tools/site_docs.py) made of a demo line starts when it
// first scrolls into view and runs while it is in view. The bench's
// modules (test/wasm/*.wasm of the site) are fetched and compiled once a
// page; each demo instantiates its own. A demo that cannot start says so
// in one line.
import { note } from './screen.js';
import { DEMOS } from './generated/demos.js';

const ROOT = new URL('../', import.meta.url);    // js/demo.js: the site's root
const FILES = { dmi: 'test/wasm/dmi.wasm', evc: 'test/wasm/evc.wasm', onboard: 'test/wasm/onboard.wasm' };
const NEEDS = {
  'dmi-frame': (d) => (d.scenario === 'start-up' ? ['dmi', 'evc'] : ['dmi']),
  'touch-map': (d) => (d.scenario === 'start-up' ? ['dmi', 'evc'] : ['dmi']),
  'mission': () => ['dmi', 'onboard'],
  'frames': () => ['dmi', 'onboard'],
  'scenario': () => ['dmi', 'onboard'],
};

const compiled = {};
function compile(name) {
  if (!compiled[name]) {
    compiled[name] = fetch(new URL(FILES[name], ROOT))
      .then((r) => {
        if (!r.ok) throw new Error(`${FILES[name]}: HTTP ${r.status}`);
        return r.arrayBuffer();
      })
      .then((bytes) => WebAssembly.compile(bytes));
  }
  return compiled[name];
}

const running = new Map();   // element -> { demo, visible }

async function start(el) {
  const name = el.dataset.demo;
  if (!DEMOS[name]) { note(el, `This demo (${name}) is not known to this page's script.`); return; }
  if (typeof WebAssembly !== 'object') {
    note(el, 'This demo cannot start: the browser has no WebAssembly.');
    return;
  }
  try {
    const modules = {};
    for (const m of NEEDS[name](el.dataset)) modules[m] = await compile(m);
    const code = await import(`./demos/${name}.js`);
    el.textContent = '';
    el.classList.add('live');
    const demo = await code.mount(el, modules, el.dataset);
    running.set(el, { demo, visible: true });
  } catch (e) {
    note(el, `This demo cannot start: ${e.message}.`);
  }
}

let last = performance.now();
function loop(now) {
  const dt = Math.min(now - last, 200);
  last = now;
  for (const [el, r] of running) {
    if (!r.visible) continue;
    try {
      r.demo.frame(dt);
    } catch (e) {
      running.delete(el);
      r.demo.fail(e);
    }
  }
  requestAnimationFrame(loop);
}

const seen = new WeakSet();
const observer = new IntersectionObserver((entries) => {
  for (const e of entries) {
    const r = running.get(e.target);
    if (r) r.visible = e.isIntersecting;
    else if (e.isIntersecting && !seen.has(e.target)) {
      seen.add(e.target);
      start(e.target);
    }
  }
}, { rootMargin: '100px' });

for (const el of document.querySelectorAll('figure.demo')) observer.observe(el);
requestAnimationFrame(loop);
