--  ETCS on-board on the bench, host test
--  The tunnel against the golden: the bench's scenario (Evc_Tunnel_
--  Scenario) run on the environment of sim/ with the proxy of EVC_Core
--  (ports/bench/pc, project ports/bench/bench_pc.gpr), the on-board
--  being obj/evc_tunnel_board behind a byte pipe, in lock-step (a turn
--  each way per cycle). Checked:
--
--  1. the digest of the on-board's DMI frames of the golden's cycles is
--     test/golden/evc/bench_onboard.sha256;
--  2. every cycle, what the environment saw of the on-board (the DMI
--     frames, the juridical records, the train interface's commands, the
--     bench's state) is what it saw with the on-board in its own process
--     (evc_tunnel_board --direct), to the stop in front of the EOA;
--  3. the same with the pipe cut into pieces of 1 to 23 bytes both ways
--     (records split across reads);
--  4. the board's side: a damaged image leaves the on-board failed, an
--     accepted one is the configuration, records it cannot take are
--     dropped and counted and the next ones still acted on.
--
--  Printed: the records and bytes each way per cycle, mean and maximum.
--  The two programs are two processes because the proxy is a package
--  EVC_Core: it and the on-board's own cannot be in one program.

with Ada.Command_Line;
with Ada.Directories;
with Ada.Text_IO;      use Ada.Text_IO;
with Bench_PC_Link;
with Bench_Tunnel;
with EVC_Bytes;
with EVC_Config;
with EVC_Core;
with Evc_Tunnel_Scenario;
with GNAT.Expect;
with GNAT.OS_Lib;
with Interfaces;

procedure Evc_Tunnel_Test is

   package Scn renames Evc_Tunnel_Scenario;
   use type EVC_Bytes.Byte;
   use type EVC_Config.Config_T;
   use type Interfaces.Unsigned_16;
   use type Interfaces.Unsigned_32;
   use type Interfaces.Unsigned_64;

   Board : constant String :=
     Ada.Directories.Containing_Directory (Ada.Command_Line.Command_Name)
     & "/evc_tunnel_board";
   Golden_File : constant String := "test/golden/evc/bench_onboard.sha256";

   Checks, Failures : Natural := 0;

   procedure Check (OK : Boolean; What : String) is
   begin
      Checks := Checks + 1;
      if not OK then
         Failures := Failures + 1;
         Put_Line ("FAILED: " & What);
      end if;
   end Check;

   function Img (N : Natural) return String is
      S : constant String := Natural'Image (N);
   begin
      return S (S'First + 1 .. S'Last);
   end Img;

   --  The reference: the cycles' digests of the direct run
   Direct      : array (1 .. Scn.Max_Cycles) of Scn.Digest_T :=
     (others => (others => ' '));
   Direct_N    : Natural := 0;
   Direct_DMI  : Scn.Digest_T := (others => ' ');
   Golden      : Scn.Digest_T := (others => ' ');

   procedure Run_Direct (Radio : Boolean) is
      Status : aliased Integer;
      Args   : GNAT.OS_Lib.Argument_List_Access :=
        new GNAT.OS_Lib.Argument_List'
          (1 => new String'(if Radio then "--direct-l2" else "--direct"));
      Output : constant String :=
        GNAT.Expect.Get_Command_Output (Board, Args.all, "", Status'Access);
      Pos    : Natural := Output'First;
      Line_End : Natural;
   begin
      GNAT.OS_Lib.Free (Args);
      Direct_N := 0;
      while Pos <= Output'Last loop
         Line_End := Pos;
         while Line_End <= Output'Last and then Output (Line_End) /= ASCII.LF
         loop
            Line_End := Line_End + 1;
         end loop;
         declare
            Line : constant String := Output (Pos .. Line_End - 1);
         begin
            if Line'Length = 68 and then Line (Line'First .. Line'First + 3)
                                           = "dmi "
            then
               Direct_DMI := Line (Line'First + 4 .. Line'Last);
            elsif Line'Length = 64 and then Direct_N < Direct'Last then
               Direct_N := Direct_N + 1;
               Direct (Direct_N) := Line;
            end if;
         end;
         Pos := Line_End + 1;
      end loop;
      Check (Status = 0 and then Direct_N > Scn.Golden_Cycles,
             "the direct run of " & Board & " gave" & Direct_N'Image
             & " cycles, exit status" & Status'Image);
   end Run_Direct;

   procedure Read_Golden is
      F : File_Type;
   begin
      Open (F, In_File, Golden_File);
      declare
         Line : constant String := Get_Line (F);
      begin
         if Line'Length >= 64 then
            Golden := Line (Line'First .. Line'First + 63);
         end if;
      end;
      Close (F);
   end Read_Golden;

   procedure Mean_Max (What : String; Total, Max, Turns : Natural) is
   begin
      Put_Line ("  " & What & " per cycle: mean "
                & Img (Total / Natural'Max (Turns, 1)) & "."
                & Img (Total * 10 / Natural'Max (Turns, 1) mod 10)
                & ", max " & Img (Max));
   end Mean_Max;

   procedure Run_Tunnel (Pieces : Boolean; Radio : Boolean := False) is
      Name : constant String :=
        (if Radio then "tunnel in level 2"
         elsif Pieces then "tunnel in pieces" else "tunnel");
      D        : Scn.Digest_T;
      Cycles   : Natural := 0;
      First_Bad : Natural := 0;
   begin
      Bench_PC_Link.Start (Board, (if Pieces then "--pieces" else ""),
                           Pieces);
      Check (Bench_PC_Link.Running, Name & ": " & Board & " started");
      EVC_Core.Reset_Counts;
      Scn.Start (Radio);
      for K in 1 .. Scn.Max_Cycles loop
         Scn.Cycle (K, D);
         Cycles := K;
         if First_Bad = 0 and then (K > Direct_N or else D /= Direct (K))
         then
            First_Bad := K;
         end if;
         exit when Scn.Stopped or else EVC_Core.Counts.Lost;
      end loop;
      declare
         C : constant EVC_Core.Counts_T := EVC_Core.Counts;
      begin
         if Radio then
            Check (Scn.RTM_Taken > 0,
                   Name & ": the RBC took the on-board's messages ("
                   & Img (Scn.RTM_Taken) & ")");
         else
            Check (Scn.DMI_Digest = Golden,
                   Name & ": the DMI frames' digest " & Scn.DMI_Digest
                   & " is the golden " & Golden);
         end if;
         Check (First_Bad = 0 and then Cycles = Direct_N,
                Name & ": every cycle as the direct run (first differing"
                & First_Bad'Image & ";" & Cycles'Image & " cycles against"
                & Direct_N'Image & ")");
         Check (not C.Lost and then C.Dropped = 0
                and then C.Board_Dropped = 0
                and then C.Turns = Cycles,
                Name & ": a turn a cycle, nothing dropped or lost (turns"
                & C.Turns'Image & ", dropped" & C.Dropped'Image & " and"
                & C.Board_Dropped'Image & ")");
         Put_Line ("  " & Name & ":" & Cycles'Image & " cycles,"
                   & C.Turns'Image & " turns"
                   & (if Radio then "," & Scn.RTM_Taken'Image
                      & " messages to the RBC"
                      elsif Scn.DMI_Digest = Golden
                      then ", DMI digest = golden"
                      else ", DMI digest /= golden"));
         if not Pieces then
            Mean_Max ("records PC to board", C.Records_Out,
                      C.Max_Records_Out, C.Turns);
            Mean_Max ("bytes PC to board", C.Bytes_Out,
                      C.Max_Bytes_Out, C.Turns);
            Mean_Max ("records board to PC", C.Records_In,
                      C.Max_Records_In, C.Turns);
            Mean_Max ("bytes board to PC", C.Bytes_In,
                      C.Max_Bytes_In, C.Turns);
         end if;
      end;
      Bench_PC_Link.Stop;
   end Run_Tunnel;

   --  The board's side alone: the image, the records it drops
   procedure Run_Board is
      use Bench_Tunnel;
      Good    : constant EVC_Config.Image_T :=
        EVC_Config.Encode (EVC_Config.Default);
      Damaged : EVC_Config.Image_T := Good;
      S       : Status_Record_T;
   begin
      Damaged (Damaged'Last) := Damaged (Damaged'Last) xor 16#5A#;

      --  a damaged image: failed at once, and at the first cycle after
      --  the power-up
      Bench_PC_Link.Start (Board, "", False);
      EVC_Core.Configure (EVC_Bytes.Byte_Array (Damaged));
      S := EVC_Core.Board_Status;
      Check (S.Failed
             and then S.Config_Status
                      /= EVC_Config.Status_T'Pos (EVC_Config.Accepted),
             "board: a damaged image leaves the on-board failed");
      EVC_Core.Initialise;
      EVC_Core.Tick (100);
      Check (EVC_Core.Failed,
             "board: failed again at the first cycle after Initialise");
      Bench_PC_Link.Stop;

      --  an accepted image, then records the board cannot take
      Bench_PC_Link.Start (Board, "--pieces", True);
      EVC_Core.Configure (EVC_Bytes.Byte_Array (Good));
      S := EVC_Core.Board_Status;
      Check (not S.Failed and then S.Loaded
             and then S.Config_Status
                      = EVC_Config.Status_T'Pos (EVC_Config.Accepted)
             and then EVC_Core.Configuration = EVC_Config.Default,
             "board: an accepted image is the configuration");
      EVC_Core.Send_Raw (16#7F#, (1 .. 5 => 1));
      EVC_Core.Send_Raw (Tick, (1 .. 2 => 0));
      EVC_Core.Send_Raw (EVC_Bytes.Byte (0), (1 .. 5_000 => 16#14#));
      EVC_Core.Initialise;
      EVC_Core.Tick (100);
      S := EVC_Core.Board_Status;
      Check (S.Dropped = 3 and then not S.Failed and then S.Time_Ms = 100,
             "board: three records dropped and counted (" & S.Dropped'Image
             & "), the cycle after them run (time" & S.Time_Ms'Image & ")");
      Bench_PC_Link.Stop;
   end Run_Board;

   --  The reader on any bytes: no exception, every record taken or
   --  dropped
   procedure Run_Reader is
      use Bench_Tunnel;
      P        : Parser_T;
      Seed     : Interfaces.Unsigned_32 := 16#2545_F491#;
      Complete : Boolean;
      B        : EVC_Bytes.Byte;
   begin
      for From in Direction_T loop
         P := (others => <>);
         for N in 1 .. 2_000_000 loop
            Seed := Seed xor Interfaces.Shift_Left (Seed, 13);
            Seed := Seed xor Interfaces.Shift_Right (Seed, 17);
            Seed := Seed xor Interfaces.Shift_Left (Seed, 5);
            --  short lengths often: the high byte of a header mostly 0
            B := EVC_Bytes.Byte (Seed and 16#FF#);
            if P.Got = 2 and then Seed mod 4 /= 0 then
               B := 0;
            end if;
            Push (P, From, B, Complete);
         end loop;
         Check (P.Records > 0 and then P.Dropped > 0,
                "reader " & From'Image & ": on random bytes"
                & P.Records'Image & " records taken,"
                & P.Dropped'Image & " dropped, no exception");
      end loop;
   end Run_Reader;

begin
   Read_Golden;
   Run_Reader;
   Run_Direct (Radio => False);
   Check (Direct_DMI = Golden,
          "direct: the DMI frames' digest is the golden");
   Run_Tunnel (Pieces => False);
   Run_Tunnel (Pieces => True);
   Run_Direct (Radio => True);
   Run_Tunnel (Pieces => False, Radio => True);
   Run_Board;
   Put_Line ("evc_tunnel_test:" & Checks'Image & " checks,"
             & Failures'Image & " failed");
   if Failures > 0 then
      Ada.Command_Line.Set_Exit_Status (Ada.Command_Line.Failure);
   end if;
end Evc_Tunnel_Test;
