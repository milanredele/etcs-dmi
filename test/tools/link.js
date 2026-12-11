// The frame of the link between the on-board and a DMI, for the tools
// written in JavaScript (the hub): the same layout and rules as
// common/dmi_link_frame.ads and common/dmi_link_end.ads, which are the
// reference. Before stuffing a link frame is dmi u8, epoch u32 LE (the
// source's start), sequence u16 LE (from 0 in the epoch), time u32 LE
// (the source's milliseconds, or the follower's echo of them), the
// protocol frame unchanged, CRC-32 (IEEE 802.3) u32 LE over all before
// it; on the wire it is COBS-encoded and ended by a 0. Two roles: the
// source (the on-board's end) gives the epoch, the follower (a DMI's
// end) takes it: source() and follower().

const HEAD = 11;

// the epoch of a sender that starts now: tenths of a second since
// 2020-01-01 on the circle of u32 (as Link_Stream.Epoch_Now)
function epochNow() {
	return Math.floor((Date.now() - Date.UTC(2020, 0, 1)) / 100) >>> 0;
}

// a follower's frames before it has an epoch (its start request)
const NO_EPOCH = 0;
// the protocol frame a follower sends before it has an epoch: its
// request for the whole picture (DMI_Protocol.MSG_DMI_HELLO)
const REQUEST = 0x43;

// the source's next epoch, 0 skipped
function nextEpoch(e) {
	return e === 0xFFFFFFFF ? 1 : (e + 1) >>> 0;
}

// a is newer than b on the circle of epochs
function newerEpoch(a, b) {
	const d = (a - b) >>> 0;
	return d >= 1 && d <= 0x7FFFFFFF;
}

function put32(raw, at, v) {
	raw[at] = v & 0xFF; raw[at + 1] = (v >>> 8) & 0xFF;
	raw[at + 2] = (v >>> 16) & 0xFF; raw[at + 3] = v >>> 24;
}

function get32(bytes, at) {
	return (bytes[at] | (bytes[at + 1] << 8) | (bytes[at + 2] << 16) | (bytes[at + 3] << 24)) >>> 0;
}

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

// a sender for a DMI in an epoch (epochNow() when not given):
// encode(frame) gives the bytes of one link frame; time is written into it
function sender(dmi, epoch) {
	const s = {
		dmi, epoch: epoch === undefined ? epochNow() : epoch >>> 0, next: 0, time: 0,
		encode(frame) {
			const raw = new Uint8Array(frame.length + HEAD + 4);
			raw[0] = s.dmi; put32(raw, 1, s.epoch);
			raw[5] = s.next & 0xFF; raw[6] = s.next >> 8;
			put32(raw, 7, s.time >>> 0);
			raw.set(frame, HEAD);
			put32(raw, frame.length + HEAD, crc32(raw.subarray(0, frame.length + HEAD)));
			s.next = (s.next + 1) & 0xFFFF;
			return cobsEncode(raw);
		},
	};
	return s;
}

