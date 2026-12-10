--  ETCS on-board on the bench, host test
--  The board's side of the tunnel as a native program: the on-board
--  (EVC_Core behind Bench_Board) on its standard input and output, a
--  plain byte pipe, the shape the bench has with the board on a serial
--  line or a socket. obj/evc_tunnel_test starts it.
--
--    evc_tunnel_board            the board's side
--    evc_tunnel_board --pieces   the same, reading and writing the pipe
--                                in pieces of 1 to 23 bytes
--    evc_tunnel_board --direct   no tunnel: the bench's scenario with
--                                the on-board in this process, a line
--                                per cycle (its digest), then the
--                                digest of the golden's DMI frames
--    evc_tunnel_board --direct-l2   the same in level 2, with the RBC
--
--  Host only (GNAT.OS_Lib, Ada.Text_IO): the board's own executive takes
--  Bench_Board on the target.

with Ada.Command_Line;
with Ada.Text_IO;
with Bench_Board;
with EVC_Bytes;
with Evc_Tunnel_Scenario;
with GNAT.OS_Lib;

procedure Evc_Tunnel_Board is

   Mode : constant String :=
     (if Ada.Command_Line.Argument_Count >= 1
      then Ada.Command_Line.Argument (1) else "");
   Pieces : constant Boolean := Mode = "--pieces";

   --  The sizes of the pieces: 1 .. 23, a fixed sequence
   Seed : Natural := 7;
   function Piece return Positive is
   begin
      Seed := (Seed * 1_103 + 12_345) mod 65_536;
      return 1 + Seed mod 23;
   end Piece;

   Broken : Boolean := False;

   procedure Send (Data : EVC_Bytes.Byte_Array) is
      Pos : Natural := Data'First;
      N, Written : Integer;
   begin
      while not Broken and then Pos <= Data'Last loop
         N := Data'Last - Pos + 1;
         if Pieces then
            N := Integer'Min (N, Piece);
         end if;
         Written := GNAT.OS_Lib.Write
           (GNAT.OS_Lib.Standout, Data (Pos)'Address, N);
         if Written <= 0 then
            Broken := True;
         else
            Pos := Pos + Written;
         end if;
      end loop;
   end Send;

   package Board is new Bench_Board (Send);

   Buffer : EVC_Bytes.Byte_Array (1 .. 4_096);
   Got    : Integer;

   procedure Direct (Radio : Boolean) is
      D : Evc_Tunnel_Scenario.Digest_T;
   begin
      Evc_Tunnel_Scenario.Start (Radio);
      for K in 1 .. Evc_Tunnel_Scenario.Max_Cycles loop
         Evc_Tunnel_Scenario.Cycle (K, D);
         Ada.Text_IO.Put_Line (D);
         exit when Evc_Tunnel_Scenario.Stopped;
      end loop;
      Ada.Text_IO.Put_Line ("dmi " & Evc_Tunnel_Scenario.DMI_Digest);
   end Direct;

begin
   if Mode = "--direct" or else Mode = "--direct-l2" then
      Direct (Radio => Mode = "--direct-l2");
      return;
   end if;
   loop
      Got := GNAT.OS_Lib.Read
        (GNAT.OS_Lib.Standin, Buffer'Address,
         (if Pieces then Piece else Buffer'Length));
      exit when Got <= 0 or else Broken;
      Board.Receive (Buffer (1 .. Got));
   end loop;
end Evc_Tunnel_Board;
