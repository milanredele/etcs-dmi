// The DMI's screen on a page: a canvas of the DMI's resolution showing its
// frame buffer through its palette (generated/display.js), shown at a whole
// or half multiple of its size that fits the column (the DMI's pixels stay
// sharp), the reader's pointer turned into the DMI's touches.
import { WIDTH, HEIGHT, PALETTE } from './generated/display.js';

const LUT = new Uint32Array(256).fill(0xFFFF00FF);   // magenta: an unknown index
PALETTE.forEach(([, r, g, b], i) => { LUT[i] = (255 << 24) | (b << 16) | (g << 8) | r; });

const SCALES = [2, 1.5, 1, 0.5];

// options: onTouch(event, x, y) with event 0 down, 1 up, 2 move;
// onHover(x, y); overlay(context) drawn over each frame; small: at most
// the DMI's own size
export function makeScreen(container, options = {}) {
  const canvas = document.createElement('canvas');
  canvas.width = WIDTH;
  canvas.height = HEIGHT;
  canvas.className = 'dmi-screen';
  canvas.setAttribute('role', 'img');
  canvas.setAttribute('aria-label', 'The DMI\'s screen');
  container.append(canvas);
  const g = canvas.getContext('2d');
  const image = g.createImageData(WIDTH, HEIGHT);
  const pix = new Uint32Array(image.data.buffer);
  let scale = 1;

  function fit() {
    const room = container.clientWidth || WIDTH;
    const ceiling = options.small ? 1 : 2;
    scale = SCALES.find((s) => s <= ceiling && WIDTH * s <= room) ?? 0.5;
    canvas.style.width = `${WIDTH * scale}px`;
    canvas.style.height = `${HEIGHT * scale}px`;
  }
  fit();
  if (typeof ResizeObserver !== 'undefined') new ResizeObserver(fit).observe(container);

  const at = (e) => {
    const r = canvas.getBoundingClientRect();
    const x = Math.round((e.clientX - r.left) / scale), y = Math.round((e.clientY - r.top) / scale);
    return [Math.max(0, Math.min(WIDTH - 1, x)), Math.max(0, Math.min(HEIGHT - 1, y))];
  };
  if (options.onTouch) {
    canvas.addEventListener('pointerdown', (e) => {
      canvas.setPointerCapture(e.pointerId);
      options.onTouch(0, ...at(e));
    });
    canvas.addEventListener('pointerup', (e) => options.onTouch(1, ...at(e)));
    canvas.addEventListener('pointermove', (e) => {
      if (e.buttons) options.onTouch(2, ...at(e));
    });
  }
  if (options.onHover) canvas.addEventListener('pointermove', (e) => options.onHover(...at(e)));

  return {
    canvas,
    draw({ width, height, pixels }) {
      const n = Math.min(width * height, pix.length);
      for (let i = 0; i < n; i++) pix[i] = LUT[pixels[i]];
      g.putImageData(image, 0, 0);
      if (options.overlay) options.overlay(g);
    },
  };
}

// A line in place of a demo that cannot start or stopped
export function note(el, text) {
  el.textContent = '';
  const p = document.createElement('p');
  p.className = 'demo-note demo-failed';
  p.textContent = text;
  el.append(p);
}
