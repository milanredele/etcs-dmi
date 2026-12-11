// ETCS DMI test hub.
//
// Dumb message hub between three endpoints speaking protocol v2
// (see common/dmi_protocol.ads): every complete frame received from one
// endpoint is forwarded unchanged to the other two. The DMI and the EVC
// put each protocol frame in one frame of their link (common/
// dmi_link_frame.ads: dmi u8, epoch u32, sequence u32, time u64, the
// frame, CRC-32, COBS-encoded and ended by a 0), and the hub stands
// between them with a link end of its own towards each: towards the DMI
// a source (it stands in for the on-board: its own epoch, the on-board's
// time passed on, the DMI's frames ordered by their echo of it), towards
// the EVC a follower (it stands in for the DMI, echoing the on-board's
// time). The on-board's restart, and its first frame, seen by the hub's
// follower start a new run of the hub's source, so that the DMI asks for
// the picture; a DMI's restart steps nothing (its frames are taken once
// it echoes a time later than its earlier self's). A DMI's screen
// reaches the browser once a frame of the on-board has reached the DMI. The browser gets and sends plain protocol
// frames, one per WebSocket message.
//
//   TCP 1337 : DMI
//   TCP 1338 : EVC simulator
//   WS  8080 : browser UI
const WebSocket = require('ws');
const net = require('net');
const link = require('./link.js');

const HEADER_LENGTH = 5;

// Accumulates a byte stream and emits complete protocol frames.
function makeSplitter(onFrame) {
	let pending = Buffer.alloc(0);
	return function (data) {
		pending = Buffer.concat([pending, data]);
		while (pending.length >= HEADER_LENGTH) {
			const length = pending.readUInt32LE(1);
			const total = HEADER_LENGTH + length;
			if (pending.length < total) break;
			onFrame(pending.subarray(0, total));
			pending = pending.subarray(total);
		}
	};
}

let dmiSocket = null;
let evcSocket = null;
let webSocket = null;

const MSG_FRAME = 0x60;
const MSG_SOUND = 0x61;
const MSG_SETTINGS = 0x62;

// the last MSG_SETTINGS of the DMI, for a browser that connects later:
// the DMI tells its settings when they change and when it (re)starts
let lastSettings = null;

// the link ends of the hub: towards the DMI a source, towards the EVC a
// follower (see the header), and what came over each
// the DMI names itself in its frames; the EVC's are for that DMI
const ends = {
	dmi: link.source(null, link.epochNow(), (frame, dmi) => {
		ends.dmi.dmi = dmi;
		ends.evc.dmi = dmi;
		forward('dmi', frame);
	}),
	evc: link.follower(null, (frame, dmi, lost, restart, sentMs) => {
		if (restart) ends.dmi.step();
		ends.dmi.time = sentMs;
		forward('evc', frame);
	}),
};

function linkWrite(socket, to, frame) {
	const bytes = ends[to].send(frame);
	if (bytes) socket.write(bytes);
}

function forward(from, frame) {
	const type = frame.readUInt8(0);
	// screen frames, sounds and the settings of the display and the
	// loudspeaker are for the UI only; flooding the EVC with 300 kB
	// frames would stall its receive path
	const uiOnly = type === MSG_FRAME || type === MSG_SOUND || type === MSG_SETTINGS;
	if (from === 'dmi' && type === MSG_SETTINGS) lastSettings = Buffer.from(frame);
	if (from !== 'dmi' && !uiOnly && dmiSocket) linkWrite(dmiSocket, 'dmi', frame);
	// a sound the DMI starts is also the on-board's report for its
	// juridical record (SUBSET-027 4.2.4.22)
	if (from !== 'evc' && (!uiOnly || type === MSG_SOUND) && evcSocket) linkWrite(evcSocket, 'evc', frame);
	if (from !== 'web' && webSocket && webSocket.readyState === WebSocket.OPEN) {
		webSocket.send(frame);
	}
}

function tcpEndpoint(port, name, assign) {
	const server = net.createServer(function (socket) {
		console.log(`${name} connected`);
		assign(socket);
		// a new connection: what was left of a frame forgotten, not the
		// order (the on-board that connected tells its start by its
		// epoch; a DMI's frames are ordered by their echo)
		ends[name].reset();
		socket.on('data', (data) => ends[name].feed(data));
		socket.on('error', (e) => console.log(`${name} error: ${e.message}`));
		socket.on('close', () => {
			console.log(`${name} disconnected`);
			assign(null);
		});
	});
	server.listen(port, '127.0.0.1');
	return server;
}

tcpEndpoint(1337, 'dmi', (s) => { dmiSocket = s; });
tcpEndpoint(1338, 'evc', (s) => { evcSocket = s; });

const wss = new WebSocket.Server({ port: 8080 });
wss.on('connection', function (ws) {
	console.log('browser connected');
	webSocket = ws;
	if (lastSettings) ws.send(lastSettings);
	const split = makeSplitter((frame) => forward('web', frame));
	ws.on('message', (message) => split(Buffer.from(message)));
	ws.on('close', () => { console.log('browser disconnected'); webSocket = null; });
});

// what the link ends brought, every ten seconds while it changes
let lastReport = '';
setInterval(() => {
	const report = Object.entries(ends)
		.map(([name, e]) => [name, e.counts])
		.map(([name, c]) => `${name}: ${c.accepted} taken, ${c.corrupted} corrupted, ${c.stale} stale, ${c.lost} lost, ${c.restarts} restarts`)
		.join(' | ');
	if (report && report !== lastReport) console.log(`link frames from ${report}`);
	lastReport = report;
}, 10000);

console.log('hub listening: DMI tcp:1337, EVC tcp:1338, UI ws:8080');
