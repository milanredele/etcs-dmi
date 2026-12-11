--  ETCS on-board on the bench, host test
--  The board's box of the joined bench as a program of its own
--  (Bench_Join_Board: the on-board under its executive, one Net_Box,
--  the tunnel in pieces, a link end per DMI), its Ethernet port the
--  harness's pipe on its standard input and output (Join_Net), the
--  segment being in obj/evc_tunnel_test, which starts it.
--
--    evc_join_board [epoch]
--
--  It answers a Sync with its counters (u32 each: cycles, pieces in,
--  pieces out, datagrams to the DMIs, their bytes, the pieces' bytes to
--  the PC, DMI records with no cab active, frames of the DMI of the cab
--  A and B dropped, isolations handed on from a DMI whose cab was not
--  active, dark screens sent to A and to B, the tunnel broken 0 or 1,
--  the frames of the cab A's link lost, stale, corrupted),
--  reports the tunnel's break once as a line, and every frame of a DMI
--  handed to the on-board (DMI_In: the cycles before it u32, the DMI
--  u8, the frame).
--  Host only (GNAT.OS_Lib).

with Ada.Command_Line;
with Bench_Join_Board;
with EVC_Bytes; use EVC_Bytes;
with Join_Net;
with Interfaces;
with Net_Wire;

procedure Evc_Join_Board is

   use type Interfaces.Unsigned_8;

   procedure Send_Frame (Frame : Net_Wire.Octets) is
   begin
      Join_Net.Write (Join_Net.Frame, Byte_Array (Frame));
   end Send_Frame;

   procedure Note_DMI (Cycle : Natural; DMI : Positive; Frame : Byte_Array)
   is
   begin
      Join_Net.Write (Join_Net.DMI_In,
                      Join_Net.U32 (Cycle) & Byte (DMI mod 256) & Frame);
   end Note_DMI;

   package Board is new Bench_Join_Board
     (Send_Frame, Note_DMI, Period_Ms => 100, Max_Overruns => 0);

   Epoch : constant Natural :=
     (if Ada.Command_Line.Argument_Count >= 1
      then Natural'Value (Ada.Command_Line.Argument (1)) else 1_000);

   Kind     : Byte;
   Data     : Byte_Array (1 .. Join_Net.Max_Message);
   Last     : Natural;
   Ok       : Boolean;
   Reported : Boolean := False;

   procedure Answer_Sync is
      C : constant Board.Counters_T := Board.Counters;
      use Join_Net;
   begin
      if Board.Tunnel_Broken and then not Reported then
         Reported := True;
         declare
            Text : constant String :=
              "board: the tunnel from the PC broken: " & Board.Tunnel_Reason;
            B : Byte_Array (1 .. Text'Length);
         begin
            for I in Text'Range loop
               B (I - Text'First + 1) := Character'Pos (Text (I));
            end loop;
            Write (Report, B);
         end;
      end if;
      Write (Sync, U32 (C.Cycles) & U32 (C.Pieces_In) & U32 (C.Pieces_Out)
             & U32 (C.Datagrams_DMI) & U32 (C.Bytes_DMI) & U32 (C.Bytes_PC)
             & U32 (C.Not_Served) & U32 (C.Dropped_A) & U32 (C.Dropped_B)
             & U32 (C.Isolations) & U32 (C.Dark_A) & U32 (C.Dark_B)
             & U32 (Boolean'Pos (Board.Tunnel_Broken))
             & U32 (C.Lost_A) & U32 (C.Stale_A) & U32 (C.Corrupted_A));
   end Answer_Sync;

begin
   Board.Start (Join_Net.Config (Join_Net.Board),
                Interfaces.Unsigned_32 (Epoch));
   loop
      Join_Net.Read (Kind, Data, Last, Ok);
      exit when not Ok;
      if Kind = Join_Net.Frame then
         Board.Receive_Frame (Net_Wire.Octets (Data (1 .. Last)));
      elsif Kind = Join_Net.Sync then
         Answer_Sync;
      end if;
   end loop;
end Evc_Join_Board;
