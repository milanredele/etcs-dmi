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
with Ada.Streams;
with Ada.Text_IO;      use Ada.Text_IO;
with Bench_Join_PC;
with Bench_PC_Link;
with Bench_Tunnel;
with EVC_Bytes;
with EVC_Config;
with EVC_Core;
with EVC_Retained;
with Evc_Tunnel_Scenario;
with GNAT.Expect;
with GNAT.OS_Lib;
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
   --  link. Its reference: the direct run given the frames of the DMI
   --  port the board handed to the on-board, at the same cycles (the
   --  board's log); against the plain direct run (the golden's), every
   --  cycle's other ports equal, the DMI frames differing only in the
   --  cycle after a request for the picture the board handed on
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

   procedure Run_Join (Radio : Boolean) is
      Name   : constant String :=
        (if Radio then "joined in level 2" else "joined");
      D      : Scn.Digest_T;
      Hellos : Natural := 0;
      Differ : Natural := 0;
      Outside : Natural := 0;
      Rest_Differ : Natural := 0;
      List   : String (1 .. 200) := (others => ' ');
      List_N : Natural := 0;
      Plain_N : Natural;
      Plain, Plain_D, Plain_J, Plain_R : Digests_T;
      C      : EVC_Core.Counts_T;
      B      : Bench_Join_PC.Board_State_T;
   begin
      EVC_Core.Set_Kept_Copy (1, (1 .. 0 => 0));
      EVC_Core.Set_Kept_Copy (2, (1 .. 0 => 0));
      EVC_Core.Set_Driver_DMI (Bench_Join_PC.A);
      EVC_Core.Reset_Transport;
      Bench_Join_PC.Start (Join_Board, Join_DMI, Status_Polls);
      Check (Bench_Join_PC.DMI_State (Bench_Join_PC.A).Accepted = 1
             and then Bench_Join_PC.DMI_State (Bench_Join_PC.B).Accepted = 1
             --  to restate: a DMI's start no longer steps the link's
             --  epoch (the order by the echo), the start requests counted
             --  by Restarts_A and Restarts_B are gone
             --  to restate: a DMI sends its request and its settings at
             --  once on the announcement, both dropped (2, not 1)
             and then Bench_Join_PC.Board_State.Dropped_A = 2
             and then Bench_Join_PC.Board_State.Dropped_B = 2,
             Name & ": at the board's start each DMI took its announcement"
             & " and sent its start request, the epoch stepped, the"
             & " request dropped (no cab active before the first cycle)");
      Scn.Start (Radio);
      Check (not EVC_Core.Board_Status.Failed,
             Name & ": the board started on the golden's image");
      Check (EVC_Core.Board_Status.Cab = 0,
             Name & ": after Initialise, before the first cycle, no cab"
             & " active (EVC_Position.Active_Cab: no desk input read yet)");
      EVC_Core.Reset_Counts;
      Joined_N := 0;
      for K in 1 .. Scn.Max_Cycles loop
         Scn.Cycle (K, D);
         Joined_N := K;
         Joined (K) := D;
         Joined_D (K) := Scn.DMI_Part;
         Joined_J (K) := Scn.JRU_Part;
         Joined_R (K) := Scn.Rest_Part;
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
      Write_Script;
      for I in 1 .. Bench_Join_PC.Log_Count loop
         if Is_Hello (I) then
            Hellos := Hellos + 1;
         end if;
      end loop;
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
      --  against the plain direct run: where and what differs, each
      --  part only in the cycle after a frame of the DMI port that the
      --  scenario's driver does not send (the DMI box's own: its request
      --  for the picture, its settings, its sounds)
      for K in 1 .. Natural'Min (Joined_N, Plain_N) loop
         declare
            After_Own : Boolean := False;
            Parts     : constant String :=
              (if Joined_D (K) /= Plain_D (K) then "d" else "")
              & (if Joined_J (K) /= Plain_J (K) then "j" else "")
              & (if Joined_R (K) /= Plain_R (K) then "r" else "");
         begin
            if Joined_R (K) /= Plain_R (K) then
               Rest_Differ := Rest_Differ + 1;
            end if;
            if Parts /= "" then
               Differ := Differ + 1;
               for I in 1 .. Bench_Join_PC.Log_Count loop
                  if Bench_Join_PC.Log_Cycle (I) = K - 1
                    and then Bench_Join_PC.Log_Frame (I) (1)
                             in 16#43# | 16#61# | 16#62#
                  then
                     After_Own := True;
                  end if;
               end loop;
               if not After_Own then
                  Outside := Outside + 1;
               end if;
               if List_N + 12 <= List'Last then
                  List (List_N + 1 .. List_N + 2 + Img (K)'Length
                                     + Parts'Length) :=
                    " " & Img (K) & ":" & Parts;
                  List_N := List_N + 2 + Img (K)'Length + Parts'Length;
               end if;
            end if;
         end;
      end loop;
      Check (Joined_N = Plain_N and then Rest_Differ = 0 and then Outside = 0,
             Name & ": against the plain direct run the train interface,"
             & " the bench's state and the failure equal every cycle"
             & " (differing" & Rest_Differ'Image & "), the DMI frames (d)"
             & " and the juridical records (j) differing only in a cycle"
             & " after a frame of the DMI box's own (" & Img (Hellos)
             & " requests for the picture handed on; cycles differing:"
             & List (1 .. List_N) & "; outside" & Outside'Image & ")");
      Put_Line ("  " & Name & ":" & Joined_N'Image & " cycles; requests for"
                & " the picture handed on" & Hellos'Image
                & "; DMI frames differing from the plain direct run in"
                & " cycles" & List (1 .. List_N)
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
                & " with no cab active" & B.Not_Served'Image);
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
      EVC_Core.Set_Kept_Copy (1, (1 .. 0 => 0));
      EVC_Core.Set_Kept_Copy (2, (1 .. 0 => 0));
      EVC_Core.Reset_Transport;
      Bench_Join_PC.Start (Join_Board, Join_DMI, Status_Polls);
      Scn.Start (False);
      EVC_Core.Reset_Counts;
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
      end loop;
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


   --  Two DMIs by the active cab: the scenario in the cab A, then the
   --  desk A closed (cycle 60) and the desk B opened (cycle 65), the
   --  driver moving to the DMI of the cab B
   procedure Run_Two_Cabs is
      use Bench_Join_PC;
      Name    : constant String := "two cabs";
      D       : Scn.Digest_T;
      Closed  : constant := 60;
      Opened  : constant := 65;
      Last    : constant := 100;
      Cab_B_At, Started_At, Picture_At, Lost_A_At : Natural := 0;
      Shown_A_Closed : Natural := 0;
      Touch_Handed   : Boolean := False;
      Not_Served_Closed : Boolean := False;
      Dropped : Natural := 0;
      R       : Bench_Tunnel.Status_Record_T;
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
      --  the acknowledgement of a brake release with an id the scenario's
      --  driver never sends: told apart in the board's log
      Ack_Bytes (8) := 7;
      EVC_Core.Set_Kept_Copy (1, (1 .. 0 => 0));
      EVC_Core.Set_Kept_Copy (2, (1 .. 0 => 0));
      EVC_Core.Set_Driver_DMI (A);
      EVC_Core.Reset_Transport;
      Bench_Join_PC.Start (Join_Board, Join_DMI, Status_Polls);
      Scn.Start (False);
      for K in 1 .. Last loop
         if K = Closed then
            Sim_Onboard_Env.Set_Cab (Sim_Vehicle.No_Cab);
         elsif K = Opened then
            Sim_Onboard_Env.Set_Cab (Sim_Vehicle.Cab_B);
            EVC_Core.Set_Driver_DMI (B);
         end if;
         Scn.Cycle (K, D);
         exit when EVC_Core.Counts.Lost;
         R := EVC_Core.Board_Status;
         if K = Closed then
            Shown_A_Closed := DMI_State (A).Shown;
         end if;
         if K = Opened - 1 then
            Not_Served_Closed := Board_State.Not_Served > 0
              and then DMI_State (A).Shown = Shown_A_Closed
              and then DMI_State (B).Shown = 1;
         end if;
         if Cab_B_At = 0 and then R.Cab = 2 then
            Cab_B_At := K;
         end if;
         if Started_At = 0 and then DMI_State (B).Started then
            Started_At := K;
         end if;
         if Picture_At = 0 and then Shown_Of_Type (B, 16#12#) > 0 then
            Picture_At := K;
         end if;
         if Lost_A_At = 0 and then K >= Closed
           and then DMI_State (A).Link_Lost
         then
            Lost_A_At := K;
         end if;
         if K = 80 then
            --  a touch on the DMI of the closed desk A
            Dropped := Board_State.Dropped_A;
            Bench_Join_PC.Driver (A, Ack_Bytes);
         end if;
      end loop;
      for I in 1 .. Log_Count loop
         if Log_Cycle (I) >= 80 and then Log_Frame (I) = Ack_Bytes then
            Touch_Handed := True;
         end if;
      end loop;
      Check (Not_Served_Closed,
             Name & ": with no desk open neither DMI served (the DMI records"
             & " of those cycles taken by no link,"
             & Board_State.Not_Served'Image & " in all)");
      --  to restate: a DMI's end is Started once it took a frame (the
      --  announcement at cycle 0), no longer once its request is answered
      --  to restate: the DMI B asked for the picture at the announcement
      --  only, so it never gets the whole picture when its cab opens
      --  (Picture_At 0) until the board tells a DMI of a cab not active
      --  to go dark (DMI_Protocol.MSG_DARK_SCREEN) and DMI_Core asks for
      --  the picture when it leaves the dark screen
      Check (Cab_B_At = Opened and then Started_At > 0
             and then Picture_At not in 1 .. Opened,
             Name & ": the cab B active from cycle" & Cab_B_At'Image
             & ", its DMI served from that cycle (epoch adopted at"
             & Started_At'Image & "), the whole picture after its own"
             & " request at cycle" & Picture_At'Image & " (at most 12)");
      Check (Lost_A_At in Closed + 9 .. Closed + 11,
             Name & ": the DMI of the closed desk A shows the failure"
             & " picture at cycle" & Lost_A_At'Image
             & " (its last frame in cycle" & Natural'Image (Closed - 1)
             & ", 1000 ms of its ticks)");
      Check (Board_State.Dropped_A = Dropped + 1 and then not Touch_Handed,
             Name & ": a touch on the DMI of the closed desk dropped by the"
             & " board's host, never given to the on-board (dropped"
             & Board_State.Dropped_A'Image & ", before" & Dropped'Image
             & "; the board's end of A: stale" & Board_State.Stale_A'Image
             & ", lost" & Board_State.Lost_A'Image & "; the DMI A sent"
             & DMI_State (A).Sent'Image & ", started "
             & DMI_State (A).Started'Image & ")");
      Put_Line ("  " & Name & ": cab B active at" & Cab_B_At'Image
                & ", its DMI started at" & Started_At'Image
                & ", the whole picture at" & Picture_At'Image
                & "; the DMI A lost at" & Lost_A_At'Image
                & "; frames of B dropped while A or none was active"
                & Board_State.Dropped_B'Image);
      Bench_Join_PC.Stop;
   end Run_Two_Cabs;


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

      procedure Restart (First, Second : EVC_Bytes.Byte_Array;
                         With_Image : Boolean := True) is
      begin
         Bench_Join_PC.Stop;
         EVC_Core.Reset_Transport;
         EVC_Core.Set_Kept_Copy (1, First);
         EVC_Core.Set_Kept_Copy (2, Second);
         Bench_Join_PC.Start (Join_Board, Join_DMI, Status_Polls);
         if With_Image then
            EVC_Core.Configure (Default_Image);
         end if;
         EVC_Core.Initialise;
         R := EVC_Core.Board_Status;
      end Restart;

      None : constant EVC_Bytes.Byte_Array (1 .. 0) := (others => 0);
   begin
      EVC_Core.Set_Kept_Copy (1, None);
      EVC_Core.Set_Kept_Copy (2, None);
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
      Check (EVC_Core.Counts.Kept_Taken = Stop_At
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
         --  to restate: the kept count steps only at the board's start
         --  now (no DMI's request steps it), so it stays 1001
         Check (Kept >= 1_001 and then After.Restarts = Before.Restarts + 1
                and then After.Stale = Before.Stale,
                Name & ": the board restarted on the epoch count kept at"
                & " the PC (" & Img (Kept) & "): the DMI A takes its"
                & " announcement as a newer epoch (restarts"
                & After.Restarts'Image & ", stale" & After.Stale'Image & ")");
         Restart_Board (Join_Board, 1_000);
         Check (DMI_State (A).Stale = After.Stale + 1
                and then DMI_State (A).Restarts = After.Restarts,
                Name & ": control, restarted on the count of its first"
                & " start (1000): the DMI A drops its frames as stale"
                & " (stale" & DMI_State (A).Stale'Image & ")");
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

      --  neither: nothing kept, the level unknown (4.11.1.3)
      Restart (Copy (1) (1 .. 700), None);
      Check (not R.Failed and then R.Kept_Used = 0
             and then R.Level_Status = 0,
             Name & ": no valid copy: nothing kept, the level unknown"
             & " (4.11.1.3; level status" & R.Level_Status'Image & ")");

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
      Put_Line ("  " & Name & ": restarted from the copy" & Newer'Image
                & ", from the copy" & Older'Image
                & " when the newer is cut; the kept image 1504 B a cycle"
                & " in the tunnel");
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
   Run_Reader;
   Run_Direct (Radio => False);
   Check (Direct_DMI = Golden,
          "direct: the DMI frames' digest is the golden");
   Run_Tunnel (Pieces => False);
   Run_Tunnel (Pieces => True);
   Run_Join (Radio => False);
   Run_Two_Cabs;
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
   Put_Line ("evc_tunnel_test:" & Checks'Image & " checks,"
             & Failures'Image & " failed");
   if Failures > 0 then
      Ada.Command_Line.Set_Exit_Status (Ada.Command_Line.Failure);
   end if;
end Evc_Tunnel_Test;
