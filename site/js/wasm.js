// The WebAssembly modules of the browser bench (test/wasm/: dmi.wasm,
// evc.wasm, onboard.wasm) as the site's demos use them, in a browser and
// under node alike: a module is compiled once and instantiated once per
// demo (each demo has its own memory); the byte moves are those of the
// bench page (test/wasm/index.html) and of test/wasm/smoke.js. Nothing
// here touches the document.

export const HEADER_LENGTH = 5;   // DMI_Protocol: type u8, length u32

// One instance of a compiled module, with the two imports of the GNAT
// runtime the modules need; a raise inside the module records its text
// and the module traps (the caller catches the trap)
export function instantiate(module, name) {
  const holder = { exports: null, exception: null };
  const env = {
    __gnat_grow: (pages) => holder.exports.memory.grow(pages),
    __gnat_put_exception: (addr, size, line) => {
      const bytes = new Uint8Array(holder.exports.memory.buffer, addr, size);
      let text = '';
      for (const b of bytes) text += String.fromCharCode(b);
      holder.exception = `${name}: ${text}${line ? ':' + line : ''}`;
    },
  };
  const instance = new WebAssembly.Instance(module, { env });
  holder.exports = instance.exports;
  instance.exports.__gnat_initialize(0);
  instance.exports.adainit();
  return instance.exports;
}

// Copy bytes into the module's receive buffer, at most its capacity at a
// time, and let the module consume them (prefix: dmi, evc or onboard)
export function receive(ex, prefix, bytes) {
  const cap = ex[prefix + '_rx_capacity']();
  const base = ex[prefix + '_rx_buffer']();
  for (let off = 0; off < bytes.length; off += cap) {
    const n = Math.min(cap, bytes.length - off);
    new Uint8Array(ex.memory.buffer, base, n).set(bytes.subarray(off, off + n));
    ex[prefix + '_receive'](n);
  }
}

// The module's pending outbound frames, copied out of its memory
export function transmit(ex, prefix) {
  const n = ex[prefix + '_transmit']();
  return new Uint8Array(ex.memory.buffer, ex[prefix + '_tx_buffer'](), n).slice();
}

// A run of whole protocol frames split into frames (a partial one at the
// end is left out)
export function splitFrames(bytes) {
  const frames = [];
  let off = 0;
  while (bytes.length - off >= HEADER_LENGTH) {
    const dv = new DataView(bytes.buffer, bytes.byteOffset + off);
    const total = HEADER_LENGTH + dv.getUint32(1, true);
    if (bytes.length - off < total) break;
    frames.push(bytes.subarray(off, off + total));
    off += total;
  }
  return frames;
}

// A protocol frame of the given type around the payload bytes
export function frame(type, payload) {
  const buf = new Uint8Array(HEADER_LENGTH + payload.length);
  const dv = new DataView(buf.buffer);
  dv.setUint8(0, type);
  dv.setUint32(1, payload.length, true);
  buf.set(payload, HEADER_LENGTH);
  return buf;
}

// MSG_POINTER (16#50#): a touch of the screen, event 0 down, 1 up, 2 move
export function pointerFrame(event, x, y) {
  const p = new Uint8Array(5);
  const dv = new DataView(p.buffer);
  dv.setUint8(0, event);
  dv.setUint16(1, x, true);
  dv.setUint16(3, y, true);
  return frame(0x50, p);
}

// The DMI's frame buffer in place: one colour index per pixel, row major
export function framePixels(dmi) {
  const w = dmi.dmi_frame_width(), h = dmi.dmi_frame_height();
  return { width: w, height: h,
           pixels: new Uint8Array(dmi.memory.buffer, dmi.dmi_frame(), w * h) };
}
