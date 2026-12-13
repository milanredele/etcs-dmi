--  ETCS on-board on the bench
--  The board as a box on the train's Ethernet: the on-board under the
--  board's executive in lock-step (Bench_Board, the DMI on its own
--  link, the kept data carried), one Net_Box, the tunnel to the PC in
--  numbered and checked pieces (Bench_Pieces), and a link end of the
--  source's role per DMI (DMI_Link_End, DMI 1 the cab A, DMI 2 the cab
--  B). Net_Box's partners: 1 the PC, 2 the DMI of the cab A, 3 that of
--  the cab B.
--
--  Entry points: Start (once, at the host's start: the box, the link
--  ends' epoch written to the store, nothing to the DMIs), then
--  Receive_Frame for every frame of the controller; the frames out go
--  by Send_Frame.
--
--  The DMIs (the user's decision: the picture goes to the DMI of the
--  active cab only; the on-board tells which cab, EVC_Position.Active_
--  Cab of its last cycle, the host reading no desk input of its own):
--  the DMI records of a cycle go to the link end of the active cab's
--  DMI, none with no cab active, except MSG_MODE_LEVEL whose mode is IS,
--  which goes to the DMI of every cab, whichever is active and when none
--  is (the user's decision of 2026-12-13: every cab's DMI is told the
--  isolation; the first telling, a failed on-board's answer to a
--  repeated request, and the mode an on-board in IS that has not failed
--  tells every cycle): a dark DMI keeps its dark screen and shows the
--  isolation (DMI_Core), a DMI on its failure picture shows it there.
--  What a dark DMI sends on (its MSG_SETTINGS with the isolated byte) is
--  dropped as any frame of a cab not active. A protocol frame from a
--  DMI is given to
--  the on-board when its cab is the active one, and the driver's
--  isolation (MSG_DRIVER_ACTION 20) whatever the cab (SUBSET-026
--  4.4.7.1.4, 4.4.13.1.6: with the desk closed no interaction with the
--  driver but isolation); any other frame of a DMI whose cab is not
--  active is dropped and counted. The rule reads the cab of the last
--  cycle: a frame of A that reaches the board before the PC's turn of
--  the cycle in which A's desk closes was sent while the desk was open
--  and is handed on; the on-board takes it in that cycle with the
--  desk's closing (named, not closed: the host cannot see the closing
--  before the cycle that reads it).
--
--  The dark screen (DMI_Protocol.MSG_DARK_SCREEN, the user's decision:
--  the DMI of a cab that is not active shows a dark screen, told so by
--  the on-board's side), refreshed as the picture is (the user's
--  decision): after every cycle that completed with an on-board that
--  has not failed (EVC_Core.Failed), to the DMI of each cab that is not
--  active; never to the active cab's DMI, never from a failed on-board
--  and never in a failure state of the board (no cycle completes
--  there). It says whether the on-board is isolated (its mode IS after
--  the cycle: a byte of MSG_DARK_SCREEN, none while it is not), so that
--  a DMI that was told the isolation drops it at the next refresh once
--  the on-board's power was cycled (SUBSET-026 4.4.3.1.3: IS is left by
--  the power only), and shows it from the dark screen alone when the
--  mode's frame was lost. A DMI without one for
--  General_Parameters.EVC_Link_Timeout_Ms shows its failure picture
--  (DMI_Core), so that System Failure and a dead link are seen in every
--  cab. A DMI whose cab becomes active is
--  served from the next cycle on; the picture's first message ends its
--  dark screen and it asks for the whole picture itself (DMI_Core), the
--  host asks nothing in its place. The start sends nothing to the
--  DMIs: a DMI that is up takes the first cycle's frame as the first of
--  the new run (its link end tells it Restarted: it asks for the
--  picture).
--
--  The epoch (B9997): the host's start gives the count kept without
--  power (on the bench the PC's store, the program's argument); both
--  links start one above it, and the new count is written to the store
--  (an Epoch record to the PC, a piece of its own) before the first
--  cycle. Nothing steps it after the start (a DMI's start steps
--  nothing). A DMI that stayed up while the board restarted holds an
--  epoch at most the count, so the board's frames after the restart are
--  newer for it.
--
--  The tunnel: a piece that is not the next whole one breaks the stream
--  for good (Tunnel_Broken, its reason): nothing after it is acted on,
--  so that the PC's turn waiting for the status fails visibly.

with EVC_Bytes;
with Net_Box;
with Net_Wire;
with Interfaces;

generic
   --  A frame for the Ethernet controller
   with procedure Send_Frame (Frame : Net_Wire.Octets);
   --  A frame of the DMI DMI (1 the cab A, 2 the cab B) handed to the
   --  on-board before its cycle Cycle + 1 (for the test's log)
   with procedure Note_DMI (Cycle : Natural;
                            DMI   : Positive;
                            Frame : EVC_Bytes.Byte_Array) is null;
   Period_Ms    : Positive;
   Max_Overruns : Natural;
package Bench_Join_Board is

   PC_Partner    : constant := 1;
   Cab_A_Partner : constant := 2;
   Cab_B_Partner : constant := 3;

   --  Epoch: the count kept, the highest epoch sent before
   procedure Start (Config : Net_Box.Config_T;
                    Epoch  : Interfaces.Unsigned_32);

   procedure Receive_Frame (Frame : Net_Wire.Octets);

   function Tunnel_Broken return Boolean;
   function Tunnel_Reason return String;

   type Counters_T is record
      Cycles        : Natural := 0;
      Pieces_In     : Natural := 0;
      Pieces_Out    : Natural := 0;
      Datagrams_DMI : Natural := 0;   -- datagrams to the DMIs
      Bytes_DMI     : Natural := 0;   -- their payloads' bytes
      Bytes_PC      : Natural := 0;   -- the pieces' bytes to the PC
      Not_Served    : Natural := 0;   -- DMI records with no cab active
      Dropped_A     : Natural := 0;   -- frames of a DMI not served
      Dropped_B     : Natural := 0;
      --  isolations handed on from a DMI whose cab was not active
      Isolations    : Natural := 0;
      Dark_A        : Natural := 0;   -- dark screens sent to each DMI
      Dark_B        : Natural := 0;
      --  the link end of the cab A: frames lost, stale, corrupted
      Lost_A        : Natural := 0;
      Stale_A       : Natural := 0;
      Corrupted_A   : Natural := 0;
   end record;

   function Counters return Counters_T;

end Bench_Join_Board;
