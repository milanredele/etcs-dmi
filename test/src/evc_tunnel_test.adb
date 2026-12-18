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
--     dropped and counted and the next ones still acted on;
--  5. the joined bench (the board, the PC, the DMIs of two cabs as
--     boxes on an Ethernet in memory, Bench_Join_PC): the references
--     below Run_Join, the two cabs and the dark screen, the driver's
--     isolation from a DMI whose cab is not active, the kept data and
--     the start's kind, the faults of the segment.
--
--  UPDATE=1 records the joined run's reference
--  (test/golden/evc/bench_joined.sha256) instead of comparing it.
--  Printed: the records and bytes each way per cycle, mean and maximum.
--  The two programs are two processes because the proxy is a package
--  EVC_Core: it and the on-board's own cannot be in one program.

with Ada.Command_Line;
with Ada.Directories;
with Ada.Environment_Variables;
with Ada.Streams;
with Ada.Text_IO;      use Ada.Text_IO;
with Bench_Join_PC;
with Bench_PC_Link;
with Bench_Tunnel;
with EVC_Bytes;
with EVC_Config;
with EVC_Core;
with EVC_Modes;
with EVC_Retained;
with Evc_Tunnel_Scenario;
with GNAT.Expect;
with GNAT.OS_Lib;
with GNAT.SHA256;
with Sim_Onboard_Env;
with Sim_Vehicle;
with Interfaces;