// a receiver of a byte stream: onFrame(frame, dmi, lost, restart,
// sentMs, start) for every frame taken; dmi null takes the frames of any
// DMI. A follower's receiver (the default) takes a newer epoch as the
// sender's restart; a source's takes its own epoch only (setEpoch), and
// a frame of epoch 0 as a follower's start request: taken, its epoch
// stepped, its sequence new (start)
function receiver(dmi, onFrame, role) {
	const isSource = role === 'source';
	const counts = { accepted: 0, corrupted: 0, malformed: 0, foreign: 0, stale: 0, lost: 0, restarts: 0 };
	let remaining = 0, zeroDue = false, inFrame = false, raw = [];
	let known = false, epoch = 0, synced = false, last = 0;
	function complete() {
		if (remaining !== 0 || raw.length < HEAD + 9) { counts.corrupted++; return; }
		const bytes = Uint8Array.from(raw);
		const n = bytes.length;
		if (crc32(bytes.subarray(0, n - 4)) !== get32(bytes, n - 4)) { counts.corrupted++; return; }
		if (get32(bytes, HEAD + 1) !== n - HEAD - 9) { counts.malformed++; return; }
		if (dmi !== null && bytes[0] !== dmi) { counts.foreign++; return; }
		const e = get32(bytes, 1), seq = bytes[5] | (bytes[6] << 8);
		let lost = 0, restart = false, start = false;
		if (isSource && e === NO_EPOCH) {
			// a follower's start request: a new epoch, its sequence new
			start = true; restart = true; counts.restarts++;
			epoch = nextEpoch(epoch); synced = false; last = 0;
		} else if (isSource && (!known || e !== epoch)) {
			counts.stale++; return;
		} else if (!isSource && (!known || newerEpoch(e, epoch))) {
			restart = known;
			if (known) { counts.restarts++; lost = seq <= 32767 ? seq : 0; }
		} else if (e !== epoch) {
			counts.stale++; return;
		} else if (synced) {
			const step = (seq - last) & 0xFFFF;
			if (step === 0 || step > 32767) { counts.stale++; return; }
			lost = step - 1;
		}
		if (!start) {
			counts.lost += lost;
			known = true; epoch = e; synced = true; last = seq;
		}
		counts.accepted++;
		onFrame(Buffer.from(bytes.subarray(HEAD, n - 4)), bytes[0], lost, restart, get32(bytes, 7), start);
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
		// the frame being received and the sequence forgotten, not the epoch
		reset() { raw = []; remaining = 0; zeroDue = false; inFrame = false; synced = false; last = 0; },
		// a source's epoch: its sequence new
		setEpoch(e) { epoch = e === NO_EPOCH ? 1 : e >>> 0; known = true; synced = false; last = 0; },
		get epoch() { return epoch; },
		get known() { return known; },
	};
}

// the source's end (the on-board's): it sends in its epoch (epochNow()
// when not given) with its time (the time property); it steps its epoch
// at a follower's start request (onFrame told start and restart) and at
// step(), its sequences new both ways
function source(dmi, epoch, onFrame) {
	const s = sender(dmi === null ? 1 : dmi, epoch === undefined ? epochNow() : (epoch >>> 0) || 1);
	const r = receiver(dmi, (frame, d, lost, restart, sentMs, start) => {
		if (start) { s.epoch = r.epoch; s.next = 0; }
		onFrame(frame, d, lost, restart, sentMs, start);
	}, 'source');
	r.setEpoch(s.epoch);
	return {
		counts: r.counts,
		feed: r.feed,
		reset: r.reset,
		send(frame) { return s.encode(frame); },
		step() { r.setEpoch(nextEpoch(r.epoch)); s.epoch = r.epoch; s.next = 0; },
		set time(ms) { s.time = ms >>> 0; },
		set dmi(d) { s.dmi = d; },
		get epoch() { return s.epoch; },
	};
}

// a follower's end (a DMI's): no epoch and no clock of its own. It sends
// its start request (REQUEST in epoch 0) once it has taken a frame and
// nothing else before it has an epoch (send gives null); it adopts the
// first epoch newer than the one it had taken at its first request, then
// any newer one, from sequence 0; the frames it takes are handed on
// whether it has an epoch or not; its frames carry the time of the
// newest frame taken (an echo)
function follower(dmi, onFrame) {
	const s = sender(dmi === null ? 1 : dmi, NO_EPOCH);
	let adopted = false, asked = false, floor = 0;
	const r = receiver(dmi, (frame, d, lost, restart, sentMs) => {
		s.time = sentMs;
		if (adopted ? r.epoch !== s.epoch : asked && newerEpoch(r.epoch, floor)) {
			adopted = true; s.epoch = r.epoch; s.next = 0;
		}
		onFrame(frame, d, lost, restart, sentMs, false);
	}, 'follower');
	return {
		counts: r.counts,
		feed: r.feed,
		reset: r.reset,
		send(frame) {
			if (!adopted) {
				if (!r.known || frame[0] !== REQUEST) return null;
				if (!asked) { asked = true; floor = r.epoch; }
			}
			return s.encode(frame);
		},
		// started again in the same memory: no epoch until its next request
		restart() { adopted = false; asked = false; s.epoch = NO_EPOCH; s.next = 0; },
		set dmi(d) { s.dmi = d; },
		get hasEpoch() { return adopted; },
	};
}

module.exports = { crc32, cobsEncode, sender, receiver, source, follower, epochNow, newerEpoch, nextEpoch, NO_EPOCH, REQUEST };
