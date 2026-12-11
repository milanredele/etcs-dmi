// The frame of the link between the on-board and a DMI, for the tools
// written in JavaScript (the hub): the same layout and rules as
// common/dmi_link_frame.ads and common/dmi_link_end.ads, which are the
// reference. Before stuffing a link frame is dmi u8, epoch u32 LE (the
// on-board's run; in a DMI's frame the newest it took), sequence u32 LE
// (the sender's count of its frames), time u64 LE (the on-board's
// milliseconds since its start, or a DMI's echo of the newest frame it
// took), the protocol frame unchanged, CRC-32 (IEEE 802.3) u32 LE over
// all before it; on the wire it is COBS-encoded and ended by a 0. Two
// roles: the source (the on-board's end) gives the epoch and the time
// and orders a DMI's frames by (echo, sequence); the follower (a DMI's
// end) takes a newer epoch, or the same with a newer sequence, and
// echoes: source() and follower(). Times are Numbers (exact below 2**53).

const HEAD = 17;

// the epoch of a sender that starts now: tenths of a second since
// 2020-01-01 on the circle of u32 (as Link_Stream.Epoch_Now)
function epochNow() {
	return Math.floor((Date.now() - Date.UTC(2020, 0, 1)) / 100) >>> 0;
}

// the epoch of a DMI's frames before it took one
const NO_EPOCH = 0;

// the next epoch, 0 skipped
function nextEpoch(e) {
	return e === 0xFFFFFFFF ? 1 : (e + 1) >>> 0;
}

// a is newer than b on the circle of u32 (epochs, sequences)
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
			raw[0] = s.dmi; put32(raw, 1, s.epoch); put32(raw, 5, s.next);
			put32(raw, 9, s.time % 0x100000000); put32(raw, 13, Math.floor(s.time / 0x100000000));
			raw.set(frame, HEAD);
			put32(raw, frame.length + HEAD, crc32(raw.subarray(0, frame.length + HEAD)));
			s.next = (s.next + 1) >>> 0;
			return cobsEncode(raw);
		},
	};
	return s;
}

// a receiver of a byte stream: onFrame(frame, dmi, lost, restart, sentMs)
// for every frame taken; dmi null takes the frames of any DMI. A
// follower's receiver (the default) takes its first frame, a newer epoch
// (restart told) or the same with a newer sequence; a source's takes its
// own epoch only (setEpoch), an echo not later than now (setNow), its
// (echo, sequence) newer than the last taken's
function receiver(dmi, onFrame, role) {
	const isSource = role === 'source';
	const counts = { accepted: 0, corrupted: 0, malformed: 0, foreign: 0, stale: 0, lost: 0, restarts: 0 };
	let remaining = 0, zeroDue = false, inFrame = false, raw = [];
	let known = false, epoch = 0, synced = false, lastSeq = 0, lastEcho = 0, now = 0;
	function complete() {
		if (remaining !== 0 || raw.length < HEAD + 9) { counts.corrupted++; return; }
		const bytes = Uint8Array.from(raw);
		const n = bytes.length;
		if (crc32(bytes.subarray(0, n - 4)) !== get32(bytes, n - 4)) { counts.corrupted++; return; }
		if (get32(bytes, HEAD + 1) !== n - HEAD - 9) { counts.malformed++; return; }
		if (dmi !== null && bytes[0] !== dmi) { counts.foreign++; return; }
		const e = get32(bytes, 1), seq = get32(bytes, 5);
		const time = get32(bytes, 9) + get32(bytes, 13) * 0x100000000;
		const taken = isSource
			? known && e === epoch && time <= now
				&& (!synced || time > lastEcho || (time === lastEcho && newerEpoch(seq, lastSeq)))
			: !known || newerEpoch(e, epoch) || (e === epoch && (!synced || newerEpoch(seq, lastSeq)));
		if (!taken) { counts.stale++; return; }
		let lost = 0, restart = false;
		if (!isSource && (!known || e !== epoch)) {
			restart = true; counts.restarts++;
			if (known && seq <= 0x7FFFFFFF) lost = seq;
		} else if (synced && newerEpoch(seq, lastSeq)) {
			// the frames missing between them (a DMI's new self from 0: none)
			lost = (seq - lastSeq - 1) >>> 0;
		}
		counts.lost += lost;
		known = true; epoch = e; synced = true; lastSeq = seq; lastEcho = time;
		counts.accepted++;
		onFrame(Buffer.from(bytes.subarray(HEAD, n - 4)), bytes[0], lost, restart, time);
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
		// the frame being received forgotten, not the order
		reset() { raw = []; remaining = 0; zeroDue = false; inFrame = false; },
		// everything taken forgotten (a follower started again)
		forget() { known = false; epoch = 0; synced = false; lastSeq = 0; lastEcho = 0; },
		// a source's epoch: no frame taken in it
		setEpoch(e) { epoch = e === NO_EPOCH ? 1 : e >>> 0; known = true; synced = false; lastSeq = 0; lastEcho = 0; },
		// a source's time now
		setNow(ms) { now = ms; },
		get epoch() { return epoch; },
		get known() { return known; },
	};
}

// the source's end (the on-board's): it sends in its epoch (epochNow()
// when not given) with its time (the time property, also its now); a new
// run by step(), its time from 0
function source(dmi, epoch, onFrame) {
	const s = sender(dmi === null ? 1 : dmi, epoch === undefined ? epochNow() : (epoch >>> 0) || 1);
	const r = receiver(dmi, onFrame, 'source');
	r.setEpoch(s.epoch);
	return {
		counts: r.counts,
		feed: r.feed,
		reset: r.reset,
		send(frame) { return s.encode(frame); },
		step() { r.setEpoch(nextEpoch(r.epoch)); s.epoch = r.epoch; s.next = 0; s.time = 0; r.setNow(0); },
		set time(ms) { s.time = ms; r.setNow(ms); },
		set dmi(d) { s.dmi = d; },
		get epoch() { return s.epoch; },
	};
}

// a follower's end (a DMI's): no epoch and no clock of its own. It sends
// nothing before it took a frame (send gives null); its frames carry the
// newest epoch it took and the time of the newest frame it took (the
// echo), its own sequence from its start
function follower(dmi, onFrame) {
	const s = sender(dmi === null ? 1 : dmi, NO_EPOCH);
	const r = receiver(dmi, (frame, d, lost, restart, sentMs) => {
		s.epoch = r.epoch; s.time = sentMs;
		onFrame(frame, d, lost, restart, sentMs);
	}, 'follower');
	return {
		counts: r.counts,
		feed: r.feed,
		reset: r.reset,
		send(frame) { return r.known ? s.encode(frame) : null; },
		// started again in the same memory: everything taken forgotten
		restart() { r.forget(); s.epoch = NO_EPOCH; s.next = 0; s.time = 0; },
		set dmi(d) { s.dmi = d; },
		get hasEpoch() { return r.known; },
	};
}

module.exports = { crc32, cobsEncode, sender, receiver, source, follower, epochNow, newerEpoch, nextEpoch, NO_EPOCH };
