with ETCS_Catalogue;
with ETCS_Message;
with ETCS_Message_Catalogue;
with ETCS_Track_Packets.P15;
with ETCS_Track_Packets.P21;
with ETCS_Track_Packets.P27;
with ETCS_Track_Packets.P49;
with ETCS_Track_Packets.P74;
with ETCS_Track_Packets.P136;
with ETCS_Variables;
with EVC_Bytes;
with EVC_Core;
with EVC_Levels;
with EVC_Modes;              use EVC_Modes;
with EVC_Movement_Authority;
with EVC_Procedures;
with EVC_Radio;
with EVC_Radio_Authority;
with EVC_Stored_Information;
with EVC_Text_Messages;
with EVC_Track_Conditions;
with EVC_Track_Description;
with EVC_Test_Authority;
with EVC_Test_Levels;
with EVC_Test_Support;       use EVC_Test_Support;
with Interfaces;             use Interfaces;
with Sim_Telegrams;

package body EVC_Test_Shortening is

   package MCat renames ETCS_Message_Catalogue;
   package MAu renames EVC_Movement_Authority;
   package SI renames EVC_Stored_Information;
   package T15 renames ETCS_Track_Packets.P15;
   package T49 renames ETCS_Track_Packets.P49;
   package T136 renames ETCS_Track_Packets.P136;

   Max : constant Natural := EVC_Track_Description.Max_Suitability;

   --  The service brake commanded on the train interface's output
   function SB_On return Boolean is
     (TIU_Out /= 16#FFFF# and then TIU_Out mod 256 / 2 mod 2 = 1);

   --  The EOA of the stored MA (cm from the start), -1 without one
   function Last return Integer_64 is
     (if MAu.MA.Present and then MAu.MA.Count > 0
      then Est (MAu.MA.Sections (MAu.MA.Count).Finish) else -1);

   --  The records of a shortening refused or left unstored
   function Short_N return Natural is
     (SI_Seen (SI.Info_MA, SI.Change_Short_Refused));

   --  The route suitability data stored
   function Suit_N return Natural is
      C : Natural := 0;
   begin
      for S of EVC_Track_Description.Suitability loop
         if S.Used then
            C := C + 1;
         end if;
      end loop;
      return C;
   end Suit_N;

   --  The on-board's T_TRAIN now (a time stamp, 3.16.3.1)
   function Stamp return ETCS_Variables.T_TRAIN_T is
     (EVC_Radio.T_Train_At (Unsigned_64 (EVC_Core.Time_Ms)));

   --  A packet 70 of 1 + N loading gauges from D_M on, 10 m apart, or
   --  with Axle one axle load category at D_M
   function Suit (D_M : Natural; N : Natural; Axle : Boolean := False)
                  return T70.Packet_T is
      RS : T70.Packet_T;
   begin
      RS.Q_DIR := 1;
      RS.Q_SCALE := 1;
      RS.Q_TRACKINIT := 0;
      RS.Has_D_SUITABILITY := True;
      RS.D_SUITABILITY := ETCS_Variables.D_SUITABILITY_T (D_M);
      if Axle then
         RS.Q_SUITABILITY := 1;
         RS.Has_M_LINEAXLELOADCAT := True;
         RS.M_LINEAXLELOADCAT := 7;
      else
         RS.Q_SUITABILITY := 0;
         RS.Has_M_LINEGAUGE := True;
         RS.M_LINEGAUGE := 1;
      end if;
      RS.N_ITER := ETCS_Variables.N_ITER_T (N);
      for K in 1 .. N loop
         RS.D_SUITABILITY_List (K) :=
           (D_SUITABILITY => 10, Q_SUITABILITY => 0,
            Has_M_LINEGAUGE => True, M_LINEGAUGE => 1, others => <>);
      end loop;
      return RS;
   end Suit;

   --  Packet 15 with the sections of a packet 12 of MA_Of (no timer, no
   --  danger point, no overlap: 7.4.2.4, 7.4.2.5)
   function To_P15 (X : T12.Packet_T) return T15.Packet_T is
      Y : T15.Packet_T;
   begin
      Y.Q_DIR := X.Q_DIR;
      Y.Q_SCALE := X.Q_SCALE;
      Y.V_EMA := X.V_EMA;
      Y.T_EMA := X.T_EMA;
      Y.N_ITER := X.N_ITER;
      for I in Y.L_SECTION_List'Range loop
         Y.L_SECTION_List (I).L_SECTION := X.L_SECTION_List (I).L_SECTION;
      end loop;
      Y.L_ENDSECTION := X.L_ENDSECTION;
      return Y;
   end To_P15;

   --  Level 1 in FS: the group 10 at 100 m (four balises) gives the SSP,
   --  the gradients, an MA of two sections to 500 m and to the EOA at
   --  1900 m, the linking of the next main signal's group 20 at 1000 m
   --  and of the group 30 at 1200 m, and Fill loading gauges in two
   --  packets 70, from 1400 m and from 1600 m, 10 m apart (the store holds
   --  Max_Suitability, 32: with Fill 32 it is full, the last at 1750 m);
   --  with Order also level 2 announced at 400 m and the RBC's session
   --  established. Run to 150 m
   --  A packet 49 into W, the list of balise groups for the SH area: the
   --  group NID_BG
   procedure Put_SH_List (W : in out Writer_T; NID_BG : Natural) is
      P49 : T49.Packet_T;
      OK  : Boolean;
   begin
      P49.Q_DIR := 2;
      P49.N_ITER := 1;
      P49.Q_NEWCOUNTRY_List (1).NID_BG := ETCS_Variables.NID_BG_T (NID_BG);
      T49.Encode (P49, W, OK);
      Check (OK, "shortening runs: packet 49 encoded");
   end Put_SH_List;

   --  List: the group 10 also gives a list of balise groups for the SH
   --  area (the group 30)
   procedure Lay (Fill : Natural; Order : Boolean; Name : String;
                  List : Boolean := False) is
   begin
      Start_X;
      if Order then
         EVC_Core.Set_Mode_For_Test (M_FS, L1);
      end if;
      Add_Group (With_Links (Group (10, 100, Balises => 4),
                             Link_To ((900, 200), (20, 30), Locacc => 12)));
      Add_Group (Group (20, 1_000));
      Add_Group (Group (30, 1_200));
      Carry (1, 0, SSP ((1 => (0, 100, False))));
      Carry (1, 0, Grad ((1 => (0, 0))));
      if Order then
         Carry (1, 0, EVC_Test_Levels.Order
                        (ETCS_Variables.M_LEVELTR_Level_2, 300));
      end if;
      Carry (1, 1, MA_Of ((400, 1_400)));
      if List then
         declare
            W : Writer_T;
         begin
            Put_SH_List (W, 30);
            Finish_Carry (1, 0, W, True);
         end;
      end if;
      if Fill > 0 then
         Carry (1, 0, Suit (1_300, Fill / 2 - 1));
         Carry (1, 1, Suit (1_500, Fill - Fill / 2 - 1));
      end if;
      Check (Encodes_OK, Name & "the telegrams encoded");
      if Order then
         EVC_Test_Authority.Establish_Session;
      end if;
      Run_X (15_000);
      Check (EVC_Core.Mode = M_FS and then MAu.MA.Count = 2
             and then Last = 190_000 and then Suit_N = Fill
             and then (not Order or else EVC_Levels.Announced),
             Name & "FS, the MA to 1900 m, the route suitability data "
             & "stored, got" & EVC_Core.Mode'Image & Last'Image
             & Suit_N'Image);
   end Lay;

   --  A session with a radio infill unit
   procedure RIU is
   begin
      EVC_Radio.Set_Peer (1, (NID_C => 123, NID_RBC => 77), 0,
                          ETCS_Catalogue.RIU);
      EVC_Radio.Set_State (1, EVC_Radio.Established);
      EVC_Radio.Set_Version (1, 48);
   end RIU;

   --  Message 37 of the radio infill unit (LRBG 10): a packet 136 naming
   --  the group 20, an MA of sections of these lengths from it and, with
   --  Axle, an axle load category 100 m beyond it (1100 m)
   function M37 (Lengths : Nat_List; Axle : Boolean)
                 return EVC_Bytes.Byte_Array is
      W   : Writer_T;
      V   : ETCS_Message.Value_Array := (others => 0);
      OK  : Boolean;
      All_OK : Boolean;
      P   : T136.Packet_T;
   begin
      V (3) := Unsigned_64 (Stamp);
      V (5) := 123;
      V (6) := 10;
      Start_Message (W, MCat.Track_M37, V);
      P.Q_DIR := 2;
      P.NID_BG := 20;
      T136.Encode (P, W, OK);
      All_OK := OK;
      T12.Encode (MA_Of (Lengths), W, OK);
      All_OK := All_OK and then OK;
      if Axle then
         T70.Encode (Suit (100, 0, Axle => True), W, OK);
         All_OK := All_OK and then OK;
      end if;
      Check (All_OK, "shortening runs: message 37 encoded");
      return Message_Bytes (W);
   end M37;

   --  A packet 80 of N LS profiles from D_M on, 10 m long, 20 m apart
   function Many_Profiles (D_M, N : Natural) return T80.Packet_T is
      P : T80.Packet_T;
   begin
      P.Q_DIR := 1;
      P.Q_SCALE := 1;
      P.D_MAMODE := ETCS_Variables.D_MAMODE_T (D_M);
      P.M_MAMODE := 2;
      P.V_MAMODE := 6;
      P.L_MAMODE := 10;
      P.L_ACKMAMODE := 10;
      P.N_ITER := ETCS_Variables.N_ITER_T (N - 1);
      for K in 1 .. N - 1 loop
         P.D_MAMODE_List (K) := (D_MAMODE => 20, M_MAMODE => 2,
                                 V_MAMODE => 6, L_MAMODE => 10,
                                 L_ACKMAMODE => 10, Q_MAMODE => 0);
      end loop;
      return P;
   end Many_Profiles;

   --  The mode profiles stored
   function Modes_N return Natural is
      C : Natural := 0;
   begin
      for I in 1 .. MAu.Max_Mode_Profiles loop
         if MAu.Mode_Profiles (I).Used then
            C := C + 1;
         end if;
      end loop;
      return C;
   end Modes_N;

   --  Message 3 of the RBC (LRBG 10): an MA of one section of Length_M
   --  from the group 10 and an axle load category at 1100 m; with Modes
   --  that many LS profiles from 1300 m (Many_Profiles)
   function M3 (Length_M : Natural; Modes : Natural := 0)
                return EVC_Bytes.Byte_Array is
      W   : Writer_T;
      V   : ETCS_Message.Value_Array := (others => 0);
      OK  : Boolean;
      All_OK : Boolean;
   begin
      V (3) := Unsigned_64 (Stamp);
      V (5) := 123;
      V (6) := 10;
      Start_Message (W, MCat.Track_M3, V);
      T15.Encode (To_P15 (MA_Of ((1 => Length_M))), W, OK);
      All_OK := OK;
      T70.Encode (Suit (1_000, 0, Axle => True), W, OK);
      All_OK := All_OK and then OK;
      if Modes > 0 then
         T80.Encode (Many_Profiles (1_200, Modes), W, OK);
         All_OK := All_OK and then OK;
      end if;
      Check (All_OK, "shortening runs: message 3 encoded");
      return Message_Bytes (W);
   end M3;

   --  The records Change_Short_Refused among the stored information's
   --  events at the end of the cycle of the level 2 transition (Watch)
   Held_Short : Natural := 0;

   --  Cycles of 40 cm (the train interface's speed is 10 m/s) up to
   --  To_Cm: the first in which the service brake is on the train
   --  interface and the first in level 2 (0: none), counted from 1; the
   --  reports of an error to session 1 (packet 4, Balise_Error_Reports)
   --  of every cycle added up in Reports, Error the M_ERROR of the last
   --  (999: none)
   procedure Watch (To_Cm          : Integer_64;
                    SB_At, L2_At   : out Natural;
                    Reports, Error : out Natural)
   is
      C       : Natural := 0;
      R, E    : Natural;
   begin
      SB_At := 0;
      L2_At := 0;
      Reports := 0;
      Error := 999;
      while Train_Cm < To_Cm loop
         Step_X (40);
         C := C + 1;
         Balise_Error_Reports (0, R, E);
         Reports := Reports + R;
         if R > 0 then
            Error := E;
         end if;
         if SB_At = 0 and then SB_On then
            SB_At := C;
         end if;
         if L2_At = 0 and then EVC_Levels.Level = L2 then
            L2_At := C;
            Held_Short := 0;
            for I in 1 .. SI.Event_Count loop
               if SI.Event (I).Info = SI.Info_MA
                 and then SI.Event (I).Change = SI.Change_Short_Refused
               then
                  Held_Short := Held_Short + 1;
               end if;
            end loop;
         end if;
      end loop;
   end Watch;

   --  Two cycles at standstill after a refused shortening
   procedure Standstill (Name : String) is
   begin
      Stand;
      Stand;
      Check (MAu.MA.Withdrawn and then not SB_On,
             Name & "at standstill the MA shortened to the train, the "
             & "brake released (3.16.2.4.4.2 by analogy), got"
             & MAu.MA.Withdrawn'Image & SB_On'Image);
   end Standstill;

   type Expect_T is (Taken, Refused, Ignored);

   --  The message 37 of Lengths with its axle load given at 150 m with
   --  Fill gauges stored, watched to 190 m; Taken: Stored data and the EOA
   --  at EOA_M m, no brake, no record; Refused: the stores and the MA as
   --  before, the record, the brake; Ignored: as before, no brake, no
   --  record; never a report to the radio infill unit
   procedure Infill_Run (Fill    : Natural;
                         Lengths : Nat_List;
                         Expect  : Expect_T;
                         Stored  : Natural;
                         EOA_M   : Integer_64;
                         Axle    : Boolean := True)
   is
      Name : constant String :=
        "infill shortening" & Fill'Image & Lengths'Length'Image
        & Lengths (Lengths'Last)'Image & ": ";
      S0                  : Natural;
      SB_At, L2_At, C, E  : Natural;
   begin
      Lay (Fill, False, Name);
      RIU;
      S0 := Short_N;
      Give_Radio_Message (1, M37 (Lengths, Axle));
      Watch (19_000, SB_At, L2_At, C, E);
      case Expect is
         when Taken =>
            Check (Suit_N = Stored and then Last = EOA_M * 100
                   and then SB_At = 0 and then Short_N = S0 and then C = 0,
                   Name & "taken, the stores and the EOA, no brake, no "
                   & "record, got" & Suit_N'Image & Last'Image
                   & SB_At'Image & Short_N'Image & C'Image);
         when Refused =>
            Check (Suit_N = Stored and then Last = 190_000
                   and then Short_N = S0 + 1 and then SB_At = 1
                   and then C = 0,
                   Name & "refused with its shortening: the stores and the "
                   & "MA as before, Change_Short_Refused, the service brake "
                   & "in the message's cycle, the unit not informed, got"
                   & Suit_N'Image & Last'Image & Short_N'Image
                   & SB_At'Image & C'Image);
            Standstill (Name);
         when Ignored =>
            Check (Suit_N = Stored and then Last = 190_000
                   and then Short_N = S0 and then SB_At = 0 and then C = 0,
                   Name & "ignored as before: no brake, no record, no "
                   & "report, got" & Suit_N'Image & Last'Image
                   & Short_N'Image & SB_At'Image & C'Image);
      end case;
      EVC_Track_Description.Clear;
      EVC_Track_Conditions.Clear;
      EVC_Core.Initialise;
   end Infill_Run;

   procedure Scenario_Infill_Room is
   begin
      --  to 1300 m (the stored EOA 1900 m): the deletion removes the 32
      --  gauges from 1400 m on; full or one below, the same stores after
      Infill_Run (Max, (1 => 300), Taken, 1, 1_300);
      Infill_Run (Max - 1, (1 => 300), Taken, 1, 1_300);
      --  to 1800 m: the deletion leaves the gauges (to 1750 m)
      Infill_Run (Max, (300, 500), Refused, Max, 1_900);
      Infill_Run (Max - 1, (300, 500), Taken, Max, 1_800);
      --  to 2300 m, no shortening, no room
      Infill_Run (Max, (300, 1_000), Ignored, Max, 1_900);
   end Scenario_Infill_Room;

   procedure Scenario_Infill_Not_Joinable is
      Short : constant Nat_List (1 .. 32) := (others => 10);
      Long  : constant Nat_List (1 .. 32) := (others => 40);
   begin
      --  1 + 1 + 32 sections for a store of 32: to 1320 m, a shortening
      Infill_Run (0, Short, Refused, 0, 1_900, Axle => False);
      --  to 2280 m, extending
      Infill_Run (0, Long, Ignored, 0, 1_900, Axle => False);
   end Scenario_Infill_Not_Joinable;

   --  The message 3 to 100 + Length_M m given at 150 m, kept, released at
   --  the transition at 400 m, watched to 450 m
   procedure Released_Run (Fill     : Natural;
                           Length_M : Natural;
                           Expect   : Expect_T;
                           Stored   : Natural;
                           EOA_M    : Integer_64)
   is
      Name : constant String :=
        "released shortening" & Fill'Image & Length_M'Image & ": ";
      S0                 : Natural;
      SB_At, L2_At, C, E : Natural;
   begin
      Lay (Fill, True, Name);
      S0 := Short_N;
      Give_Radio_Message (1, M3 (Length_M));
      Step_X (40);
      Check (EVC_Radio_Authority.Buffered = 1,
             Name & "the RBC's message kept for the level 2 transition "
             & "(4.8.3 [2], 4.8.5.1), got" & EVC_Radio_Authority.Buffered'Image);
      Watch (45_000, SB_At, L2_At, C, E);
      Check (L2_At > 0 and then EVC_Radio_Authority.Buffered = 0,
             Name & "level 2 at 400 m, the message released (4.8.5.5)");
      case Expect is
         when Taken =>
            Check (Suit_N = Stored and then Last = EOA_M * 100
                   and then SB_At = 0 and then Short_N = S0 and then C = 0,
                   Name & "taken, the stores and the EOA, no brake, no "
                   & "report, got" & Suit_N'Image & Last'Image
                   & SB_At'Image & Short_N'Image & C'Image);
         when Refused =>
            Check (Suit_N = Stored and then Last = 190_000
                   and then SB_At = L2_At
                   and then C = 1 and then E = 3,
                   Name & "refused with its shortening: the stores and the "
                   & "MA as before, M_ERROR 3, the service brake in the "
                   & "release's cycle (EVC_Core.Stored.React_To_Released), "
                   & "got"
                   & Suit_N'Image & Last'Image & SB_At'Image
                   & L2_At'Image & C'Image & E'Image);
            --  the record Change_Short_Refused among the stored
            --  information's events at the end of the release's cycle
            --  reaches the JRU once (EVC_Core.Stored.Release_Transition_
            --  Buffer puts the release's events before the next Evaluate
            --  clears them)
            Check (Held_Short = 1 and then Short_N = S0 + 1,
                   Name & "the record of the refused shortening made and "
                   & "recorded once, got" & Held_Short'Image
                   & Short_N'Image);
            Standstill (Name);
         when Ignored =>
            Check (Suit_N = Stored and then Last = 190_000
                   and then Short_N = S0 and then SB_At = 0
                   and then C = 1 and then E = 3,
                   Name & "refused without a shortening: M_ERROR 3, no "
                   & "brake, no record, got" & Suit_N'Image & Last'Image
                   & Short_N'Image & SB_At'Image & C'Image & E'Image);
      end case;
      EVC_Track_Description.Clear;
      EVC_Track_Conditions.Clear;
      EVC_Core.Initialise;
   end Released_Run;

   --  A.3.4.1.3 [9] with 3.8.5.1.5: the list of group 10 stored, the
   --  RBC's message 3 with an MA shortened to 1100 m, With_List with a
   --  list of its own (the group 40), kept for the level 2 transition
   --  and released at 400 m: the stored list deleted, the message's own
   --  taken after the deletion (EVC_Procedures.Take_MA_SH_List in the
   --  procedures' step, after the release's EVC_Core.Stored.Apply_Cut)
   procedure Released_List_Run (With_List : Boolean) is
      Name : constant String :=
        "released SH list " & With_List'Image & ": ";
      SB_At, L2_At, C, E : Natural;
      W  : Writer_T;
      V  : ETCS_Message.Value_Array := (others => 0);
      OK : Boolean;
   begin
      Lay (0, True, Name, List => True);
      Check (EVC_Procedures.SH_List_Stored,
             Name & "the list of the group 10 stored (4.4.8.1.1 a)");
      V (3) := Unsigned_64 (Stamp);
      V (5) := 123;
      V (6) := 10;
      Start_Message (W, MCat.Track_M3, V);
      T15.Encode (To_P15 (MA_Of ((1 => 1_000))), W, OK);
      Check (OK, Name & "packet 15 encoded");
      if With_List then
         Put_SH_List (W, 40);
      end if;
      Give_Radio_Message (1, Message_Bytes (W));
      Watch (45_000, SB_At, L2_At, C, E);
      Check (L2_At > 0 and then EVC_Radio_Authority.Buffered = 0
             and then Last = 110_000,
             Name & "level 2 at 400 m, the message released, the MA "
             & "shortened to 1100 m, got" & Last'Image);
      Check (EVC_Procedures.SH_List_Stored = With_List,
             Name & "the stored list deleted ([9]), the message's own "
             & "kept (3.8.5.1.5)");
      EVC_Core.Initialise;
   end Released_List_Run;

   procedure Scenario_Released_Own is
   begin
      Released_List_Run (False);
      Released_List_Run (True);
   end Scenario_Released_Own;

   --  Message 3 of the RBC (LRBG 10): an MA of one section of Length_M,
   --  With_Text a fixed text (packet 74) shown from 1300 m to 1600 m
   function M3_Text (Length_M : Natural; With_Text : Boolean)
     return EVC_Bytes.Byte_Array
   is
      W      : Writer_T;
      V      : ETCS_Message.Value_Array := (others => 0);
      OK     : Boolean;
      All_OK : Boolean;
      C      : Sim_Telegrams.Text_Conditions_T;
   begin
      V (3) := Unsigned_64 (Stamp);
      V (5) := 123;
      V (6) := 10;
      Start_Message (W, MCat.Track_M3, V);
      T15.Encode (To_P15 (MA_Of ((1 => Length_M))), W, OK);
      All_OK := OK;
      ETCS_Track_Packets.P21.Encode (Grad ((1 => (0, 0))), W, OK);
      All_OK := All_OK and then OK;
      ETCS_Track_Packets.P27.Encode (SSP ((1 => (0, 100, False))), W, OK);
      All_OK := All_OK and then OK;
      if With_Text then
         C.D_M := 1_200;
         C.L_M := 300;
         ETCS_Track_Packets.P74.Encode
           (Sim_Telegrams.Fixed_Text (0, C), W, OK);
         All_OK := All_OK and then OK;
      end if;
      Check (All_OK, "shortening runs: message 3 with a text encoded");
      return Message_Bytes (W);
   end M3_Text;

   --  3.8.5.1.5 with 4.8.5.6 b), A.3.4.1.3 [8]: two messages of the RBC
   --  kept for the level 2 transition, released at 400 m in their order:
   --  the first with a text from 1300 m, the second with an MA to 1100 m
   --  when Short (else to 1900 m); then an MA to 1900 m and the train run
   --  to 1400 m: the text of the earlier message, beyond the new SvL, is
   --  deleted by the shortening (not shown), shown without it
   procedure Released_Text_Run (Short : Boolean) is
      Name : constant String := "released text " & Short'Image & ": ";
   begin
      Lay (0, True, Name);
      Give_Radio_Message (1, M3_Text (1_800, True));
      Step_X (40);
      Give_Radio_Message (1, M3_Text ((if Short then 1_000 else 1_800),
                                      False));
      Step_X (40);
      Check (EVC_Radio_Authority.Buffered = 2,
             Name & "the two messages kept for the transition, got"
             & EVC_Radio_Authority.Buffered'Image);
      Run_X (45_000);
      Check (EVC_Radio_Authority.Buffered = 0
             and then Last = (if Short then 110_000 else 190_000),
             Name & "released, the EOA, got" & Last'Image);
      Give_Radio_Message (1, M3_Text (1_800, False));
      Run_X (50_000);
      Check (Last = 190_000,
             Name & "the MA to 1900 m taken at 500 m, got" & Last'Image
             & EVC_Core.Mode'Image);
      Run_X (140_000);
      Check (Last = 190_000
             and then (EVC_Text_Messages.Displayed > 0) = not Short,
             Name & "at 1400 m the earlier message's text shown only "
             & "without the shortening, got" & Last'Image
             & EVC_Text_Messages.Displayed'Image);
      EVC_Core.Initialise;
   end Released_Text_Run;

   procedure Scenario_Released_Text is
   begin
      Released_Text_Run (False);
      Released_Text_Run (True);
   end Scenario_Released_Text;

   procedure Scenario_Released_Room is
   begin
      Released_Run (Max, 1_100, Taken, 1, 1_200);
      Released_Run (Max - 1, 1_100, Taken, 1, 1_200);
      Released_Run (Max, 1_700, Refused, Max, 1_900);
      Released_Run (Max - 1, 1_700, Taken, Max, 1_800);
      Released_Run (Max, 2_400, Ignored, Max, 1_900);
   end Scenario_Released_Room;

   --  The same message 3 received in level 2 with the train moving: the
   --  transition at 400 m with nothing kept, the message given at 450 m,
   --  watched to 500 m
   procedure Direct_Run (Fill     : Natural;
                         Length_M : Natural;
                         Expect   : Expect_T;
                         Stored   : Natural;
                         EOA_M    : Integer_64;
                         Modes    : Natural := 0)
   is
      Name : constant String :=
        "radio shortening" & Fill'Image & Length_M'Image & Modes'Image
        & ": ";
      S0                 : Natural;
      SB_At, L2_At, C, E : Natural;
   begin
      Lay (Fill, True, Name);
      Watch (45_000, SB_At, L2_At, C, E);
      Check (L2_At > 0 and then SB_At = 0 and then Last = 190_000,
             Name & "level 2 at 400 m, the MA of level 1 kept, no brake");
      S0 := Short_N;
      Give_Radio_Message (1, M3 (Length_M, Modes));
      Watch (50_000, SB_At, L2_At, C, E);
      case Expect is
         when Taken =>
            Check (Suit_N = Stored and then Last = EOA_M * 100
                   and then SB_At = 0 and then Short_N = S0 and then C = 0
                   and then Modes_N = Modes,
                   Name & "taken, the stores, the EOA and the mode "
                   & "profiles, no brake, no report, got" & Suit_N'Image
                   & Last'Image & SB_At'Image & Short_N'Image & C'Image
                   & Modes_N'Image);
         when Refused =>
            Check (Suit_N = Stored and then Last = 190_000
                   and then Short_N = S0 + 1 and then SB_At = 1
                   and then C = 1 and then E = 3,
                   Name & "refused with its shortening: the stores and the "
                   & "MA as before, M_ERROR 3, Change_Short_Refused, the "
                   & "service brake in the message's cycle, got"
                   & Suit_N'Image & Last'Image & Short_N'Image
                   & SB_At'Image & C'Image & E'Image);
            Standstill (Name);
         when Ignored =>
            Check (Suit_N = Stored and then Last = 190_000
                   and then Short_N = S0 and then SB_At = 0
                   and then C = 1 and then E = 3,
                   Name & "refused without a shortening: M_ERROR 3, no "
                   & "brake, no record, got" & Suit_N'Image & Last'Image
                   & Short_N'Image & SB_At'Image & C'Image & E'Image);
      end case;
      EVC_Track_Description.Clear;
      EVC_Track_Conditions.Clear;
      EVC_Core.Initialise;
   end Direct_Run;

   procedure Scenario_Radio_Moving is
   begin
      Direct_Run (Max, 1_100, Taken, 1, 1_200);
      Direct_Run (Max - 1, 1_100, Taken, 1, 1_200);
      Direct_Run (Max, 1_700, Refused, Max, 1_900);
      Direct_Run (Max - 1, 1_700, Taken, Max, 1_800);
      Direct_Run (Max, 2_400, Ignored, Max, 1_900);
   end Scenario_Radio_Moving;

   --  3.16.1.4, 3.12.4.3: a message 3 whose packet 80 brings more mode
   --  profiles than the store holds (Max_Mode_Profiles 16; N_ITER 5
   --  bits, 32 a packet) refused as a whole: without a shortening
   --  M_ERROR 3 and no brake, with one the service brake as well; 16
   --  taken with every profile
   procedure Scenario_Radio_Mode_Room is
      Most : constant Natural := MAu.Max_Mode_Profiles;
   begin
      Direct_Run (0, 2_400, Taken, 1, 2_500, Modes => Most);
      Direct_Run (0, 2_400, Ignored, 0, 1_900, Modes => Most + 1);
      Direct_Run (0, 1_700, Taken, 1, 1_800, Modes => Most);
      Direct_Run (0, 1_700, Refused, 0, 1_900, Modes => Most + 1);
   end Scenario_Radio_Mode_Room;

   --  Level 1: the group 10 at 100 m gives the SSP, gradients ending at
   --  100 + Grad_End_M m, an MA of a limit of authority (V_EMA 20 km/h) to
   --  1900 m and 32 loading gauges from 2100 m to 2450 m (the store full,
   --  all beyond the EOA); the group 20 at 200 m an MA with no LOA to
   --  2000 m, which shortens the stored one (3.8.5.2.4: the stored MA is
   --  a LOA), and an axle load category at 300 m. Its deletion at its SvL
   --  (2000 m) removes the 32: room after it, so the deletion runs first;
   --  its MA is then stored only if the gradients cover it (3.7.2.3)
   procedure Unstored_Run (Grad_End_M : Natural) is
      Name : constant String :=
        "unstored shortening" & Grad_End_M'Image & ": ";
      LOA          : T12.Packet_T := MA_Of ((1 => 1_800));
      S0           : Natural;
      C            : Natural := 0;
      SB_At, In_At : Natural := 0;
   begin
      LOA.V_EMA := 4;
      LOA.T_EMA := 1_023;
      Start_X;
      Add_Group (Group (10, 100));
      Add_Group (Group (20, 200));
      Carry (1, 0, SSP ((1 => (0, 100, False))));
      Carry (1, 0, Grad ((1 => (0, 0), 2 => (Grad_End_M, End_Mark))));
      Carry (1, 0, Suit (2_000, 15));
      Carry (1, 1, LOA);
      Carry (1, 1, Suit (2_200, 15));
      Carry (2, 0, MA_Of ((1 => 1_800)));
      Carry (2, 1, Suit (100, 0, Axle => True));
      Check (Encodes_OK, Name & "the telegrams encoded");
      Run_X (15_000);
      S0 := Short_N;
      Check (Suit_N = Max and then Last = 190_000 and then MAu.Is_LOA (MAu.MA),
             Name & "the LOA to 1900 m and the gauges stored, got"
             & Suit_N'Image & Last'Image);
      while Train_Cm < 30_000 loop
         Step_X (40);
         C := C + 1;
         if In_At = 0 and then Suit_N /= Max then
            In_At := C;
         end if;
         if SB_At = 0 and then SB_On then
            SB_At := C;
         end if;
      end loop;
      if Grad_End_M > 1_900 then
         Check (Suit_N = 1 and then Last = 200_000 and then SB_At = 0
                and then Short_N = S0,
                Name & "the control: the deletion run, the MA stored, no "
                & "brake, got" & Suit_N'Image & Last'Image & SB_At'Image);
      else
         Check (Suit_N = 1 and then Last = 190_000
                and then Short_N = S0 + 1 and then In_At > 0
                and then SB_At = In_At,
                Name & "the deletion run and the MA not covered, so not "
                & "stored (3.7.2.3): Change_Short_Refused, the service "
                & "brake in the group's cycle (Note_Unstored), got"
                & Suit_N'Image & Last'Image & Short_N'Image & In_At'Image
                & SB_At'Image);
         Standstill (Name);
      end if;
      EVC_Track_Description.Clear;
      EVC_Track_Conditions.Clear;
      EVC_Core.Initialise;
   end Unstored_Run;

   procedure Scenario_Unstored is
   begin
      Unstored_Run (1_850);
      Unstored_Run (2_050);
   end Scenario_Unstored;

   procedure Run_All is
   begin
      Scenario_Infill_Room;
      Scenario_Infill_Not_Joinable;
      Scenario_Released_Room;
      Scenario_Released_Own;
      Scenario_Released_Text;
      Scenario_Radio_Moving;
      Scenario_Radio_Mode_Room;
      Scenario_Unstored;
   end Run_All;

end EVC_Test_Shortening;
