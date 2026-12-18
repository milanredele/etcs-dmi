# The protocol

The DMI and the on-board exchange messages. This chapter describes the
messages, the link that carries them between two boxes, the network
under the link, and the one rule by which the DMI judges the link: the
silence.

## The messages

A message of the protocol is a frame of three fields, declared in
[common/dmi_protocol.ads](../../common/dmi_protocol.ads):

| Field | Size | |
|-------|------|---|
| type | 1 byte | the message: `MSG_SPEED_STATE`, `MSG_MODE_LEVEL`, ... |
| length | 4 bytes, little endian | the payload's length in bytes |
| payload | length bytes | the fields of the message, each multi-byte field little endian |

The comment under each message's constant in that package lists its
fields in order, followed by the constant of its length; that comment is
the definition. The directions:

- the on-board to the DMI: the speed state, the mode and level, the
  on-board's state, the status, the texts, the planning, the ATO, the
  dark screen of a cab that is not active, and more;
- the DMI to the on-board: `MSG_DRIVER_ACTION` (a button pressed),
  `MSG_DRIVER_DATA` (the data the driver entered), `MSG_STATUS_ENDED`
  and `MSG_DMI_HELLO` (the DMI asks for the whole picture);
- a test bench to the DMI: the touches (`MSG_POINTER`) and the desk's
  keys (`MSG_DESK_INPUT`);
- the DMI to a test bench: its picture (`MSG_FRAME`), its sounds and
  settings.

A receiver checks the length of every payload against the message's
and ignores a frame that does not match. The DMI builds this package;
the on-board, all SPARK, cannot (the package works on `Ada.Streams`), so
it frames the messages it sends and takes byte by byte in
[EVC_DMI_Port](../../evc/evc_dmi_port.ads), whose constants
`evc_test` compares with those of `DMI_Protocol`.

On the website the next demo lists the frames between the DMI and the
on-board during the bench's mission, the newest first, each decoded to
its message and fields from a table that the site's generator reads out
of `dmi_protocol.ads`. A fixed message is decoded completely; a message
with variants, or with entries after a count, shows its rest as bytes.

<!-- demo: frames -->

## The link

Inside one process (a test, the browser) the messages go from one core
to the other as they are. Between two boxes, a cable can cut, repeat,
reorder or damage them, and either box can restart. So every message
travels inside a frame of the link,
[DMI_Link_Frame](../../common/dmi_link_frame.ads):

| Field | Size | |
|-------|------|---|
| dmi | 1 byte | the DMI the frame is for or from (one per cab end) |
| epoch | 4 bytes | the on-board's run: newer at each start of the on-board |
| sequence | 4 bytes | the sender's count of its frames |
| time | 8 bytes | the on-board's time in ms; in a DMI's frame, the echo of the newest on-board time it took |
| frame | | the protocol frame, unchanged |
| check | 4 bytes | a CRC-32 of everything before it ([DMI_Link_CRC](../../common/dmi_link_crc.ads)) |

On the wire the link frame is COBS-encoded (Consistent Overhead Byte
Stuffing: no byte 0 inside) and ended by a byte 0, so a receiver of a
byte stream finds the next frame after the next 0, whatever was lost
before it.

There is **one clock**, the on-board's. A DMI's box has no clock to set
and no store, so only values the on-board makes order the frames:

- the on-board's end takes a DMI's frame only when its epoch is the
  current one and the pair (echoed time, sequence) is newer than the
  last one taken;
- a DMI's end takes a frame of a newer epoch (the on-board restarted)
  or a newer frame of the same epoch.

A frame whose check fails, whose length is wrong, that is for another
DMI or that its role's rule calls old is dropped and counted. The full
rules, and what is given up, are the header of `dmi_link_frame.ads`.
[DMI_Link_End](../../common/dmi_link_end.ads) is one end as a host holds
it (receive bytes or a datagram, hand every protocol frame to the core,
send); [DMI_Link](../../common/dmi_link.ads) reassembles plain protocol
frames from a byte stream. The link's units are proved with the
on-board ([etcs_link.gpr](../../etcs_link.gpr)).

## Under the link

What carries the link's bytes is the host's business:

- the hosted programs of [ports/hosted/](../../ports/hosted/) use TCP to
  the hub of [test/tools/server.js](../../test/tools/server.js), which
  forwards the plain protocol frames to the browser client, one per
  WebSocket message;
- two boxes on a train use UDP over Ethernet,
  [ports/net/](../../ports/net/): Ethernet II, ARP, IPv4 and UDP, each a
  unit in SPARK. [Net_Box](../../ports/net/net_box.ads) is a box's end of
  a closed segment with two or three fixed partners, each an IPv4
  address and a UDP port; it answers nothing with ICMP;
- the bench's tunnel, [ports/bench/](../../ports/bench/), carries every
  port of the on-board between a board and a PC that runs the
  environment.

## The silence

The on-board does not supervise the DMI. The DMI supervises the
on-board by one rule: when the speed it shows is older than
`EVC_Link_Timeout_Ms` (1000 ms, in
[dmi/general_parameters.ads](../../dmi/general_parameters.ads)), it
shows the failure picture of a lost link. It counts from the last speed
state it took, or from its own start before the first one, so a DMI
that never heard the on-board shows the failure picture after the same
second. A dark DMI (a cab that is not active) counts from the last dark
screen message: the on-board refreshes it every cycle. When the speed
states come again, the DMI asks the on-board for the whole picture
(`MSG_DMI_HELLO`, sent by `DMI_Core.Request_Picture` at most once in
`Picture_Request_Interval_Ms` of the same file). The [DMI](dmi.md#when-the-on-board-is-silent)
chapter shows the code.

A DMI's box sends nothing before its end of the link has taken the
on-board's first frame, and of what the DMI queued until then it sends
the picture request only, once, with its first datagram: the driver's
touches and keys of that time are dropped, never sent without their
age ([ESP32P4_Early_Outbox](../../ports/esp32p4/eth/esp32p4_early_outbox.ads),
the rule of the board's box and of the joined bench's).

## Try it

1. `obj/dmi_fuzz 20000 7`: its line `link:` counts the link frames the
   DMI's end got in the fuzzer's last phase: taken, corrupted, stale,
   foreign, lost, restarts; none raised.
2. `obj/net_test`: the network layers, `net_test: <n> checks, 0 failed`.
3. `obj/evc_tunnel_test`: the board, the DMI boxes and the PC as
   processes on an Ethernet in memory, with frames flipped, lost and
   repeated on purpose; each case says whether the link survived, and
   the last line is `evc_tunnel_test: <n> checks, 0 failed`.
4. Read one message's definition: `grep -n -A10 "MSG_SPEED_STATE :" common/dmi_protocol.ads`
   prints the constant, the comment that lists its fields and
   `Speed_State_Length : constant := 21;`.