procedure Evc_Tunnel_Test is

   package Scn renames Evc_Tunnel_Scenario;
   use type EVC_Bytes.Byte;
   use type EVC_Bytes.Byte_Array;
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
   type Digests_T is array (1 .. Scn.Max_Cycles) of Scn.Digest_T;
   Direct      : Digests_T := (others => (others => ' '));
   Direct_D    : Digests_T := (others => (others => ' '));
   Direct_J    : Digests_T := (others => (others => ' '));
   Direct_R    : Digests_T := (others => (others => ' '));
   Direct_N    : Natural := 0;
   Direct_DMI  : Scn.Digest_T := (others => ' ');
   Golden      : Scn.Digest_T := (others => ' ');

   procedure Run_Direct (Radio : Boolean; Script : String := "") is
      Status : aliased Integer;
      Args   : GNAT.OS_Lib.Argument_List_Access :=
        (if Script = ""
         then new GNAT.OS_Lib.Argument_List'
           (1 => new String'(if Radio then "--direct-l2" else "--direct"))
         else new GNAT.OS_Lib.Argument_List'
           (new String'(if Radio then "--direct-l2-script"
                        else "--direct-script"),
            new String'(Script)));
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
            elsif Line'Length = 259 and then Direct_N < Direct'Last then
               Direct_N := Direct_N + 1;
               Direct (Direct_N) := Line (Line'First .. Line'First + 63);
               Direct_D (Direct_N) :=
                 Line (Line'First + 65 .. Line'First + 128);
               Direct_J (Direct_N) :=
                 Line (Line'First + 130 .. Line'First + 193);
               Direct_R (Direct_N) :=
                 Line (Line'First + 195 .. Line'First + 258);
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

   --  The check of the image of the golden's configuration
   Default_Image : constant EVC_Bytes.Byte_Array :=
     EVC_Bytes.Byte_Array (EVC_Config.Encode (EVC_Config.Default));
   Default_Check : constant Interfaces.Unsigned_32 :=
     EVC_Config.CRC_32
       (Default_Image (Default_Image'First .. Default_Image'Last - 4));

   --  The kept data's image a board's installation writes into both
   --  copies: a new on-board at a power-up
   function Installed return EVC_Bytes.Byte_Array is
      I : EVC_Retained.Image_T;
   begin
      EVC_Retained.Installation_Image (I);
      return EVC_Bytes.Byte_Array (I);
   end Installed;

   --  Fault: a test switch of the board's side (--drop-rtm, ...): the run
   --  is a negative control, to its first turn whose outputs differ from
   --  the board's check
   procedure Run_Tunnel (Pieces : Boolean; Radio : Boolean := False;
                         Fault : String := "") is
      Name : constant String :=
        (if Fault /= "" then "tunnel " & Fault
         elsif Radio then "tunnel in level 2"
         elsif Pieces then "tunnel in pieces" else "tunnel");
      D        : Scn.Digest_T;
      Cycles   : Natural := 0;
      First_Bad : Natural := 0;
   begin
      Bench_PC_Link.Start
        (Board,
         (if Fault /= "" then Fault elsif Pieces then "--pieces" else ""),
         Pieces);
      Check (Bench_PC_Link.Running, Name & ": " & Board & " started");
      Scn.Start (Radio);
      --  the turns of the power-up (the image, the configuration read,
      --  the status after it) apart
      Check (not EVC_Core.Board_Status.Failed,
             Name & ": the board started on the golden's image");
      EVC_Core.Reset_Counts;
      for K in 1 .. Scn.Max_Cycles loop
         Scn.Cycle (K, D);
         Cycles := K;
         if First_Bad = 0 and then (K > Direct_N or else D /= Direct (K))
         then
            First_Bad := K;
         end if;
         exit when Scn.Stopped or else EVC_Core.Counts.Lost
           or else (Fault /= "" and then EVC_Core.Counts.Outputs_Mismatch > 0);
      end loop;
      if Fault /= "" then
         Check (EVC_Core.Counts.Outputs_Mismatch > 0,
                Name & ": the outputs' check fails (turn"
                & EVC_Core.Counts.First_Mismatch'Image & ")");
         Put_Line ("  " & Name & ": the outputs' check failed at turn"
                   & EVC_Core.Counts.First_Mismatch'Image
                   & ", as it must");
         Bench_PC_Link.Stop;
         return;
      end if;
      declare
         C : constant EVC_Core.Counts_T := EVC_Core.Counts;
      begin
         Check (C.Outputs_Mismatch = 0 and then C.Image_Mismatch = 0
                and then EVC_Core.Board_Status.Image_Check = Default_Check,
                Name & ": every output record of every port as the board"
                & " sent it, every cycle; the image the board runs on"
                & " mirrored (outputs differing" & C.Outputs_Mismatch'Image
                & ", images" & C.Image_Mismatch'Image & ")");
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


   --  The joined bench: the board, the PC and the DMIs of the cabs A and
   --  B as three kinds of boxes on one Ethernet segment in memory
   --  (Bench_Join_PC), the tunnel in pieces over UDP, the DMI on its own
   --  link. Its references: the board's log of the frames it handed to
   --  the on-board against what each DMI's box logged it sent (the truth
   --  at the other end); the direct run given the board's log, at the
   --  same cycles; against the plain direct run (the golden's), every
   --  cycle's other ports equal, the DMI frames and the juridical records
   --  differing only in the cycle after a frame the box sent of its own;
   --  and the joined run's own digests, test/golden/evc/bench_joined
   Join_Board : constant String :=
     Ada.Directories.Containing_Directory (Ada.Command_Line.Command_Name)
     & "/evc_join_board";
   Join_DMI   : constant String :=
     Ada.Directories.Containing_Directory (Ada.Command_Line.Command_Name)
     & "/evc_join_dmi";
   Script_File : constant String := "obj/evc_tunnel_join_script.txt";

   --  The bench's bound on the wait for the board's status: runs of the
   --  segment in memory (in lock-step a quiet segment brings nothing
   --  more; on a real line a time)
   Status_Polls : constant := 2;

   Joined, Joined_D, Joined_J, Joined_R : Digests_T :=
     (others => (others => ' '));
   Joined_N : Natural := 0;

   function Hex (B : EVC_Bytes.Byte_Array) return String is
      Hex_Digits : constant String := "0123456789abcdef";
      S : String (1 .. 2 * B'Length);
   begin
      for I in B'Range loop
         S (2 * (I - B'First) + 1) := Hex_Digits (Natural (B (I)) / 16 + 1);
         S (2 * (I - B'First) + 2) := Hex_Digits (Natural (B (I)) mod 16 + 1);
      end loop;
      return S;
   end Hex;

   procedure Write_Script is
      F : File_Type;
   begin
      Create (F, Out_File, Script_File);
      for I in 1 .. Bench_Join_PC.Log_Count loop
         Put_Line (F, Img (Bench_Join_PC.Log_Cycle (I)) & " "
                   & Hex (Bench_Join_PC.Log_Frame (I)));
      end loop;
      Close (F);
   end Write_Script;

   function Is_Hello (I : Positive) return Boolean is
     (Bench_Join_PC.Log_Frame (I)'Length = 5
      and then Bench_Join_PC.Log_Frame (I) (1) = 16#43#);

   function Is_Isolation (F : EVC_Bytes.Byte_Array) return Boolean is
     (F'Length > 5 and then F (F'First) = 16#40#
      and then F (F'First + 5) = 20);

   --  The desk's isolation key down and up (MSG_DESK_INPUT, input 2)
   Key_Down : constant EVC_Bytes.Byte_Array := (16#52#, 2, 0, 0, 0, 2, 1);
   Key_Up   : constant EVC_Bytes.Byte_Array := (16#52#, 2, 0, 0, 0, 2, 0);

   --  The active cab after each cycle of the joined run in hand (the
   --  board's status, EVC_Position.Cab_T'Pos; 0: before the first cycle)
   Cab_At : array (0 .. Scn.Max_Cycles) of EVC_Bytes.Byte :=
     (others => 0);

   function Cab_Of (D : Bench_Join_PC.DMI_T) return EVC_Bytes.Byte is
     (Bench_Join_PC.DMI_T'Pos (D) + 1);

   --  The board's log against the boxes' own logs (the truth taken at
   --  the other end): every frame a DMI's box sent while its cab was
   --  active (the cab after the cycles run when it sent) and every
   --  isolation it sent was handed to the on-board once, in order,
   --  before the same cycle, and nothing else was
   procedure Compare_Handed (Expected, Bad, First_Bad : out Natural) is
      use Bench_Join_PC;
      Pos : array (DMI_T) of Natural := (others => 0);
   begin
      Expected := 0;
      Bad := 0;
      First_Bad := 0;
      for I in 1 .. Entries (Box_Log) loop
         declare
            D : constant DMI_T := DMI (Box_Log, I);
            C : constant Natural := Cycle (Box_Log, I);
            K : Natural := Pos (D) + 1;
         begin
            if (C <= Cab_At'Last and then Cab_At (C) = Cab_Of (D))
              or else Is_Isolation (Logged (Box_Log, I))
            then
               Expected := Expected + 1;
               while K <= Entries (Board_Log) and then DMI (Board_Log, K) /= D loop
                  K := K + 1;
               end loop;
               if K > Entries (Board_Log)
                 or else Logged (Board_Log, K) /= Logged (Box_Log, I)
                 or else Cycle (Board_Log, K) /= C
               then
                  Bad := Bad + 1;
                  if First_Bad = 0 then
                     First_Bad := I;
                  end if;
               end if;
               Pos (D) := K;
            end if;
         end;
      end loop;
   end Compare_Handed;

   --  The frames the boxes sent and the board did not hand on as they
   --  should, or handed on beyond them
   function Handed_Wrong return Natural is
      Expected, Bad, First_Bad : Natural;
   begin
      Compare_Handed (Expected, Bad, First_Bad);
      return Bad + abs (Expected - Bench_Join_PC.Entries
                                     (Bench_Join_PC.Board_Log));
   end Handed_Wrong;

   procedure Check_Handed (Name : String) is
      use Bench_Join_PC;
      Expected, Bad, First_Bad : Natural;
   begin
      Compare_Handed (Expected, Bad, First_Bad);
      Check (Bad = 0 and then Expected = Entries (Board_Log),
             Name & ": every frame a DMI's box sent while its cab was"
             & " active, and every isolation, handed to the on-board once,"
             & " in order, before the same cycle, nothing else (sent"
             & Entries (Box_Log)'Image & ", expected" & Expected'Image
             & ", handed" & Entries (Board_Log)'Image & ", wrong" & Bad'Image
             & ", the first at the box's entry" & First_Bad'Image & ")");
   end Check_Handed;

   --  The second reference (test/golden/evc/bench_joined.sha256): per
   --  level a line "<level> <cycles> <DMI> <JRU> <rest>", each a SHA-256
   --  over the joined run's digests of that part per cycle; recorded with
   --  UPDATE=1, compared on every other run
   Joined_File  : constant String := "test/golden/evc/bench_joined.sha256";
   Joined_Lines : array (Boolean) of String (1 .. 206) :=
     (others => (others => ' '));
   Joined_Ref   : array (Boolean) of String (1 .. 206) :=
     (others => (others => ' '));
   Updating     : constant Boolean :=
     Ada.Environment_Variables.Value ("UPDATE", "") = "1";

   procedure Read_Joined_Golden is
      F : File_Type;
   begin
      if not Ada.Directories.Exists (Joined_File) then
         return;
      end if;
      Open (F, In_File, Joined_File);
      for Radio in Boolean loop
         exit when End_Of_File (F);
         declare
            L : constant String := Get_Line (F);
         begin
            if L'Length = Joined_Ref (Radio)'Length then
               Joined_Ref (Radio) := L;
            end if;
         end;
      end loop;
      Close (F);
   end Read_Joined_Golden;

   procedure Write_Joined_Golden is
      F : File_Type;
   begin
      Create (F, Out_File, Joined_File);
      for Radio in Boolean loop
         Put_Line (F, Joined_Lines (Radio));
      end loop;
      Close (F);
   end Write_Joined_Golden;

   function Fold (D : Digests_T; N : Natural) return Scn.Digest_T is
      Ctx : GNAT.SHA256.Context := GNAT.SHA256.Initial_Context;
   begin
      for K in 1 .. N loop
         GNAT.SHA256.Update (Ctx, D (K));
      end loop;
      return GNAT.SHA256.Digest (Ctx);
   end Fold;

   procedure Run_Join (Radio : Boolean) is
      use type Bench_Join_PC.DMI_T;
      Name   : constant String :=
        (if Radio then "joined in level 2" else "joined");
      D      : Scn.Digest_T;
      Differ : Natural := 0;
      Outside : Natural := 0;
      Not_DJ : Natural := 0;
      Rest_Differ : Natural := 0;
      Own_N  : Natural := 0;
      Plain_N : Natural;
      Plain, Plain_D, Plain_J, Plain_R : Digests_T;
      C      : EVC_Core.Counts_T;
      B      : Bench_Join_PC.Board_State_T;
      SA, SB : Bench_Join_PC.DMI_State_T;
      --  the cycles after which a frame of the DMI box's own (sent by
      --  the box, not the driver's) was handed to the on-board
      Own_After : array (0 .. Scn.Max_Cycles) of Boolean :=
        (others => False);
   begin
      EVC_Core.Set_Kept_Copy (1, Installed);
      EVC_Core.Set_Kept_Copy (2, Installed);
      EVC_Core.Set_Driver_DMI (Bench_Join_PC.A);
      EVC_Core.Reset_Transport;
      Bench_Join_PC.Start (Join_Board, Join_DMI, Status_Polls);
      SA := Bench_Join_PC.DMI_State (Bench_Join_PC.A);
      SB := Bench_Join_PC.DMI_State (Bench_Join_PC.B);
      B := Bench_Join_PC.Board_State;
      Check (SA.Accepted = 0 and then SB.Accepted = 0
             and then not SA.Dark and then not SB.Dark
             and then B.Dark_A = 0 and then B.Dark_B = 0
             and then Bench_Join_PC.Entries (Bench_Join_PC.Board_Log) = 0
             and then Bench_Join_PC.Entries (Bench_Join_PC.Box_Log) = 0,
             Name & ": at the board's start nothing to the DMIs (accepted"
             & SA.Accepted'Image & SB.Accepted'Image & ", dark screens"
             & B.Dark_A'Image & B.Dark_B'Image & "), nothing from them ("
             & Img (Bench_Join_PC.Entries (Bench_Join_PC.Box_Log))
             & " frames: a box sends nothing before it took a frame)");
      Scn.Start (Radio);
      Check (not EVC_Core.Board_Status.Failed,
             Name & ": the board started on the golden's image");
      Check (EVC_Core.Board_Status.Cab = 0,
             Name & ": after Initialise, before the first cycle, no cab"
             & " active (EVC_Position.Active_Cab: no desk input read yet)");
      EVC_Core.Reset_Counts;
      Joined_N := 0;
      Cab_At := (others => 0);
      for K in 1 .. Scn.Max_Cycles loop
         Scn.Cycle (K, D);
         Joined_N := K;
         Joined (K) := D;
         Joined_D (K) := Scn.DMI_Part;
         Joined_J (K) := Scn.JRU_Part;
         Joined_R (K) := Scn.Rest_Part;
         Cab_At (K) := EVC_Core.Board_Status.Cab;
         if K = 1 then
            SA := Bench_Join_PC.DMI_State (Bench_Join_PC.A);
            SB := Bench_Join_PC.DMI_State (Bench_Join_PC.B);
            B := Bench_Join_PC.Board_State;
            Check (Cab_At (1) = 1 and then SA.Started and then SB.Started
                   and then not SA.Dark and then SB.Dark
                   and then B.Dark_A = 0 and then B.Dark_B = 1,
                   Name & ": after the first cycle the DMI of the active cab"
                   & " A took the picture, that of B the dark screen, each"
                   & " its first frame of the run (started "
                   & SA.Started'Image & " " & SB.Started'Image
                   & ", dark " & SA.Dark'Image & " " & SB.Dark'Image
                   & ", dark screens" & B.Dark_A'Image & B.Dark_B'Image
                   & ")");
         end if;
         exit when Scn.Stopped or else EVC_Core.Counts.Lost;
      end loop;
      C := EVC_Core.Counts;
      B := Bench_Join_PC.Board_State;
      Check (not C.Lost and then C.Outputs_Mismatch = 0
             and then C.Turns = Joined_N and then C.Dropped = 0
             and then C.Kept_Taken = Joined_N,
             Name & ": a turn a cycle, every record the board sent, a kept"
             & " image a cycle (turns" & C.Turns'Image & ", kept"
             & C.Kept_Taken'Image & ", lost " & C.Lost'Image & ") "
             & Bench_Join_PC.Reason);
      Check_Handed (Name);
      --  the box's own frames: those of the driver's DMI box's log that
      --  are not, in order, the driver's actions the PC gave it
      declare
         use Bench_Join_PC;
         J : Natural := 1;
      begin
         for I in 1 .. Entries (Box_Log) loop
            if DMI (Box_Log, I) = A then
               if J <= Entries (Driver_Log)
                 and then Logged (Driver_Log, J) = Logged (Box_Log, I)
               then
                  J := J + 1;
               elsif Cycle (Box_Log, I) in Own_After'Range
                 and then Cab_At (Cycle (Box_Log, I)) = 1
               then
                  Own_After (Cycle (Box_Log, I)) := True;
                  Own_N := Own_N + 1;
               end if;
            end if;
         end loop;
         Check (J = Entries (Driver_Log) + 1,
                Name & ": every driver's action the PC gave the DMI box"
                & " is in the box's log, in order (" & Img (J - 1) & " of"
                & Entries (Driver_Log)'Image & ")");
      end;
      Write_Script;
      --  the plain direct run, then the reference with the same inputs
      Plain_N := Direct_N;
      Plain := Direct;
      Plain_D := Direct_D;
      Plain_J := Direct_J;
      Plain_R := Direct_R;
      Run_Direct (Radio, Script_File);
      for K in 1 .. Natural'Min (Joined_N, Direct_N) loop
         if Joined (K) /= Direct (K) then
            Differ := Differ + 1;
         end if;
      end loop;
      Check (Joined_N = Direct_N and then Differ = 0,
             Name & ": every cycle, every port, as the direct run given the"
             & " same frames of the DMI port (" & Img (Joined_N)
             & " cycles against" & Direct_N'Image & ", differing"
             & Differ'Image & ")");
      --  against the plain direct run: a cycle may differ only after a
      --  frame of the box's own handed on (from the boxes' log), and
      --  then in the DMI frames and the juridical records only
      Differ := 0;
      for K in 1 .. Natural'Min (Joined_N, Plain_N) loop
         if Joined_R (K) /= Plain_R (K) then
            Rest_Differ := Rest_Differ + 1;
         end if;
         if Joined (K) /= Plain (K) then
            Differ := Differ + 1;
            if not Own_After (K - 1) then
               Outside := Outside + 1;
            end if;
            if Joined_D (K) = Plain_D (K) and then Joined_J (K) = Plain_J (K)
            then
               Not_DJ := Not_DJ + 1;
            end if;
         end if;
      end loop;
      Check (Joined_N = Plain_N and then Rest_Differ = 0 and then Outside = 0
             and then Not_DJ = 0 and then Own_N > 0,
             Name & ": against the plain direct run the train interface,"
             & " the bench's state and the failure equal every cycle"
             & " (differing" & Rest_Differ'Image & "); a cycle differs"
             & " only in the DMI frames or the juridical records (else"
             & Not_DJ'Image & ") and only after a frame the DMI box sent"
             & " of its own and the board handed on (" & Img (Own_N)
             & " such frames in the box's log;" & Differ'Image
             & " cycles differ," & Outside'Image & " after none)");
      --  the second reference: the joined run's digests per part
      Joined_Lines (Radio) :=
        (if Radio then "level2" else "level1")
        & (1 .. 5 - Img (Joined_N)'Length => ' ') & Img (Joined_N)
        & " " & Fold (Joined_D, Joined_N) & " " & Fold (Joined_J, Joined_N)
        & " " & Fold (Joined_R, Joined_N);
      if not Updating then
         Check (Joined_Lines (Radio) = Joined_Ref (Radio),
                Name & ": the joined run's digests per part and cycle are"
                & " the second reference, " & Joined_File & " (ours "
                & Joined_Lines (Radio) & ")");
      end if;
      Put_Line ("  " & Name & ":" & Joined_N'Image & " cycles; the DMI"
                & " box's own frames handed on" & Own_N'Image
                & "; cycles differing from the plain direct run"
                & Differ'Image
                & (if Radio then ""
                   elsif Scn.DMI_Digest = Golden
                   then "; DMI digest = golden"
                   else "; DMI digest " & Scn.DMI_Digest & " /= golden"));
      Put_Line ("  " & Name & ": per cycle, board to PC "
                & Img (B.Bytes_PC / Natural'Max (B.Cycles, 1))
                & " B in " & Img (B.Pieces_Out / Natural'Max (B.Cycles, 1))
                & "." & Img (B.Pieces_Out * 10 / Natural'Max (B.Cycles, 1)
                              mod 10)
                & " pieces, board to the DMI "
                & Img (B.Bytes_DMI / Natural'Max (B.Cycles, 1)) & " B in "
                & Img (B.Datagrams_DMI) & " datagrams; PC to board "
                & Img (Bench_Join_PC.PC_Pieces_Out) & " pieces; DMI records"
                & " with no cab active" & B.Not_Served'Image
                & "; dark screens to B" & B.Dark_B'Image);
      Bench_Join_PC.Stop;
      --  the plain direct run back for the runs after this one
      Direct_N := Plain_N;
      Direct := Plain;
      Direct_D := Plain_D;
      Direct_J := Plain_J;
      Direct_R := Plain_R;
   end Run_Join;


   --  A fault of the segment on one direction from cycle 6 on: on the
   --  tunnel the turn fails with its reason (Expect in it) and the run
   --  stops; on a DMI's link the link's rules survive it and the run
   --  goes on to its end. A fault from the PC to the board that needs two
   --  pieces in flight (the swap) is put on the power-up turn that gives
   --  the kept copies back (three pieces)
   procedure Run_Fault (Way    : Bench_Join_PC.Way_T;
                        Fault  : Bench_Join_PC.Fault_T;
                        Expect : String) is
      use Bench_Join_PC;
      Name : constant String :=
        "joined, " & Fault_T'Image (Fault) & " on " & Way_T'Image (Way);
      Tunnel : constant Boolean := Way in PC_To_Board | Board_To_PC;
      D : Scn.Digest_T;
      N : Natural := 0;
      Requests : Natural := 0;
      S : DMI_State_T;
      B : Board_State_T;
      R : Bench_Tunnel.Status_Record_T with Unreferenced;
   begin
      EVC_Core.Set_Kept_Copy (1, Installed);
      EVC_Core.Set_Kept_Copy (2, Installed);
      EVC_Core.Reset_Transport;
      Bench_Join_PC.Start (Join_Board, Join_DMI, Status_Polls);
      Scn.Start (False);
      EVC_Core.Reset_Counts;
      Cab_At := (others => 0);
      for K in 1 .. 40 loop
         if K = 6 then
            Inject (Way, Fault, 1);
            if Way = PC_To_Board and then Fault = Swap then
               EVC_Core.Initialise;
               R := EVC_Core.Board_Status;
            end if;
         end if;
         exit when EVC_Core.Counts.Lost;
         Scn.Cycle (K, D);
         N := K;
         exit when EVC_Core.Counts.Lost;
         Cab_At (K) := EVC_Core.Board_Status.Cab;
      end loop;
      if Way = DMI_To_Board then
         --  the boxes' own logs see what the join lost on the way to the
         --  board (a frame dropped, damaged, or overtaken and so stale),
         --  a copy taken once
         Check ((Handed_Wrong > 0) = (Fault /= Double),
                Name & ": the board's log against the boxes' logs: "
                & Img (Handed_Wrong) & " frames sent and not handed on");
      end if;
      S := DMI_State (A);
      B := Board_State;
      for I in 1 .. Log_Count loop
         if Log_Cycle (I) >= 6 and then Is_Hello (I) then
            Requests := Requests + 1;
         end if;
      end loop;
      if Tunnel then
         declare
            Why : constant String := Bench_Join_PC.Reason;
            Found : Boolean := False;
         begin
            for I in Why'First .. Why'Last - Expect'Length + 1 loop
               if Why (I .. I + Expect'Length - 1) = Expect then
                  Found := True;
               end if;
            end loop;
            Check (EVC_Core.Counts.Lost and then N <= 7 and then Found,
                   Name & ": the turn fails, its reason " & Expect
                   & " (cycles" & N'Image & "; " & Why & ")");
            Put_Line ("  " & Name & ": stopped after cycle" & N'Image
                      & ": " & Why);
         end;
      else
         Check (not EVC_Core.Counts.Lost and then N = 40
                and then Fault_Done
                and then (case Fault is
                   when Drop => (if Way = Board_To_DMI
                                 then S.Lost > 0 and then Requests > 0
                                 else B.Lost_A > 0),
                   when Double => (if Way = Board_To_DMI then S.Stale > 0
                                   else B.Stale_A > 0),
                   when Swap => (if Way = Board_To_DMI
                                 then S.Lost > 0 and then S.Stale > 0
                                      and then Requests > 0
                                 else B.Stale_A > 0),
                   when Flip => (if Way = Board_To_DMI
                                 then S.Corrupted > 0 and then Requests > 0
                                 else B.Corrupted_A > 0),
                   when None => True),
                Name & ": survived, the run to its end (cycles" & N'Image
                & "; the DMI: lost" & S.Lost'Image & ", stale"
                & S.Stale'Image & ", corrupted" & S.Corrupted'Image
                & ", requests for the picture handed on" & Requests'Image
                & "; the board's end: lost" & B.Lost_A'Image & ", stale"
                & B.Stale_A'Image & ", corrupted" & B.Corrupted_A'Image
                & ")");
         Put_Line ("  " & Name & ": survived (DMI lost" & S.Lost'Image
                   & " stale" & S.Stale'Image & " corrupted"
                   & S.Corrupted'Image & " requests" & Requests'Image
                   & "; board lost" & B.Lost_A'Image & " stale"
                   & B.Stale_A'Image & " corrupted" & B.Corrupted_A'Image
                   & ")");
      end if;
      Bench_Join_PC.Stop;
   end Run_Fault;


   --  The acknowledgement of a brake release with an id the scenario's
   --  driver never sends (Id): a touch told apart in the board's log
   function Touch (Id : EVC_Bytes.Byte) return EVC_Bytes.Byte_Array is
      Ack_Bytes : EVC_Bytes.Byte_Array
        (1 .. Sim_Onboard_Env.Brake_Release_Ack'Length);
   begin
      for I in Ack_Bytes'Range loop
         declare
            use type Ada.Streams.Stream_Element_Offset;
         begin
            Ack_Bytes (I) := EVC_Bytes.Byte (Sim_Onboard_Env.Brake_Release_Ack
              (Sim_Onboard_Env.Brake_Release_Ack'First
               + Ada.Streams.Stream_Element_Offset (I - 1)));
         end;
      end loop;
      Ack_Bytes (8) := Id;
      return Ack_Bytes;
   end Touch;

   --  The frames of the picture a DMI took: all but the announcement and
   --  the dark screens
   function Pictures (D : Bench_Join_PC.DMI_T) return Natural is
     (Bench_Join_PC.DMI_State (D).Shown
      - Bench_Join_PC.Shown_Of_Type (D, 16#13#)
      - Bench_Join_PC.Shown_Of_Type (D, 16#43#));

   function Handed (F : EVC_Bytes.Byte_Array; From : Natural)
     return Natural
   is
      use Bench_Join_PC;
   begin
      for I in 1 .. Entries (Board_Log) loop
         if Cycle (Board_Log, I) >= From and then Logged (Board_Log, I) = F
         then
            return Cycle (Board_Log, I);
         end if;
      end loop;
      return Natural'Last;
   end Handed;

   --  Two DMIs by the active cab: the scenario in the cab A, then the
   --  desk A closed (cycle 60) and the desk B opened (cycle 65), the
   --  driver moving to the DMI of the cab B; the DMI of A restarted at
   --  cycle 70 while dark, a touch on it at 80, its link cut from 85 to
   --  100
   procedure Run_Two_Cabs is
      use Bench_Join_PC;
      Name    : constant String := "two cabs";
      D       : Scn.Digest_T;
      Closed  : constant := 60;
      Opened  : constant := 65;
      Restart_At : constant := 70;
      Cut_At  : constant := 85;
      Back_At : constant := 100;
      Last    : constant := 110;
      Cab_B_At, Started_At, Picture_At, Lost_A_At, Dark_Again_At :
        Natural := 0;
      Dark_Back_At : Natural := 0;
      A_Dark_Back : Boolean := True;
      Dark_A_At, Light_B_At : Natural := 0;
      Pictures_A_Closed : Natural := 0;
      Both_Dark, Not_Served_Closed : Boolean := True;
      A_Dark_After, B_Dark_Before : Boolean := True;
      Dropped, Dropped_Touch : Natural := 0;
      R       : Bench_Tunnel.Status_Record_T;
      Touch_A : constant EVC_Bytes.Byte_Array := Touch (7);
      Lag_A   : constant EVC_Bytes.Byte_Array := Touch (8);
   begin
      EVC_Core.Set_Kept_Copy (1, Installed);
      EVC_Core.Set_Kept_Copy (2, Installed);
      EVC_Core.Set_Driver_DMI (A);
      EVC_Core.Reset_Transport;
      Bench_Join_PC.Start (Join_Board, Join_DMI, Status_Polls);
      Scn.Start (False);
      Cab_At := (others => 0);
      for K in 1 .. Last loop
         if K = Closed then
            Sim_Onboard_Env.Set_Cab (Sim_Vehicle.No_Cab);
            --  a touch on A before the PC's turn that closes its desk
            Bench_Join_PC.Driver (A, Lag_A);
         elsif K = Opened then
            Sim_Onboard_Env.Set_Cab (Sim_Vehicle.Cab_B);
            EVC_Core.Set_Driver_DMI (B);
         elsif K = Restart_At then
            Restart_DMI (A, Join_DMI);
         elsif K = Cut_At then
            Cut_DMI (A, True);
         elsif K = Back_At then
            Cut_DMI (A, False);
         end if;
         Scn.Cycle (K, D);
         exit when EVC_Core.Counts.Lost;
         R := EVC_Core.Board_Status;
         Cab_At (K) := R.Cab;
         if K = Closed then
            Pictures_A_Closed := Pictures (A);
         end if;
         if K in Closed .. Opened - 1 then
            Both_Dark := Both_Dark and then DMI_State (A).Dark
                         and then DMI_State (B).Dark;
            Not_Served_Closed := Not_Served_Closed
              and then Pictures (A) = Pictures_A_Closed
              and then Pictures (B) = 0;
         end if;
         if K < Opened then
            B_Dark_Before := B_Dark_Before and then DMI_State (B).Dark;
         end if;
         if Dark_A_At = 0 and then K >= Closed and then DMI_State (A).Dark
         then
            Dark_A_At := K;
         end if;
         if K in Closed .. Restart_At - 1
           or else K in Restart_At + 1 .. Cut_At - 1
         then
            A_Dark_After := A_Dark_After and then DMI_State (A).Dark;
         end if;
         if Dark_Again_At = 0 and then K >= Restart_At
           and then DMI_State (A).Dark
         then
            Dark_Again_At := K;
         end if;
         if Dark_Back_At = 0 and then K >= Back_At
           and then DMI_State (A).Dark
         then
            Dark_Back_At := K;
         end if;
         if K in Back_At .. Last then
            A_Dark_Back := A_Dark_Back and then DMI_State (A).Dark;
         end if;
         if Cab_B_At = 0 and then R.Cab = 2 then
            Cab_B_At := K;
         end if;
         if Started_At = 0 and then DMI_State (B).Started then
            Started_At := K;
         end if;
         if Light_B_At = 0 and then K >= Opened
           and then not DMI_State (B).Dark
         then
            Light_B_At := K;
         end if;
         if Picture_At = 0 and then Shown_Of_Type (B, 16#12#) > 0 then
            Picture_At := K;
         end if;
         if Lost_A_At = 0 and then K >= Cut_At
           and then DMI_State (A).Link_Lost
         then
            Lost_A_At := K;
         end if;
         if K = 80 then
            --  a touch on the DMI of the closed desk A
            Dropped := Board_State.Dropped_A;
            Bench_Join_PC.Driver (A, Touch_A);
         elsif K = 81 then
            --  the frames of A dropped since: the touch (the cut from 85
            --  makes the box ask for the picture again, dropped too)
            Dropped_Touch := Board_State.Dropped_A;
         end if;
      end loop;
      Check (Not_Served_Closed and then Both_Dark,
             Name & ": with no desk open neither DMI served (the DMI records"
             & " of those cycles taken by no link,"
             & Board_State.Not_Served'Image & " in all), both dark");
      Check (Dark_A_At = Closed and then A_Dark_After
             and then B_Dark_Before,
             Name & ": the DMI of A dark at once when its desk closes (cycle"
             & Dark_A_At'Image & ") to its link's cut but for its restart;"
             & " the DMI of B dark until its cab is active");
      Check (Cab_B_At = Opened and then Started_At = 1
             and then Light_B_At = Opened
             and then Picture_At in Opened + 1 .. Opened + 12,
             Name & ": the cab B active from cycle" & Cab_B_At'Image
             & ", its DMI started at the first cycle's dark screen (cycle"
             & Started_At'Image & "), its dark screen ended by the picture"
             & " at" & Light_B_At'Image & ", the whole picture after its"
             & " own request at cycle" & Picture_At'Image & " (at most 12)");
      Check (Dark_Again_At = Restart_At,
             Name & ": the DMI of A restarted while dark at cycle"
             & Natural'Image (Restart_At) & ": dark again at cycle"
             & Dark_Again_At'Image & " (the dark screen of that cycle)");
      Check (Lost_A_At in Cut_At + 9 .. Cut_At + 11
             and then DMI_State (A).Restarts >= 1,
             Name & ": the link to the dark DMI of A cut from cycle"
             & Natural'Image (Cut_At) & ": the failure picture at cycle"
             & Lost_A_At'Image & " (the bound, 1000 ms after the last dark"
             & " screen taken)");
      Check (Dark_Back_At = Back_At and then A_Dark_Back,
             Name & ": the link back at cycle" & Natural'Image (Back_At)
             & ": dark again at cycle" & Dark_Back_At'Image
             & " and to the end");
      Check (Dropped_Touch = Dropped + 1
             and then Handed (Touch_A, 0) = Natural'Last,
             Name & ": a touch on the DMI of the closed desk dropped by the"
             & " board's host, never given to the on-board (dropped"
             & Dropped_Touch'Image & ", before" & Dropped'Image
             & "; to the end" & Board_State.Dropped_A'Image & ")");
      Check (Handed (Lag_A, 0) = Closed - 1,
             Name & ": named, a touch on A that reaches the board before the"
             & " PC's turn closing A's desk is handed on with that cycle's"
             & " inputs (cycles before it" & Handed (Lag_A, 0)'Image & ")");
      Check_Handed (Name);
      Put_Line ("  " & Name & ": cab B active at" & Cab_B_At'Image
                & ", its DMI lit at" & Light_B_At'Image
                & ", the whole picture at" & Picture_At'Image
                & "; the DMI A dark at" & Dark_A_At'Image
                & ", again at" & Dark_Again_At'Image & " after its restart"
                & "; dark screens to A" & Board_State.Dark_A'Image
                & ", to B" & Board_State.Dark_B'Image);
      Bench_Join_PC.Stop;
   end Run_Two_Cabs;

   --  A failed on-board (EVC_Core.Failed, System Failure) sends no dark
   --  screen, so that the DMI of every cab shows its failure picture
   --  within General_Parameters.EVC_Link_Timeout_Ms (ERA_ERTMS_015560
   --  8.2.3.1.2: System Failure shown): the failure with A active and the
   --  driver moving to B; the failure with no desk open, then the desk A
   --  opened; the board reset into System Failure (the kept mark), both
   --  DMIs up
   procedure Run_Failed is
      use Bench_Join_PC;
      D       : Scn.Digest_T;
      R       : Bench_Tunnel.Status_Record_T;
      SF      : constant EVC_Bytes.Byte :=
        EVC_Modes.Mode_T'Pos (EVC_Modes.M_SF);
      --  the 1000 ms of the DMI's bound in cycles of 100 ms, and the
      --  cycle whose turn sent the last frame
      Bound   : constant := 11;
      Fail_At : constant := 30;
      Last    : constant := 60;
      Lost_At : array (DMI_T) of Natural;
      Lit     : array (DMI_T) of Natural;
      Shown_After, Dark_At_Fail : Natural := 0;
      Marked  : array (1 .. 2) of EVC_Bytes.Byte_Array
        (1 .. EVC_Retained.Image_Length) := (others => (others => 0));

      function On_Failure (X : DMI_T) return Boolean is
        (DMI_State (X).Link_Lost and then not DMI_State (X).Dark);

      --  Lost_At: the first cycle from From on with the failure picture;
      --  Lit: the cycles from From + Bound on without it
      procedure Watch (K, From : Natural) is
      begin
         for X in DMI_T loop
            if K >= From and then Lost_At (X) = 0 and then On_Failure (X)
            then
               Lost_At (X) := K;
            end if;
            if K >= From + Bound and then not On_Failure (X) then
               Lit (X) := Lit (X) + 1;
            end if;
         end loop;
      end Watch;

      procedure Begin_Run (Desk_Open : Boolean) is
      begin
         EVC_Core.Set_Kept_Copy (1, Installed);
         EVC_Core.Set_Kept_Copy (2, Installed);
         EVC_Core.Set_Driver_DMI (A);
         EVC_Core.Reset_Transport;
         Bench_Join_PC.Start (Join_Board, Join_DMI, Status_Polls);
         Scn.Start (False);
         if not Desk_Open then
            Sim_Onboard_Env.Set_Cab (Sim_Vehicle.No_Cab);
         end if;
         Lost_At := (others => 0);
         Lit := (others => 0);
      end Begin_Run;
   begin
      --  1. A active, the on-board fails at Fail_At; the desk A closed
      --  five cycles later, the desk B opened ten cycles later
      Begin_Run (Desk_Open => True);
      for K in 1 .. Last loop
         if K = Fail_At then
            EVC_Core.Enter_Failure;
         elsif K = Fail_At + 5 then
            Sim_Onboard_Env.Set_Cab (Sim_Vehicle.No_Cab);
         elsif K = Fail_At + 10 then
            Sim_Onboard_Env.Set_Cab (Sim_Vehicle.Cab_B);
            EVC_Core.Set_Driver_DMI (B);
         end if;
         Scn.Cycle (K, D);
         exit when EVC_Core.Counts.Lost;
         if K = Fail_At then
            Shown_After := DMI_State (A).Shown;
            Dark_At_Fail := Board_State.Dark_B;
         end if;
         Watch (K, Fail_At);
      end loop;
      R := EVC_Core.Board_Status;
      Check (R.Failed and then R.Mode = SF
             and then Lost_At (A) in Fail_At .. Fail_At + Bound
             and then Lit (A) = 0
             and then DMI_State (A).Shown = Shown_After,
             "failed, A active: the DMI of A shows the failure picture at"
             & " cycle" & Lost_At (A)'Image & " (the on-board failed at"
             & Natural'Image (Fail_At) & ", mode" & R.Mode'Image & ") by"
             & " the silence: no frame taken after the cycle of the failure"
             & " (frames" & Shown_After'Image & ", at the end"
             & DMI_State (A).Shown'Image & ")");
      Check (Lost_At (B) in Fail_At .. Fail_At + Bound and then Lit (B) = 0
             and then Board_State.Dark_B = Dark_At_Fail,
             "failed, A active, the driver moves to B: the DMI of B shows"
             & " the failure picture at cycle" & Lost_At (B)'Image
             & " and to the end (cycles lit" & Lit (B)'Image & "), no dark"
             & " screen after the failure (" & Board_State.Dark_B'Image
             & ", at the failure" & Dark_At_Fail'Image & ")");
      Put_Line ("  failed at" & Natural'Image (Fail_At) & ", A active, the"
                & " driver to B: the failure picture on A at" & Lost_At (A)'Image
                & ", on B at" & Lost_At (B)'Image);
      Bench_Join_PC.Stop;

      --  2. no desk open, the on-board fails at Fail_At, the desk A
      --  opened ten cycles later
      Begin_Run (Desk_Open => False);
      for K in 1 .. Last loop
         if K = Fail_At then
            EVC_Core.Enter_Failure;
         elsif K = Fail_At + 10 then
            Sim_Onboard_Env.Set_Cab (Sim_Vehicle.Cab_A);
         end if;
         Scn.Cycle (K, D);
         exit when EVC_Core.Counts.Lost;
         if K = Fail_At - 1 then
            Dark_At_Fail := Board_State.Dark_A;
         end if;
         Watch (K, Fail_At);
      end loop;
      Check (Lost_At (A) in Fail_At .. Fail_At + Bound and then Lit (A) = 0
             and then Lost_At (B) in Fail_At .. Fail_At + Bound
             and then Lit (B) = 0,
             "failed with no desk open, then the desk A opened: the DMI of A"
             & " shows the failure picture at cycle" & Lost_At (A)'Image
             & ", that of B at" & Lost_At (B)'Image & ", both to the end"
             & " (cycles lit" & Lit (A)'Image & Lit (B)'Image & "; dark"
             & " screens to A before the failure" & Dark_At_Fail'Image
             & ", in all" & Board_State.Dark_A'Image & ")");
      Put_Line ("  failed at" & Natural'Image (Fail_At) & ", no desk open,"
                & " then A: the failure picture on A at" & Lost_At (A)'Image
                & ", on B at" & Lost_At (B)'Image);
      Bench_Join_PC.Stop;

      --  3. A active, the on-board fails at Fail_At, the board reset
      --  two cycles later from the marked copies, the DMIs up
      Begin_Run (Desk_Open => True);
      for K in 1 .. Fail_At + 2 loop
         if K = Fail_At then
            EVC_Core.Enter_Failure;
         end if;
         Scn.Cycle (K, D);
      end loop;
      for N in 1 .. 2 loop
         if EVC_Core.Kept_Copy (N)'Length = EVC_Retained.Image_Length then
            Marked (N) := EVC_Core.Kept_Copy (N);
         end if;
      end loop;
      Restart_Board (Join_Board, EVC_Core.Kept_Epoch);
      EVC_Core.Reset_Transport;
      EVC_Core.Set_Kept_Copy (1, Marked (1));
      EVC_Core.Set_Kept_Copy (2, Marked (2));
      EVC_Core.Configure (Default_Image);
      EVC_Core.Reset;
      R := EVC_Core.Board_Status;
      Lost_At := (others => 0);
      Lit := (others => 0);
      for K in Fail_At + 3 .. Last loop
         Scn.Cycle (K, D);
         exit when EVC_Core.Counts.Lost;
         Watch (K, Fail_At + 3);
      end loop;
      Check (R.Failed and then R.Mode = SF
             and then Lost_At (A) in Fail_At + 3 .. Fail_At + 3 + Bound
             and then Lit (A) = 0
             and then Lost_At (B) in Fail_At + 3 .. Fail_At + 3 + Bound
             and then Lit (B) = 0
             and then Board_State.Dark_A = 0 and then Board_State.Dark_B = 0,
             "the board reset into System Failure (mode" & R.Mode'Image
             & ", failed " & R.Failed'Image & "): the DMI of A shows the"
             & " failure picture at cycle" & Lost_At (A)'Image & ", that of"
             & " B at" & Lost_At (B)'Image & ", both to the end (cycles lit"
             & Lit (A)'Image & Lit (B)'Image & "), no dark screen from the"
             & " failed board (" & Board_State.Dark_A'Image
             & Board_State.Dark_B'Image & ")");
      Put_Line ("  failed at" & Natural'Image (Fail_At) & ", the board reset"
                & " at" & Natural'Image (Fail_At + 3) & ": the failure picture"
                & " on A at" & Lost_At (A)'Image & ", on B at"
                & Lost_At (B)'Image);
      Bench_Join_PC.Stop;
   end Run_Failed;

   --  A board in a failure state from its start (Board_Executive: no
   --  image, an image refused), its DMI boxes started with it: the
   --  board sends nothing, and each DMI counts the silence from its own
   --  start (DMI_Core.Tick), so that both show the failure picture
   --  within General_Parameters.EVC_Link_Timeout_Ms (ERA_ERTMS_015560
   --  8.2.3.1.2) and to the end, not the Stand By picture of an on-board
   --  that never ran
   procedure Run_Failed_Start is
      use Bench_Join_PC;
      D       : Scn.Digest_T;
      R       : Bench_Tunnel.Status_Record_T;
      Bound   : constant := 11;
      Last    : constant := 30;
      Damaged : EVC_Bytes.Byte_Array := Default_Image;
      Lost_At : array (DMI_T) of Natural;
      Lit     : array (DMI_T) of Natural;
   begin
      Damaged (Damaged'Last) := Damaged (Damaged'Last) xor 16#5A#;
      for Refused in Boolean loop
         EVC_Core.Set_Kept_Copy (1, Installed);
         EVC_Core.Set_Kept_Copy (2, Installed);
         EVC_Core.Set_Driver_DMI (A);
         EVC_Core.Reset_Transport;
         Bench_Join_PC.Start (Join_Board, Join_DMI, Status_Polls);
         Scn.Start (False);
         --  the board's program started anew, before any cycle, in its
         --  failure state: no image given, or one it refuses
         Restart_Board (Join_Board, EVC_Core.Kept_Epoch);
         EVC_Core.Reset_Transport;
         if Refused then
            EVC_Core.Configure (Damaged);
         end if;
         EVC_Core.Initialise;
         Lost_At := (others => 0);
         Lit := (others => 0);
         for K in 1 .. Last loop
            Scn.Cycle (K, D);
            exit when EVC_Core.Counts.Lost;
            for X in DMI_T loop
               if Lost_At (X) = 0 and then DMI_State (X).Link_Lost
                 and then not DMI_State (X).Dark
               then
                  Lost_At (X) := K;
               end if;
               if K >= Bound and then not DMI_State (X).Link_Lost then
                  Lit (X) := Lit (X) + 1;
               end if;
            end loop;
         end loop;
         R := EVC_Core.Board_Status;
         Check (R.Failed and then R.Executive in 2 .. 3
                and then Lost_At (A) in 1 .. Bound and then Lit (A) = 0
                and then Lost_At (B) in 1 .. Bound and then Lit (B) = 0
                and then DMI_State (A).Shown = 0
                and then DMI_State (B).Shown = 0,
                "the board in its failure state from its start ("
                & (if Refused then "an image refused" else "no image")
                & ", executive state" & R.Executive'Image & "): the DMI of"
                & " A shows the failure picture at cycle" & Lost_At (A)'Image
                & ", that of B at" & Lost_At (B)'Image & ", both to the end"
                & " (cycles lit" & Lit (A)'Image & Lit (B)'Image
                & ", frames taken" & DMI_State (A).Shown'Image
                & DMI_State (B).Shown'Image & ")");
         Put_Line ("  the board failed from its start ("
                   & (if Refused then "an image refused" else "no image")
                   & "): the failure picture on A at" & Lost_At (A)'Image
                   & ", on B at" & Lost_At (B)'Image);
         Bench_Join_PC.Stop;
      end loop;
   end Run_Failed_Start;

   --  The board alone restarted, the DMIs up (B9997; its start sends
   --  nothing to the DMIs): the DMI of A takes nothing at the start, the
   --  first cycle's frame as the first of the new run, a newer epoch;
   --  the control, the board restarted on the count of its first start:
   --  the first cycle's frames stale. Before the board's first frame a
   --  touch on the DMI of A, which its box must not send (the picture
   --  request alone at the first frame)
   procedure Run_Board_Restart is
      use Bench_Join_PC;
      Name : constant String := "board restarted";
      D    : Scn.Digest_T;
      Kept : Natural;
      Before, At_Start, After : DMI_State_T;
      Early_Touch : constant EVC_Bytes.Byte_Array := Touch (9);

      procedure Restart_On (Epoch : Natural) is
      begin
         Restart_Board (Join_Board, Epoch);
         EVC_Core.Reset_Transport;
         EVC_Core.Configure (Default_Image);
         EVC_Core.Initialise;
      end Restart_On;
   begin
      EVC_Core.Set_Kept_Copy (1, Installed);
      EVC_Core.Set_Kept_Copy (2, Installed);
      EVC_Core.Set_Driver_DMI (A);
      EVC_Core.Reset_Transport;
      Bench_Join_PC.Start (Join_Board, Join_DMI, Status_Polls);
      --  a touch on the DMI of A before the board's first frame: not
      --  sent, the picture request alone at the first frame (the
      --  user's decision of 2026-12-18, ESP32P4_Early_Outbox)
      Driver (A, Early_Touch);
      Scn.Start (False);
      for K in 1 .. 10 loop
         Scn.Cycle (K, D);
      end loop;
      declare
         Touches, Requests_First : Natural := 0;
         First_Cycle : Natural := Natural'Last;
      begin
         for I in 1 .. Entries (Box_Log) loop
            if DMI (Box_Log, I) = A then
               if Logged (Box_Log, I) = Early_Touch then
                  Touches := Touches + 1;
               end if;
               First_Cycle := Natural'Min (First_Cycle, Cycle (Box_Log, I));
            end if;
         end loop;
         for I in 1 .. Entries (Box_Log) loop
            if DMI (Box_Log, I) = A and then Cycle (Box_Log, I) = First_Cycle
              and then Logged (Box_Log, I)'Length = 5
              and then Logged (Box_Log, I) (1) = 16#43#
            then
               Requests_First := Requests_First + 1;
            end if;
         end loop;
         Check (Touches = 0 and then Requests_First = 1
                and then Handed (Early_Touch, 0) = Natural'Last,
                Name & ": a touch before the board's first frame not sent"
                & " (sent" & Touches'Image & ", handed at"
                & Natural'Image (Handed (Early_Touch, 0))
                & "), one picture request in the box's first frames"
                & " (cycle" & First_Cycle'Image & ":"
                & Requests_First'Image & ")");
      end;
      Kept := EVC_Core.Kept_Epoch;
      Before := DMI_State (A);
      Restart_On (Kept);
      At_Start := DMI_State (A);
      Scn.Cycle (11, D);
      After := DMI_State (A);
      Check (At_Start.Accepted = Before.Accepted
             and then At_Start.Restarts = Before.Restarts
             and then After.Accepted > Before.Accepted
             and then After.Restarts = Before.Restarts + 1
             and then After.Stale = Before.Stale,
             Name & " on the count kept at the PC (" & Img (Kept) & "): the"
             & " DMI A takes nothing at its start (accepted"
             & At_Start.Accepted'Image & ", before" & Before.Accepted'Image
             & "), the first cycle's frames as a newer epoch (accepted"
             & After.Accepted'Image & ", restarts" & After.Restarts'Image
             & ", stale" & After.Stale'Image & ")");
      Restart_On (1_000);
      Scn.Cycle (12, D);
      Check (DMI_State (A).Stale > After.Stale
             and then DMI_State (A).Restarts = After.Restarts
             and then DMI_State (A).Accepted = After.Accepted,
             Name & ", control, on the count of its first start (1000): the"
             & " DMI A drops the first cycle's frames as stale (stale"
             & DMI_State (A).Stale'Image & ", before" & After.Stale'Image
             & ")");
      Bench_Join_PC.Stop;
   end Run_Board_Restart;

   --  The driver's isolation from a DMI whose cab is not active
   --  (SUBSET-026 4.4.7.1.4, 4.4.13.1.6: with the desk closed no
   --  interaction but isolation; 4.6.3 [1]): the desk's isolation key
   --  held 2.5 s on the dark DMI of A, before any cab was active
   --  (Closed_Desk false) or after A's desk closed at cycle 20; a touch
   --  on the same DMI before it dropped
   procedure Run_Isolation (Closed_Desk : Boolean) is
      use Bench_Join_PC;
      Name  : constant String :=
        (if Closed_Desk then "isolation from the closed desk A"
         else "isolation before any cab is active");
      D     : Scn.Digest_T;
      R     : Bench_Tunnel.Status_Record_T;
      First : constant Positive := (if Closed_Desk then 20 else 1);
      Touch_A : constant EVC_Bytes.Byte_Array := Touch (9);
      Cab_Seen : Boolean := False;
      Mode_Before : EVC_Bytes.Byte := 0;
   begin
      EVC_Core.Set_Kept_Copy (1, Installed);
      EVC_Core.Set_Kept_Copy (2, Installed);
      EVC_Core.Set_Driver_DMI (A);
      EVC_Core.Reset_Transport;
      Bench_Join_PC.Start (Join_Board, Join_DMI, Status_Polls);
      Scn.Start (False);
      if not Closed_Desk then
         Sim_Onboard_Env.Set_Cab (Sim_Vehicle.No_Cab);
      end if;
      for K in 1 .. First + 32 loop
         if K = First then
            Sim_Onboard_Env.Set_Cab (Sim_Vehicle.No_Cab);
         elsif K = First + 2 then
            Bench_Join_PC.Driver (A, Touch_A);
         elsif K = First + 4 then
            Bench_Join_PC.Desk (A, Key_Down);
         elsif K = First + 29 then
            Bench_Join_PC.Desk (A, Key_Up);
         end if;
         Scn.Cycle (K, D);
         exit when EVC_Core.Counts.Lost;
         R := EVC_Core.Board_Status;
         if K < First then
            Cab_Seen := Cab_Seen or else R.Cab = 1;
         elsif R.Cab /= 0 then
            Cab_Seen := not Closed_Desk;
         end if;
         if K = First + 28 then
            Mode_Before := R.Mode;
         end if;
      end loop;
      Check (Cab_Seen = Closed_Desk and then DMI_State (A).Dark
             and then Mode_Before /= EVC_Modes.Mode_T'Pos (EVC_Modes.M_IS)
             and then R.Mode = EVC_Modes.Mode_T'Pos (EVC_Modes.M_IS)
             and then Board_State.Isolations = 1
             and then Handed (Touch_A, 0) = Natural'Last,
             Name & ": the isolation key of the dark DMI reaches the"
             & " on-board, the mode IS (mode" & R.Mode'Image & ", before"
             & Mode_Before'Image & "; isolations handed"
             & Board_State.Isolations'Image & "); the touch on that DMI"
             & " dropped (dropped" & Board_State.Dropped_A'Image & ")");
      --  every cab's DMI told the isolation (the user's decision of
      --  2026-12-13), no cab active: both dark, both showing it
      Check (DMI_State (A).Isolated and then DMI_State (B).Isolated
             and then DMI_State (A).Dark and then DMI_State (B).Dark,
             Name & ": the DMIs of A and B dark, both showing the isolation"
             & " (A " & DMI_State (A).Isolated'Image & ", B "
             & DMI_State (B).Isolated'Image & ")");
      Bench_Join_PC.Stop;
   end Run_Isolation;

   --  A failed on-board isolated from the cab A (SUBSET-026 4.6.3 [1],
   --  4.4.3.1.2; every cab's DMI told the isolation, the user's decision
   --  of 2026-12-13): both DMIs on their failure picture after the
   --  silence, the isolation key held 2.5 s on the DMI of A, then both
   --  DMIs show the isolation on their failure picture, kept ten seconds
   --  more; with A active (Desk_Open) and with no cab active
   procedure Run_Failed_Isolated (Desk_Open : Boolean) is
      use Bench_Join_PC;
      Name    : constant String :=
        (if Desk_Open then "failed then isolated, A active"
         else "failed then isolated, no cab active");
      D       : Scn.Digest_T;
      R       : Bench_Tunnel.Status_Record_T;
      Fail_At : constant := 10;
      Key_At  : constant := Fail_At + 15;
      Shown   : array (DMI_T) of Boolean := (others => False);
      Before  : array (DMI_T) of Boolean := (others => True);
      Kept    : Boolean := True;
   begin
      EVC_Core.Set_Kept_Copy (1, Installed);
      EVC_Core.Set_Kept_Copy (2, Installed);
      EVC_Core.Set_Driver_DMI (A);
      EVC_Core.Reset_Transport;
      Bench_Join_PC.Start (Join_Board, Join_DMI, Status_Polls);
      Scn.Start (False);
      if not Desk_Open then
         Sim_Onboard_Env.Set_Cab (Sim_Vehicle.No_Cab);
      end if;
      for K in 1 .. Key_At + 130 loop
         if K = Fail_At then
            EVC_Core.Enter_Failure;
         elsif K = Key_At then
            Bench_Join_PC.Desk (A, Key_Down);
         elsif K = Key_At + 25 then
            Bench_Join_PC.Desk (A, Key_Up);
         end if;
         Scn.Cycle (K, D);
         exit when EVC_Core.Counts.Lost;
         if K = Key_At - 1 then
            for X in DMI_T loop
               Before (X) := DMI_State (X).Isolated
                 or else not DMI_State (X).Link_Lost;
            end loop;
         elsif K = Key_At + 30 then
            for X in DMI_T loop
               Shown (X) := DMI_State (X).Isolated
                 and then DMI_State (X).Link_Lost;
            end loop;
         elsif K > Key_At + 30 then
            for X in DMI_T loop
               Kept := Kept and then DMI_State (X).Isolated
                 and then DMI_State (X).Link_Lost;
            end loop;
         end if;
      end loop;
      R := EVC_Core.Board_Status;
      Check (not Before (A) and then not Before (B),
             Name & ": both DMIs on the failure picture (MO18), no"
             & " isolation shown, before the key");
      Check (R.Failed and then R.Mode = EVC_Modes.Mode_T'Pos (EVC_Modes.M_IS)
             and then Shown (A) and then Shown (B) and then Kept,
             Name & ": the isolation shown on the failure picture of both"
             & " DMIs (A " & Shown (A)'Image & ", B " & Shown (B)'Image
             & "), kept ten seconds more (" & Kept'Image & "; mode"
             & R.Mode'Image & ")");
      Bench_Join_PC.Stop;
   end Run_Failed_Isolated;

   --  The isolation's end told in every cab (SUBSET-026 4.4.3.1.3: IS is
   --  left by the power only; the user's decision of 2026-12-13: every
   --  cab's DMI is told the isolation): an on-board isolated from the
   --  desk of A (A active, or no cab active), every cab's DMI showing
   --  it; the board's power cut (1.2 s of silence: both DMIs on their
   --  failure picture, the isolation kept) and its power-up from the
   --  kept copies: the on-board in Stand By, no DMI showing the
   --  isolation after the first cycle (one refresh), the DMI of each cab
   --  not active dark
   procedure Run_Isolation_Ended (Cab_Active : Boolean) is
      use Bench_Join_PC;
      Name   : constant String :=
        (if Cab_Active then "isolation ended, A active"
         else "isolation ended, no cab active");
      IS_Pos : constant EVC_Bytes.Byte :=
        EVC_Modes.Mode_T'Pos (EVC_Modes.M_IS);
      SB_Pos : constant EVC_Bytes.Byte :=
        EVC_Modes.Mode_T'Pos (EVC_Modes.M_SB);
      D      : Scn.Digest_T;
      R      : Bench_Tunnel.Status_Record_T;
      Key_At : constant := 5;
      Cut_At : constant := Key_At + 30;
      Last   : constant := Cut_At + 40;
      Told, Kept : Boolean := True;
      Stale  : Natural := 0;
   begin
      EVC_Core.Set_Kept_Copy (1, Installed);
      EVC_Core.Set_Kept_Copy (2, Installed);
      EVC_Core.Set_Driver_DMI (A);
      EVC_Core.Reset_Transport;
      Bench_Join_PC.Start (Join_Board, Join_DMI, Status_Polls);
      Scn.Start (False);
      if not Cab_Active then
         Sim_Onboard_Env.Set_Cab (Sim_Vehicle.No_Cab);
      end if;
      for K in 1 .. Cut_At loop
         if K = Key_At then
            Bench_Join_PC.Desk (A, Key_Down);
         elsif K = Key_At + 25 then
            Bench_Join_PC.Desk (A, Key_Up);
         end if;
         Scn.Cycle (K, D);
         exit when EVC_Core.Counts.Lost;
      end loop;
      R := EVC_Core.Board_Status;
      for X in DMI_T loop
         Told := Told and then DMI_State (X).Isolated;
      end loop;
      Check (R.Mode = IS_Pos and then Told
             and then DMI_State (B).Dark
             and then DMI_State (A).Dark = not Cab_Active,
             Name & ": isolated (mode" & R.Mode'Image & "), every cab's"
             & " DMI shows it (" & Told'Image & ")");
      --  the power cut: the DMIs' silence
      Bench_Join_PC.Tick_DMIs (1_200);
      for X in DMI_T loop
         Kept := Kept and then DMI_State (X).Isolated
           and then DMI_State (X).Link_Lost;
      end loop;
      Check (Kept, Name & ": the power cut, both DMIs on the failure"
             & " picture with the isolation kept");
      Restart_Board (Join_Board, EVC_Core.Kept_Epoch);
      EVC_Core.Reset_Transport;
      EVC_Core.Configure (Default_Image);
      EVC_Core.Initialise;
      for K in Cut_At + 1 .. Last loop
         --  the train interface tells the open desk anew after the
         --  power-up (the bench's vehicle sends the cab on a change only)
         if Cab_Active and then K = Cut_At + 1 then
            Sim_Onboard_Env.Set_Cab (Sim_Vehicle.No_Cab);
         elsif Cab_Active and then K = Cut_At + 2 then
            Sim_Onboard_Env.Set_Cab (Sim_Vehicle.Cab_A);
         end if;
         Scn.Cycle (K, D);
         exit when EVC_Core.Counts.Lost;
         if K > Cut_At + 1 then
            for X in DMI_T loop
               if DMI_State (X).Isolated then
                  Stale := Stale + 1;
               end if;
            end loop;
         end if;
      end loop;
      R := EVC_Core.Board_Status;
      Check (R.Mode = SB_Pos and then Stale = 0
             and then DMI_State (B).Dark
             and then DMI_State (A).Dark = not Cab_Active
             and then not DMI_State (A).Link_Lost
             and then not DMI_State (B).Link_Lost
             and then not DMI_State (A).Isolated
             and then not DMI_State (B).Isolated,
             Name & ": the power-up, the on-board in SB (mode"
             & R.Mode'Image & "), no DMI shows the isolation after the"
             & " first cycle (DMI-cycles with it" & Stale'Image & "), B dark"
             & " (" & DMI_State (B).Dark'Image & "), A dark "
             & DMI_State (A).Dark'Image);
      Bench_Join_PC.Stop;
   end Run_Isolation_Ended;


   --  The kept data carried to the PC every cycle: a run stopped at a
   --  cycle, the board restarted (a new process: its reset) from the
   --  PC's two copies, given back before its power-up
   procedure Run_Kept is
      Name : constant String := "kept data";
      D    : Scn.Digest_T;
      R    : Bench_Tunnel.Status_Record_T;
      Stop_At : constant := 200;
      Copy : array (1 .. 2) of EVC_Bytes.Byte_Array (1 .. EVC_Retained.Image_Length) :=
        (others => (others => 0));
      Lengths : array (1 .. 2) of Natural := (0, 0);
      Level_Status_Run, Level_Run : EVC_Bytes.Byte;
      Newer, Older : Positive := 1;

      --  A new board process (its program started again) given the
      --  copies, its start a power-up after the power was off or, As_Reset,
      --  a reset the PC orders with the power on
      procedure Restart (First, Second : EVC_Bytes.Byte_Array;
                         With_Image : Boolean := True;
                         As_Reset   : Boolean := False) is
      begin
         Bench_Join_PC.Stop;
         EVC_Core.Reset_Transport;
         EVC_Core.Set_Kept_Copy (1, First);
         EVC_Core.Set_Kept_Copy (2, Second);
         Bench_Join_PC.Start (Join_Board, Join_DMI, Status_Polls);
         if With_Image then
            EVC_Core.Configure (Default_Image);
         end if;
         if As_Reset then
            EVC_Core.Reset;
         else
            EVC_Core.Initialise;
         end if;
         R := EVC_Core.Board_Status;
      end Restart;

      None : constant EVC_Bytes.Byte_Array (1 .. 0) := (others => 0);
   begin
      EVC_Core.Set_Kept_Copy (1, Installed);
      EVC_Core.Set_Kept_Copy (2, Installed);
      EVC_Core.Set_Driver_DMI (Bench_Join_PC.A);
      EVC_Core.Reset_Transport;
      Bench_Join_PC.Start (Join_Board, Join_DMI, Status_Polls);
      Scn.Start (False);
      EVC_Core.Reset_Counts;
      for K in 1 .. Stop_At loop
         Scn.Cycle (K, D);
      end loop;
      R := EVC_Core.Board_Status;
      Level_Status_Run := R.Level_Status;
      Level_Run := R.Level;
      for N in 1 .. 2 loop
         Lengths (N) := EVC_Core.Kept_Copy (N)'Length;
         if Lengths (N) = EVC_Retained.Image_Length then
            Copy (N) := EVC_Core.Kept_Copy (N);
         end if;
      end loop;
      --  a kept image a cycle and one of the power-up
      Check (EVC_Core.Counts.Kept_Taken = Stop_At + 1
             and then Lengths (1) = EVC_Retained.Image_Length
             and then Lengths (2) = EVC_Retained.Image_Length
             and then Level_Status_Run = 2 and then Level_Run = 2,
             Name & ": a kept image a cycle to the PC, the two copies"
             & " written in turn (images" & EVC_Core.Counts.Kept_Taken'Image
             & ", copies of" & Lengths (1)'Image & " and" & Lengths (2)'Image
             & " B), the level 1 valid at cycle" & Natural'Image (Stop_At));

      --  the board alone restarted, the DMIs up (B9997): its links start
      --  above the count kept at the PC, newer for the DMI that holds
      --  one; the control: restarted on the count of its first start
      declare
         use Bench_Join_PC;
         Kept   : constant Natural := EVC_Core.Kept_Epoch;
         Before : constant DMI_State_T := DMI_State (A);
         After  : DMI_State_T;
      begin
         Restart_Board (Join_Board, Kept);
         After := DMI_State (A);
         --  the count is written at the board's start only (a DMI's
         --  start steps nothing): the first start's 1000 + 1
         Check (Kept = 1_001 and then After.Restarts = Before.Restarts + 0
                and then After.Stale = Before.Stale,
                Name & ": the board restarted on the epoch count kept at"
                & " the PC (" & Img (Kept) & "): the DMI A takes its"
                & " announcement as a newer epoch (restarts"
                & After.Restarts'Image & ", stale" & After.Stale'Image & ")");
         Restart_Board (Join_Board, 1_000);
         Check (DMI_State (A).Stale = After.Stale + 0
                and then DMI_State (A).Restarts = After.Restarts,
                Name & ": control, restarted on the count of its first"
                & " start (1000): the DMI A drops its frames as stale, the"
                & " announcement and the dark screen (stale"
                & DMI_State (A).Stale'Image & ")");
      end;

      Restart (Copy (1), Copy (2));
      Check (R.Cab = 0,
             Name & ": after Power_Up from the kept data, before the first"
             & " cycle, no cab active");
      Check (not R.Failed and then R.Kept_Used in 1 .. 2
             and then R.Level_Status = 1 and then R.Level = 2,
             Name & ": the board restarted from the two copies: the copy"
             & R.Kept_Used'Image & " used, the level 1 kept, invalid"
             & " (4.11.1.1; level status" & R.Level_Status'Image & ")");
      if R.Kept_Used = 2 then
         Newer := 2;
         Older := 1;
      else
         Newer := 1;
         Older := 2;
      end if;

      --  the write of the newer copy cut at a byte: the other one
      if Newer = 1 then
         Restart (Copy (1) (1 .. 700), Copy (2));
      else
         Restart (Copy (1), Copy (2) (1 .. 700));
      end if;
      Check (not R.Failed and then Natural (R.Kept_Used) = Older
             and then R.Level_Status = 1 and then R.Level = 2,
             Name & ": the newer copy cut at byte 700: the older used"
             & " (copy" & R.Kept_Used'Image & ")");

      --  neither after the power was off: the store damaged, System
      --  Failure once; the next power cycle from the image that start
      --  wrote: nothing kept, the level unknown (4.11.1.3)
      Restart (Copy (1) (1 .. 700), None);
      Check (R.Failed and then R.Kept_Used = 0
             and then R.Mode = EVC_Modes.Mode_T'Pos (EVC_Modes.M_SF),
             Name & ": no valid copy at a power-up: System Failure (mode"
             & R.Mode'Image & ")");
      Restart (EVC_Core.Kept_Copy (1), EVC_Core.Kept_Copy (2));
      Check (not R.Failed and then R.Kept_Used in 1 .. 2
             and then R.Level_Status = 0,
             Name & ": the next power cycle: a new on-board, the level"
             & " unknown (4.11.1.3; level status" & R.Level_Status'Image
             & ")");

      --  a fault of the board (no image: the failure state of X1), then
      --  its reset: the same path, the copies given back before it
      Restart (Copy (1), Copy (2), With_Image => False);
      Check (R.Failed and then R.Executive = 2 and then R.Kept_Used = 0,
             Name & ": a board without its image: failed (executive state"
             & R.Executive'Image & "), nothing restored");
      EVC_Core.Configure (Default_Image);
      EVC_Core.Initialise;
      R := EVC_Core.Board_Status;
      Check (not R.Failed and then Natural (R.Kept_Used) = Newer
             and then R.Level_Status = 1 and then R.Level = 2,
             Name & ": the power-up after it restores the newer copy"
             & " (copy" & R.Kept_Used'Image & ")");
      --  System Failure over a reset (B10156): the board failed, the
      --  images with its mark given back to a new board process started
      --  as a reset the PC orders: System Failure again; as a power-up
      --  after the power was off: not. The count of refused images
      --  (B10158) is the program's: a new process starts it at 0
      declare
         SF : constant EVC_Bytes.Byte := EVC_Modes.Mode_T'Pos (EVC_Modes.M_SF);
         Marked : array (1 .. 2) of EVC_Bytes.Byte_Array
           (1 .. EVC_Retained.Image_Length) := (others => (others => 0));
         Damaged : EVC_Bytes.Byte_Array := Default_Image;
         Failed_Mode : EVC_Bytes.Byte;
         Refused : Interfaces.Unsigned_16;
      begin
         EVC_Core.Tick (100);
         EVC_Core.Enter_Failure;
         EVC_Core.Tick (100);
         EVC_Core.Tick (100);
         R := EVC_Core.Board_Status;
         Failed_Mode := R.Mode;
         for N in 1 .. 2 loop
            if EVC_Core.Kept_Copy (N)'Length = EVC_Retained.Image_Length then
               Marked (N) := EVC_Core.Kept_Copy (N);
            end if;
         end loop;
         Damaged (Damaged'Last) := Damaged (Damaged'Last) xor 16#5A#;
         EVC_Core.Configure (Damaged);
         EVC_Core.Initialise;
         Refused := EVC_Core.Board_Status.Rejections;
         Check (R.Failed and then Failed_Mode = SF and then Refused >= 1,
                Name & ": the board in System Failure (mode"
                & Failed_Mode'Image & "), its images carried, then an image"
                & " refused by its program (refused" & Refused'Image & ")");
         Restart (Marked (1), Marked (2), As_Reset => True);
         Check (R.Failed and then R.Mode = SF and then R.Rejections = 0
                and then R.Kept_Used in 1 .. 2,
                Name & ": restarted as a reset from the PC's copies: System"
                & " Failure again (mode" & R.Mode'Image & ", failed "
                & R.Failed'Image & ", copy" & R.Kept_Used'Image
                & "), the refused images of the new program"
                & R.Rejections'Image);
         Restart (Marked (1), Marked (2), As_Reset => False);
         Check (not R.Failed and then R.Mode /= SF and then R.Rejections = 0
                and then R.Kept_Used in 1 .. 2,
                Name & ": restarted as a power-up from the same copies: not"
                & " failed (mode" & R.Mode'Image & "), the refused images"
                & R.Rejections'Image);
         --  no valid copy at a reset: the store damaged, System Failure;
         --  the installation's empty image at a reset: a new on-board
         Restart (Copy (1) (1 .. 700), None, As_Reset => True);
         Check (R.Failed and then R.Mode = SF and then R.Kept_Used = 0,
                Name & ": restarted as a reset without a valid copy: System"
                & " Failure (mode" & R.Mode'Image & ")");
         EVC_Retained.Installation_Image (Marked (1));
         Restart (Marked (1), Marked (1), As_Reset => True);
         Check (not R.Failed and then R.Mode /= SF and then R.Kept_Used = 1
                and then R.Level_Status = 0,
                Name & ": restarted as a reset from the installation's empty"
                & " image: a new on-board (mode" & R.Mode'Image & ")");
      end;
      --  the mark of Isolation (4.6.2: IS left to NP by [29] only; the
      --  user's decision of 2026-12-12) in the newer copy: restarted as a
      --  reset, IS, not failed; as a power-up after the power was off, not
      declare
         IS_Mode : constant EVC_Bytes.Byte :=
           EVC_Modes.Mode_T'Pos (EVC_Modes.M_IS);
         K       : EVC_Retained.Kept_T;
         OK      : Boolean;
         IS_Img  : EVC_Retained.Image_T;
      begin
         EVC_Retained.Decode (Copy (Newer), K, OK);
         K.Mark := EVC_Retained.Isolation_Mark;
         EVC_Retained.Encode
           (K, Interfaces."+" (EVC_Retained.Counter_Of (Copy (Newer)), 1),
            IS_Img);
         Restart (IS_Img, None, As_Reset => True);
         Check (OK and then not R.Failed and then R.Mode = IS_Mode
                and then R.Kept_Used = 1,
                Name & ": the mark of Isolation, restarted as a reset: IS "
                & "(mode" & R.Mode'Image & ", failed " & R.Failed'Image
                & ")");
         Restart (IS_Img, None, As_Reset => False);
         Check (not R.Failed and then R.Mode /= IS_Mode
                and then R.Kept_Used = 1,
                Name & ": the same as a power-up after the power was off: "
                & "not IS (mode" & R.Mode'Image & ")");
      end;
      Put_Line ("  " & Name & ": restarted from the copy" & Newer'Image
                & ", from the copy" & Older'Image
                & " when the newer is cut; the kept image"
                & Natural'Image (EVC_Retained.Image_Length + 1)
                & " B a cycle in the tunnel");
      Bench_Join_PC.Stop;
   end Run_Kept;

   --  The board's side alone: the image, the records it drops
   procedure Run_Board is
      use Bench_Tunnel;
      Good    : constant EVC_Config.Image_T :=
        EVC_Config.Encode (EVC_Config.Default);
      Damaged : EVC_Config.Image_T := Good;
      Other_C : EVC_Config.Config_T := EVC_Config.Default;
      S       : Status_Record_T;
      Buffer  : EVC_Bytes.Byte_Array (1 .. 4_096);
      Last    : Natural;
   begin
      Damaged (Damaged'Last) := Damaged (Damaged'Last) xor 16#5A#;
      Other_C.Antenna_To_Cab_A := 310;

      --  no image: failed at the power-up, nothing sent
      Bench_PC_Link.Start (Board, "", False);
      EVC_Core.Initialise;
      EVC_Core.Tick (100);
      EVC_Core.Take_Outputs (Buffer, Last);
      S := EVC_Core.Board_Status;
      Check (S.Failed and then S.Executive = 2 and then S.Image_Check = 0
             and then Last = 0,
             "board: no image: failed at the power-up, nothing sent"
             & " (executive state" & S.Executive'Image & ", bytes"
             & Last'Image & ")");

      --  a damaged image: failed at the power-up, nothing sent
      EVC_Core.Configure (EVC_Bytes.Byte_Array (Damaged));
      EVC_Core.Initialise;
      EVC_Core.Tick (100);
      EVC_Core.Take_Outputs (Buffer, Last);
      S := EVC_Core.Board_Status;
      Check (S.Failed and then S.Executive = 3 and then S.Image_Check = 0
             and then Last = 0
             and then S.Config_Status
                      /= EVC_Config.Status_T'Pos (EVC_Config.Accepted),
             "board: a damaged image: failed at the power-up, nothing sent");
      Bench_PC_Link.Stop;

      --  an accepted image, then records the board cannot take
      Bench_PC_Link.Start (Board, "--pieces", True);
      EVC_Core.Configure (EVC_Bytes.Byte_Array (Good));
      EVC_Core.Initialise;
      EVC_Core.Tick (100);
      EVC_Core.Take_Outputs (Buffer, Last);
      S := EVC_Core.Board_Status;
      Check (not S.Failed and then S.Loaded and then S.Executive = 1
             and then S.Image_Check = Default_Check and then Last > 0
             and then EVC_Core.Configuration = EVC_Config.Default,
             "board: an accepted image is the configuration, named by its"
             & " check, and the cycle's outputs sent");
      EVC_Core.Send_Raw (16#7F#, (1 .. 5 => 1));
      EVC_Core.Send_Raw (Tick, (1 .. 2 => 0));
      EVC_Core.Send_Raw (EVC_Bytes.Byte (0), (1 .. 5_000 => 16#14#));
      EVC_Core.Initialise;
      EVC_Core.Tick (100);
      S := EVC_Core.Board_Status;
      Check (S.Dropped = 3 and then not S.Failed and then S.Time_Ms = 100,
             "board: three records dropped and counted (" & S.Dropped'Image
             & "), the cycle after them run (time" & S.Time_Ms'Image & ")");

      --  the proxy's configuration is the image the board runs on:
      --  another image delivered, then the first one lost on the pipe
      EVC_Core.Configure
        (EVC_Bytes.Byte_Array (EVC_Config.Encode (Other_C)));
      EVC_Core.Initialise;
      EVC_Core.Tick (100);
      Check (EVC_Core.Configuration = Other_C
             and then EVC_Core.Counts.Image_Mismatch = 0,
             "board: another image delivered: the configuration follows");
      EVC_Core.Lose_Next (Configure);
      EVC_Core.Configure (EVC_Bytes.Byte_Array (Good));
      EVC_Core.Initialise;
      EVC_Core.Tick (100);
      Check (EVC_Core.Configuration = Other_C
             and then EVC_Core.Counts.Image_Mismatch = 0
             and then EVC_Core.Board_Status.Image_Check
                      /= Default_Check,
             "board: an image lost on the pipe: the configuration stays"
             & " the board's");
      --  negative control: an image the proxy never had (written past
      --  it): the status names it, the mismatch is counted
      Other_C.Antenna_To_Cab_A := 320;
      EVC_Core.Send_Raw
        (Configure, EVC_Bytes.Byte_Array (EVC_Config.Encode (Other_C)));
      EVC_Core.Initialise;
      EVC_Core.Tick (100);
      Check (EVC_Core.Counts.Image_Mismatch > 0,
             "board: a status naming an image the proxy does not hold is"
             & " counted (" & EVC_Core.Counts.Image_Mismatch'Image & ")");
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
         P := (Data => (others => 0), others => <>);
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
   Read_Joined_Golden;
   Run_Reader;
   Run_Direct (Radio => False);
   Check (Direct_DMI = Golden,
          "direct: the DMI frames' digest is the golden");
   Run_Tunnel (Pieces => False);
   Run_Tunnel (Pieces => True);
   Run_Join (Radio => False);
   Run_Two_Cabs;
   Run_Isolation (Closed_Desk => False);
   Run_Isolation (Closed_Desk => True);
   Run_Failed_Isolated (Desk_Open => True);
   Run_Failed_Isolated (Desk_Open => False);
   Run_Isolation_Ended (Cab_Active => True);
   Run_Isolation_Ended (Cab_Active => False);
   Run_Failed;
   Run_Failed_Start;
   Run_Board_Restart;
   Run_Kept;
   Run_Direct (Radio => True);
   Run_Tunnel (Pieces => False, Radio => True);
   Run_Join (Radio => True);
   Run_Tunnel (Pieces => False, Radio => True, Fault => "--drop-rtm");
   Run_Tunnel (Pieces => False, Radio => True, Fault => "--double-rtm");
   Run_Tunnel (Pieces => False, Radio => True, Fault => "--swap-rtm");
   Run_Board;
   for Way in Bench_Join_PC.Way_T loop
      declare
         use type Bench_Join_PC.Way_T;
      begin
      Run_Fault (Way, Bench_Join_PC.Drop,
                 (if Way = Bench_Join_PC.PC_To_Board then "no byte"
                  else "MISSING"));
      Run_Fault (Way, Bench_Join_PC.Double, "REPEATED");
      Run_Fault (Way, Bench_Join_PC.Swap, "MISSING");
      Run_Fault (Way, Bench_Join_PC.Flip, "DAMAGED");
      end;
   end loop;
   if Updating then
      Write_Joined_Golden;
      Put_Line ("  the second reference recorded: " & Joined_File);
   end if;
   Put_Line ("evc_tunnel_test:" & Checks'Image & " checks,"
             & Failures'Image & " failed");
   if Failures > 0 then
      Ada.Command_Line.Set_Exit_Status (Ada.Command_Line.Failure);
   end if;
end Evc_Tunnel_Test;
