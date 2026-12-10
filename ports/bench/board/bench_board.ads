--  ETCS on-board on the bench
--  The board's side of the tunnel (Bench_Tunnel): the on-board's whole
--  host on the bench. It reads the records of the PC's turn as they come
--  and calls EVC_Core in their order: an input record Handle_Input, the
--  control records Initialise, Configure, Set_UTC, Enter_Failure; at the
--  Tick record Tick, then Take_Outputs, whose records it sends verbatim,
--  then the status record (Sync: the status alone).
--
--  The configuration image: an image EVC_Config does not accept (a
--  damaged one) leaves the on-board failed with the brake applied
--  (Enter_Failure at once, and again at the first Tick after an
--  Initialise), until an image is accepted; one offered to a running
--  on-board is refused and changes nothing (EVC_Core.Configure). Without
--  an image the on-board runs on EVC_Config.Default, as the hosts do.
--
--  No OS, no file, no socket: the bytes come in by Receive, from any
--  reader in pieces of any size, and go out by Send, the caller's.

with EVC_Bytes;

generic
   --  Bytes for the PC, in order (the pipe's writer)
   with procedure Send (Data : EVC_Bytes.Byte_Array);
package Bench_Board is

   --  Bytes of the PC, any piece of the stream
   procedure Receive (Data : EVC_Bytes.Byte_Array);

   --  Records acted on, dropped, and turns answered (saturating)
   function Records return Natural;
   function Dropped return Natural;
   function Turns return Natural;

end Bench_Board;
