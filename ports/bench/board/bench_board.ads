--  ETCS on-board on the bench
--  The board's side of the tunnel (Bench_Tunnel): the on-board under the
--  board's executive (Board_Executive) in lock-step, the tunnel being
--  its timer and its transport. It reads the records of the PC's turn
--  as they come: an input, Set_UTC and Enter_Failure are kept for the
--  executive's next taking of the inputs (in their order); Configure
--  writes the bench's storage of the image; Initialise is the board's
--  power-up (the executive's Start: the image of the storage, then
--  EVC_Core's power-up of the start's kind the record names, the
--  executive's Start_Kind: after the power was off, or a reset with
--  the power on that brings System Failure back from the kept data's
--  mark); Tick (Dt) advances the clock by Dt and sets
--  the timer's flag, then the executive's cycle runs (the kept records
--  to EVC_Core, Tick, Take_Outputs sent verbatim) and the status record
--  ends the turn; Sync takes the kept records and sends the status.
--
--  The configuration image: none in the storage at the power-up, or one
--  EVC_Config refuses (a damaged one), leaves the on-board failed with
--  nothing sent (the executive, X1, X4); an image written to the
--  storage takes effect at the next power-up. The status names the image
--  the on-board runs on (its check) and the check of the cycle's output
--  records as Take_Outputs gave them, so that the PC verifies both.
--
--  With DMI_Link, the DMI is a box of its own on its own link: the DMI
--  records of a take go to Send_DMI, one protocol frame each, in their
--  order, not into the tunnel (the status's check covers the records
--  the tunnel carried), and the DMI's frames come by Take_DMI, kept
--  with the tunnel's inputs in the order of their arrival. With
--  Carry_Kept, the data kept over No Power travel to the PC: after a
--  cycle, and after the power-up before the first cycle, the image of
--  EVC_Core.Take_Retained and the copy it overwrites (a Kept record),
--  and at the power-up the copies the PC gave back (Kept_Copy records
--  before Initialise) go to EVC_Core.Give_Retained, Power_Up following
--  when one was used. Without Carry_Kept the board has no store: its
--  power-up after the power was off is that of an installed board
--  holding the installation's empty image (a new on-board), a reset
--  the PC orders finds no valid image and comes up in System Failure
--  (Board_Executive X1).
--
--  No OS, no file, no socket: the bytes come in by Receive, from any
--  reader in pieces of any size, and go out by Send, the caller's.

with EVC_Bytes;

generic
   --  Bytes for the PC, in order (the pipe's writer)
   with procedure Send (Data : EVC_Bytes.Byte_Array);
   --  The executive's period and bound on overruns (Board_Executive):
   --  in lock-step the PC's tick record is the period and a cycle takes
   --  no time on the clock, so that no overrun is ever counted
   Period_Ms    : Positive;
   Max_Overruns : Natural;
   --  The DMI on its own link (Send_DMI, Take_DMI), else in the tunnel
   DMI_Link : Boolean := False;
   with procedure Send_DMI (Frame : EVC_Bytes.Byte_Array) is null;
   --  The board's turn ended (its status given to Send)
   with procedure End_Turn is null;
   --  The kept data carried to the PC and back
   Carry_Kept : Boolean := False;
package Bench_Board is

   --  Bytes of the PC, any piece of the stream
   procedure Receive (Data : EVC_Bytes.Byte_Array);

   --  A protocol frame of the DMI's link, kept for the next taking of
   --  the inputs as an input of the DMI port
   procedure Take_DMI (Frame : EVC_Bytes.Byte_Array);

   --  A frame of a DMI not served dropped by the caller: counted in the
   --  status
   procedure Count_DMI_Dropped;

   --  Records acted on, dropped, and turns answered (saturating)
   function Records return Natural;
   function Dropped return Natural;
   function Turns return Natural;

   --  The executive's cycles and the watchdog's services (saturating)
   function Cycles return Natural;
   function Services return Natural;

end Bench_Board;
