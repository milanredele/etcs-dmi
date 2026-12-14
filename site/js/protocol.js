// A protocol frame (common/dmi_protocol.ads: type u8, length u32, the
// payload) decoded to its message's name and the fields the table of
// generated/protocol.js names; what the table does not name stays bytes.
import { MESSAGES } from './generated/protocol.js';
import { HEADER_LENGTH } from './wasm.js';

const SIZE = { u8: 1, i8: 1, u16: 2, i16: 2, u32: 4, i32: 4 };

export function decode(bytes) {
  const code = bytes[0];
  const msg = MESSAGES[code];
  const payload = bytes.subarray(HEADER_LENGTH);
  const dv = new DataView(payload.buffer, payload.byteOffset, payload.byteLength);
  const fields = [];
  let off = 0;
  if (msg) {
    for (const [name, type] of msg.fields) {
      const n = SIZE[type];
      if (off + n > payload.length) break;
      const signed = type[0] === 'i';
      const value = n === 1 ? (signed ? dv.getInt8(off) : dv.getUint8(off))
        : n === 2 ? (signed ? dv.getInt16(off, true) : dv.getUint16(off, true))
          : (signed ? dv.getInt32(off, true) : dv.getUint32(off, true));
      fields.push([name, value]);
      off += n;
    }
  }
  return {
    code,
    name: msg ? msg.name : null,
    direction: msg ? msg.direction : '',
    length: payload.length,
    fields,
    rest: payload.subarray(off),
  };
}

// The decoded frame as one line of text: the name, the fields, the bytes
// left (the first sixteen in hexadecimal)
export function describe(d) {
  const name = d.name ?? `unknown message 0x${d.code.toString(16).padStart(2, '0')}`;
  const fields = d.fields.map(([n, v]) => `${n}=${v}`).join(' ');
  let rest = '';
  if (d.rest.length) {
    const hex = Array.from(d.rest.subarray(0, 16), (b) => b.toString(16).padStart(2, '0')).join(' ');
    rest = ` +${d.rest.length} bytes [${hex}${d.rest.length > 16 ? ' ...' : ''}]`;
  }
  return `${name} (${d.length} bytes) ${fields}${rest}`.replace(/\s+$/, '');
}
