--  ETCS on-board on the bench, the PC's side
--  The joined bench on the host: the PC's box (one Net_Box, the tunnel
--  in pieces, Bench_Pieces) and the Ethernet segment in memory that
--  joins it to the board and to the DMIs of the cabs A and B, each of
--  those a program of its own (obj/evc_join_board, obj/evc_join_dmi)
--  whose Ethernet port is the harness's pipe (Join_Net). Every byte
--  between two boxes is in an Ethernet II / IPv4 / UDP frame of the
--  segment; the segment delivers each frame to the box of its
--  destination MAC, in the order the frames were put on it.
--
--  Lock-step: the segment is run until it is quiet (every frame
--  delivered, every box that took one asked for a Sync and its frames
--  put on the segment), so that a cycle's frames have reached their
--  boxes before the next step of the scenario. The proxy's wait for the
--  board's status is bounded by Status_Polls runs of the segment, the
--  bench's parameter (no default): past it the turn fails with the
--  reason and the counters, never waits for ever.
--
--  Faults for the negative controls: on one direction, the Nth frame
--  from now dropped, sent twice, sent after the next one of the same
--  direction, or one byte of its UDP payload raised by one with the
--  byte two further lowered by one (the 16-bit sums of IPv4 and UDP
--  unchanged: the damage reaches the piece's or the link's CRC-32).
--  Host only (GNAT.Expect, GNAT.OS_Lib).

with EVC_Bytes; use EVC_Bytes;

package Bench_Join_PC is

   type DMI_T is (A, B);

   --  Epoch: the board's count kept at the PC (Bench_Join_Board.Start)
   procedure Start (Board_Program, DMI_Program : String;
                    Status_Polls : Positive;
                    Epoch        : Natural := 1_000);

   --  The board alone restarted (its reset), the DMIs up; the tunnel
   --  anew on both sides
   procedure Restart_Board (Board_Program : String; Epoch : Natural);
   procedure Stop;
   function Active return Boolean;

   --  The tunnel's bytes of the PC's turn
   procedure Send (Data : Byte_Array);

   --  The tunnel's bytes of the board, at least one; none (Last =
   --  Data'First - 1) when Status_Polls runs of the segment brought none
   --  (Reason says why)
   procedure Receive (Data : out Byte_Array; Last : out Natural);
   function Reason return String;

   --  The driver's action on a DMI (a protocol frame, as its touch
   --  makes it), sent by the DMI's box
   procedure Driver (D : DMI_T; Frame : Byte_Array);

   --  The DMIs' time
   procedure Tick_DMIs (Dt_Ms : Natural);

   --  The protocol frames the DMI took since the last call (what its
   --  screen took), as records of the DMI port (Take_Outputs' format)
   procedure Take_Shown (D : DMI_T; Buffer : out Byte_Array;
                         Last : out Natural);

   type DMI_State_T is record
      Started, Link_Lost : Boolean := False;
      Accepted, Restarts, Lost, Stale, Foreign, Corrupted : Natural := 0;
      Sent : Natural := 0;
      --  protocol frames taken since Start
      Shown : Natural := 0;
   end record;

   --  The protocol frames of type T the DMI took since Start
   function Shown_Of_Type (D : DMI_T; T : Byte) return Natural;

   type Board_State_T is record
      Cycles, Pieces_In, Pieces_Out, Datagrams_DMI, Bytes_DMI,
      Bytes_PC, Not_Served, Dropped_A, Dropped_B, Restarts_A,
      Restarts_B : Natural := 0;
      Broken : Boolean := False;
      Lost_A, Stale_A, Corrupted_A : Natural := 0;
   end record;

   --  As of the last run of the segment
   function DMI_State (D : DMI_T) return DMI_State_T;
   function Board_State return Board_State_T;
   --  The PC's pieces sent and the tunnel from the board broken
   function PC_Pieces_Out return Natural;
   function PC_Broken return Boolean;

   --  The frames of the DMIs the board handed to the on-board: the
   --  cycles it had run before each, the frame
   Max_Log : constant := 512;
   function Log_Count return Natural;
   function Log_Cycle (I : Positive) return Natural;
   function Log_Frame (I : Positive) return Byte_Array;

   type Way_T is (PC_To_Board, Board_To_PC, Board_To_DMI, DMI_To_Board);
   type Fault_T is (None, Drop, Double, Swap, Flip);

   --  Fault on the After-th frame (from 1) of Way from now
   procedure Inject (Way : Way_T; Fault : Fault_T; After : Positive);
   function Fault_Done return Boolean;

end Bench_Join_PC;
