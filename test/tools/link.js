// The frame of the link between the on-board and a DMI, for the tools
// written in JavaScript (the hub): the same layout and rules as
// common/dmi_link_frame.ads, which is the reference. Before stuffing a
// link frame is dmi u8, sequence u16 LE, the protocol frame unchanged,
// CRC-32 (IEEE 802.3) u32 LE over all before it; on the wire it is
// COBS-encoded and ended by a 0.

const TABLE = new Uint32Array(256);
for (let n = 0; n < 256; n++) {
	let c = n;
	for (let k = 0; k < 8; k++) c = c & 1 ? 0xEDB88320 ^ (c >>> 1) : c >>> 1;
	TABLE[n] = c >>> 0;
}

function crc32(bytes) {
	let r = 0xFFFFFFFF;
	for (let i = 0; i < bytes.length; i++) r = (r >>> 8) ^ TABLE[(r ^ bytes[i]) & 0xFF];
	return (~r) >>> 0;
}

function cobsEncode(raw) {
	const out = new Uint8Array(raw.length + Math.floor(raw.length / 254) + 2);
	let codeAt = 0, code = 1, at = 1;
	for (let i = 0; i < raw.length; i++) {
		if (raw[i] === 0) {
			out[codeAt] = code; codeAt = at++; code = 1;
		} else {
			out[at++] = raw[i]; code++;
			if (code === 255) { out[codeAt] = 255; codeAt = at++; code = 1; }
		}
	}
	out[codeAt] = code;
	out[at++] = 0;
	return out.subarray(0, at);
}

// a sender for a DMI: encode(frame) gives the bytes of one link frame
function sender(dmi) {
	const s = {
		dmi, next: 0,
		encode(frame) {
			const raw = new Uint8Array(frame.length + 7);
			raw[0] = s.dmi; raw[1] = s.next & 0xFF; raw[2] = s.next >> 8;
			raw.set(frame, 3);
			const c = crc32(raw.subarray(0, frame.length + 3));
			raw[frame.length + 3] = c & 0xFF; raw[frame.length + 4] = (c >>> 8) & 0xFF;
			raw[frame.length + 5] = (c >>> 16) & 0xFF; raw[frame.length + 6] = c >>> 24;
			s.next = s.next === 0xFFFF ? 1 : s.next + 1;
			return cobsEncode(raw);
		},
	};
	return s;
}

// a receiver of a byte stream: onFrame(frame, dmi, lost) for every frame
// taken; dmi null takes the frames of any DMI
function receiver(dmi, onFrame) {
	const counts = { accepted: 0, corrupted: 0, malformed: 0, foreign: 0, stale: 0, lost: 0 };
	let remaining = 0, zeroDue = false, inFrame = false, raw = [];
	let synced = false, last = 0;
	function complete() {
		if (remaining !== 0 || raw.length < 12) { counts.corrupted++; return; }
		const bytes = Uint8Array.from(raw);
		const n = bytes.length;
		const told = (bytes[n - 4] | (bytes[n - 3] << 8) | (bytes[n - 2] << 16) | (bytes[n - 1] << 24)) >>> 0;
		if (crc32(bytes.subarray(0, n - 4)) !== told) { counts.corrupted++; return; }
		const length = (bytes[4] | (bytes[5] << 8) | (bytes[6] << 16) | (bytes[7] << 24)) >>> 0;
		if (length !== n - 12) { counts.malformed++; return; }
		if (dmi !== null && bytes[0] !== dmi) { counts.foreign++; return; }
		const seq = bytes[1] | (bytes[2] << 8);
		let lost = 0;
		if (synced && seq === 0 && last === 0) { counts.stale++; return; }
		if (synced && seq !== 0) {
			let step = (seq - last) & 0xFFFF;
			if (seq < last) step -= 1;
			if (step === 0 || step > 32767) { counts.stale++; return; }
			lost = step - 1;
			counts.lost += lost;
		}
		synced = true; last = seq;
		counts.accepted++;
		onFrame(Buffer.from(bytes.subarray(3, n - 4)), bytes[0], lost);
	}
	return {
		counts,
		feed(data) {
			for (const b of data) {
				if (b === 0) {
					if (inFrame) complete();
					raw = []; remaining = 0; zeroDue = false; inFrame = false;
				} else {
					inFrame = true;
					if (remaining === 0) {
						if (zeroDue) raw.push(0);
						remaining = b - 1; zeroDue = b < 255;
					} else {
						raw.push(b); remaining--;
					}
				}
			}
		},
		reset() { raw = []; remaining = 0; zeroDue = false; inFrame = false; synced = false; last = 0; },
	};
}

module.exports = { crc32, cobsEncode, sender, receiver };
