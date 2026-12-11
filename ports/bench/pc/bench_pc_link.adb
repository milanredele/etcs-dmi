--  ETCS on-board on the bench, the PC's side
--  The pipe of the tunnel on the PC: implementation (GNAT.Expect for the
--  process and its pipes, GNAT.OS_Lib for the bytes).

with Bench_Join_PC;
with GNAT.Expect;
with GNAT.OS_Lib;

package body Bench_PC_Link is

   Process  : GNAT.Expect.Process_Descriptor;
   Started  : Boolean := False;
   Broken   : Boolean := False;
   In_Piece : Boolean := False;

   --  The sizes of the pieces: 1 .. 19, a fixed sequence
   Seed : Natural := 3;
   function Piece return Positive is
   begin
      Seed := (Seed * 1_103 + 12_345) mod 65_536;
      return 1 + Seed mod 19;
   end Piece;

   procedure Start (Program : String; Argument : String; Pieces : Boolean)
   is
      Args : GNAT.OS_Lib.Argument_List_Access :=
        (if Argument = ""
         then new GNAT.OS_Lib.Argument_List (1 .. 0)
         else new GNAT.OS_Lib.Argument_List'(1 => new String'(Argument)));
   begin
      In_Piece := Pieces;
      Broken := False;
      GNAT.Expect.Non_Blocking_Spawn
        (Process, Program, Args.all, Buffer_Size => 0, Err_To_Out => False);
      GNAT.OS_Lib.Free (Args);
      Started := True;
   exception
      when GNAT.Expect.Invalid_Process =>
         GNAT.OS_Lib.Free (Args);
         Started := False;
         Broken := True;
   end Start;

   procedure Send (Data : EVC_Bytes.Byte_Array) is
      Pos : Natural := Data'First;
      N, Written : Integer;
   begin
      if Bench_Join_PC.Active then
         Bench_Join_PC.Send (Data);
         return;
      end if;
      while Started and then not Broken and then Pos <= Data'Last loop
         N := Data'Last - Pos + 1;
         if In_Piece then
            N := Integer'Min (N, Piece);
         end if;
         Written := GNAT.OS_Lib.Write
           (GNAT.Expect.Get_Input_Fd (Process), Data (Pos)'Address, N);
         if Written <= 0 then
            Broken := True;
         else
            Pos := Pos + Written;
         end if;
      end loop;
   end Send;

   procedure Receive (Data : out EVC_Bytes.Byte_Array; Last : out Natural)
   is
      Got : Integer;
   begin
      if Bench_Join_PC.Active then
         Bench_Join_PC.Receive (Data, Last);
         return;
      end if;
      Data := (others => 0);
      Last := Data'First - 1;
      if not Started or else Broken or else Data'Length = 0 then
         return;
      end if;
      Got := GNAT.OS_Lib.Read
        (GNAT.Expect.Get_Output_Fd (Process), Data (Data'First)'Address,
         (if In_Piece then Integer'Min (Data'Length, Piece)
          else Data'Length));
      if Got <= 0 then
         Broken := True;
      else
         Last := Data'First + Got - 1;
      end if;
   end Receive;

   procedure Stop is
      Status : Integer;
   begin
      Bench_Join_PC.Stop;
      if Started then
         GNAT.Expect.Close (Process, Status);
         Started := False;
      end if;
   end Stop;

   function Running return Boolean is
     (Bench_Join_PC.Active or else (Started and then not Broken));

end Bench_PC_Link;
