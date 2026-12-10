// ETCS DMI test hub.
//
// Dumb message hub between three endpoints speaking protocol v2
// (see common/dmi_protocol.ads): every complete frame received from one
// endpoint is forwarded unchanged to the other two. The DMI and the EVC
// put each protocol frame in one frame of their link (common/
// dmi_link_frame.ads: dmi u8, epoch u32, sequence u16, time u32, the
// frame, CRC-32, COBS-encoded and ended by a 0): the hub takes them as a
// receiving end does (a frame whose check fails is dropped and counted)
// and sends to each of them as a link end of its own (a new epoch at
// every connection of either end, the sender's time passed on); the
// browser gets and sends plain protocol frames, one per WebSocket message.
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

// the link ends of the hub towards the DMI and the EVC, and what came
// over each (taken, dropped by their check, lost in the sequence)
const senders = { dmi: link.sender(1), evc: link.sender(1) };
const counts = {};
let dmiId = 1;
// the sender's time of a frame from the EVC or the DMI goes on with it,
// so that the DMI judges the age of the on-board's frames
function linkWrite(socket, to, frame, sentMs) {
	senders[to].dmi = dmiId;
	if (sentMs !== undefined) senders[to].time = sentMs;
	socket.write(senders[to].encode(frame));
}

function forward(from, frame, sentMs) {
	const type = frame.readUInt8(0);
	// screen frames, sounds and the settings of the display and the
	// loudspeaker are for the UI only; flooding the EVC with 300 kB
	// frames would stall its receive path
	const uiOnly = type === MSG_FRAME || type === MSG_SOUND || type === MSG_SETTINGS;
	if (from === 'dmi' && type === MSG_SETTINGS) lastSettings = Buffer.from(frame);
	if (from !== 'dmi' && !uiOnly && dmiSocket) linkWrite(dmiSocket, 'dmi', frame, from === 'evc' ? sentMs : undefined);
	// a sound the DMI starts is also the on-board's report for its
	// juridical record (SUBSET-027 4.2.4.22)
	if (from !== 'evc' && (!uiOnly || type === MSG_SOUND) && evcSocket) linkWrite(evcSocket, 'evc', frame, from === 'dmi' ? sentMs : undefined);
	if (from !== 'web' && webSocket && webSocket.readyState === WebSocket.OPEN) {
		webSocket.send(frame);
	}
}

function tcpEndpoint(port, name, assign) {
	const server = net.createServer(function (socket) {
		console.log(`${name} connected`);
		assign(socket);
		// a new connection is a new start of the hub's link end towards it
		// and, for the other end, of the hub's end that forwards it: the
		// epoch of each sender is new (link.epochNow)
		const other = name === 'dmi' ? 'evc' : 'dmi';
		senders[name] = link.sender(dmiId);
		senders[other] = link.sender(dmiId);
		// the DMI names itself in its frames; the EVC's are for that DMI
		const receiver = link.receiver(null, (frame, dmi, lost, restart, sentMs) => {
			if (name === 'dmi') dmiId = dmi;
			if (restart) senders[other] = link.sender(dmiId);
			forward(name, frame, sentMs);
		});
		counts[name] = receiver.counts;
		socket.on('data', (data) => receiver.feed(data));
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
	const report = Object.entries(counts)
		.map(([name, c]) => `${name}: ${c.accepted} taken, ${c.corrupted} corrupted, ${c.stale} stale, ${c.lost} lost, ${c.restarts} restarts`)
		.join(' | ');
	if (report && report !== lastReport) console.log(`link frames from ${report}`);
	lastReport = report;
}, 10000);

console.log('hub listening: DMI tcp:1337, EVC tcp:1338, UI ws:8080');
