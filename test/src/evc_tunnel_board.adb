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
--    evc_tunnel_board --direct-hello | --direct-l2-hello
--                                the same with the DMI's request for
--                                the picture before the first cycle
--    evc_tunnel_board --direct-script | --direct-l2-script FILE
--                                the same with the frames of the DMI
--                                port of FILE (a line each: the cycles
--                                before it, the frame in hexadecimal)
--                                in place of the scenario's own
--    a line per cycle: its digest, that of its DMI frames, of its
--    juridical records, of the rest
--    evc_tunnel_board --drop-rtm | --double-rtm | --swap-rtm
--                                the board's side with the first RTM
--                                record it sends lost, doubled, or after
--                                the record behind it (negative controls)
--
--  Host only (GNAT.OS_Lib, Ada.Text_IO): the board's own executive takes
--  Bench_Board on the target.

with Ada.Command_Line;
with Ada.Streams;
with Ada.Text_IO;
with Bench_Board;
with Bench_Tunnel;
with EVC_Bytes;
with EVC_Ports;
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

   --  The test switches --drop-rtm, --double-rtm, --swap-rtm: the first
   --  RTM record of the outputs the board sends is lost, sent twice, or
   --  sent after the record behind it (the status is never touched)
   use type EVC_Bytes.Byte;
   use type EVC_Bytes.Byte_Array;
   RTM     : constant EVC_Bytes.Byte := EVC_Ports.Port_T'Pos (EVC_Ports.RTM);
   Faulted : Boolean := Mode not in "--drop-rtm" | "--double-rtm"
                                  | "--swap-rtm";
   Status_Next : Boolean := False;

   procedure Send_Faulty (Data : EVC_Bytes.Byte_Array) is
      Pos      : Natural := Data'First;
      Len, Len_2 : Natural;
      Is_Status : constant Boolean := Status_Next;
   begin
      Status_Next := Data'Length = Bench_Tunnel.Header_Length
                     and then Data (Data'First) = Bench_Tunnel.Status;
      while not Faulted and then not Is_Status and then not Status_Next
        and then Pos + 2 <= Data'Last
      loop
         Len := 3 + Natural (Data (Pos + 1)) + 256 * Natural (Data (Pos + 2));
         if Data (Pos) = RTM and then Mode = "--drop-rtm" then
            Faulted := True;
            Send (Data (Data'First .. Pos - 1) & Data (Pos + Len .. Data'Last));
            return;
         elsif Data (Pos) = RTM and then Mode = "--double-rtm" then
            Faulted := True;
            Send (Data (Data'First .. Pos + Len - 1) & Data (Pos .. Data'Last));
            return;
         elsif Data (Pos) = RTM and then Pos + Len + 2 <= Data'Last then
            Len_2 := 3 + Natural (Data (Pos + Len + 1))
                     + 256 * Natural (Data (Pos + Len + 2));
            Faulted := True;
            Send (Data (Data'First .. Pos - 1)
                  & Data (Pos + Len .. Pos + Len + Len_2 - 1)
                  & Data (Pos .. Pos + Len - 1)
                  & Data (Pos + Len + Len_2 .. Data'Last));
            return;
         end if;
         Pos := Pos + Len;
      end loop;
      Send (Data);
   end Send_Faulty;

   package Board is new Bench_Board
     (Send_Faulty, Period_Ms => 100, Max_Overruns => 0);

   Buffer : EVC_Bytes.Byte_Array (1 .. 4_096);
   Got    : Integer;

   procedure Direct (Radio : Boolean; Hello : Boolean) is
      D : Evc_Tunnel_Scenario.Digest_T;
   begin
      Evc_Tunnel_Scenario.Start (Radio, Hello);
      for K in 1 .. Evc_Tunnel_Scenario.Max_Cycles loop
         Evc_Tunnel_Scenario.Cycle (K, D);
         Ada.Text_IO.Put_Line (D & " " & Evc_Tunnel_Scenario.DMI_Part & " "
                               & Evc_Tunnel_Scenario.JRU_Part & " "
                               & Evc_Tunnel_Scenario.Rest_Part);
         exit when Evc_Tunnel_Scenario.Stopped;
      end loop;
      Ada.Text_IO.Put_Line ("dmi " & Evc_Tunnel_Scenario.DMI_Digest);
   end Direct;

   procedure Read_Script (Name : String) is
      F : Ada.Text_IO.File_Type;
   begin
      Ada.Text_IO.Open (F, Ada.Text_IO.In_File, Name);
      while not Ada.Text_IO.End_Of_File (F) loop
         declare
            Line  : constant String := Ada.Text_IO.Get_Line (F);
            Space : Natural := Line'First;
         begin
            while Space <= Line'Last and then Line (Space) /= ' ' loop
               Space := Space + 1;
            end loop;
            declare
               Hex : constant String := Line (Space + 1 .. Line'Last);
               Frame : Ada.Streams.Stream_Element_Array
                 (1 .. Ada.Streams.Stream_Element_Offset (Hex'Length / 2));
            begin
               for I in Frame'Range loop
                  Frame (I) := Ada.Streams.Stream_Element'Value
                    ("16#" & Hex (Hex'First + 2 * (Natural (I) - 1)
                                  .. Hex'First + 2 * (Natural (I) - 1) + 1)
                     & "#");
               end loop;
               Evc_Tunnel_Scenario.Script_Add
                 (Natural'Value (Line (Line'First .. Space - 1)), Frame);
            end;
         end;
      end loop;
      Ada.Text_IO.Close (F);
   end Read_Script;

begin
   if Mode in "--direct-script" | "--direct-l2-script" then
      Read_Script (Ada.Command_Line.Argument (2));
   end if;
   if Mode in "--direct" | "--direct-l2" | "--direct-hello"
                   | "--direct-l2-hello" | "--direct-script"
                   | "--direct-l2-script"
   then
      Direct (Radio => Mode in "--direct-l2" | "--direct-l2-hello"
                               | "--direct-l2-script",
              Hello => Mode in "--direct-hello" | "--direct-l2-hello");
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
