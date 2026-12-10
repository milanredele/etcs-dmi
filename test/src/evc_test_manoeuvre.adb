--  ETCS on-board (EVC) regression: Supervised Manoeuvre, implementation.

with ETCS_Bits;
with ETCS_Catalogue;
with ETCS_Message;
with ETCS_Message_Catalogue;
with ETCS_Track_Packets.P15;
with ETCS_Track_Packets.P21;
with ETCS_Track_Packets.P27;
with ETCS_Track_Packets.P41;
with Sim_Telegrams;
with EVC_Track_Description;
with ETCS_Track_Packets.P88;
with ETCS_Track_Packets.P65;
with ETCS_Track_Packets.P71;
with ETCS_Track_Packets.P131;
with ETCS_Train_Packets.P0;
with ETCS_Train_Packets.P1;
with ETCS_Train_Packets.P12;
with ETCS_Variables;
with EVC_Brake_Commands;
with EVC_Config;
with EVC_Core;
with EVC_DMI_Port;
with EVC_Distances;       use EVC_Distances;
with EVC_JRU_Records;
with EVC_Modes;           use EVC_Modes;
with EVC_Ports;           use EVC_Ports;
with EVC_Levels;
with EVC_Mission;
with EVC_Movement_Authority;
with EVC_Position;
with EVC_Procedures;
with EVC_Radio;
with EVC_Radio_Authority;
with EVC_SDM;
with EVC_Sessions;
with EVC_Stored_Information;
with EVC_Supervision_Input;
with EVC_System_Version;
with ETCS_Track_Packets.P2;
with EVC_Train_Data;
with EVC_Test_Authority;
with EVC_Test_Levels;
with EVC_Test_Support;    use EVC_Test_Support;
with Interfaces;          use Interfaces;

package body EVC_Test_Manoeuvre is

   package MCat renames ETCS_Message_Catalogue;
   use type MCat.Message_Kind_T;
   use type ETCS_Message.Status_T;

   --  A TIU frame of the safe consist length (EVC_Ports signal 15):
   --  value V, the lengths in front of the engine (nominal, min, max),
   --  then in rear of it, in metres
   function SCL_Frame (V : Byte; F_Nom, F_Min, F_Max,
                       R_Nom, R_Min, R_Max : Natural := 0)
     return Byte_Array
   is
      L     : constant array (0 .. 5) of Natural :=
        (F_Nom, F_Min, F_Max, R_Nom, R_Min, R_Max);
      Frame : Byte_Array (1 .. TIU_SCL_Length) := (others => 0);
   begin
      Frame (1) := 15;
      Frame (2) := V;
      for K in L'Range loop
         Frame (3 + 2 * K) := Byte (L (K) mod 256);
         Frame (4 + 2 * K) := Byte (L (K) / 256);
      end loop;
      return Frame;
   end SCL_Frame;

   procedure Consist_Lost_In_SM;
   function Consist_Ack (Sent : Unsigned_64) return Byte_Array;

   procedure Scenario_Safe_Consist is
      Valid_Before : Boolean;
   begin
      Start_X;
      Stand_X (300);
      Check (not EVC_Train_Data.Consist_Available
             and then not EVC_Train_Data.Consist_Known
             and then EVC_Train_Data.Entry_Possible,
             "SCL: no safe consist length before the first TIU input");
      Check (Valid_TIU (SCL_Frame (1, 0, 0, 0, 400, 398, 402))
             and then Valid_TIU (SCL_Frame (0))
             and then not Valid_TIU (SCL_Frame (1, 0, 0, 0, 400, 401, 402))
             and then not Valid_TIU (SCL_Frame (1, 0, 0, 0, 400, 398, 4096))
             and then not Valid_TIU (SCL_Frame (2))
             and then not Valid_TIU ((15, 1)),
             "SCL: the TIU frame of signal 15 (EVC_Ports): min <= nom <= "
             & "max in 0 .. 4095 m on each side, value 0 or 1, 14 bytes");

      --  3.18.3.2 b) 1st bullet: available, nothing in front
      EVC_Core.Handle_Input (TIU, SCL_Frame (1, 0, 0, 0, 400, 398, 402));
      Stand_X (300);
      Check (EVC_Train_Data.Consist_Available
             and then EVC_Train_Data.Consist.Rear_Max = 402
             and then EVC_Train_Data.Consist.Rear_Min = 398
             and then EVC_Train_Data.Entry_Possible
             and then Natural (EVC_Train_Data.Consist_Length) = 40_200,
             "SCL: available from the TIU, nothing in front of the engine, "
             & "the train length the sum of the max lengths (3.18.3.2 b), "
             & "3.18.3.2.4)");
      --  3.18.3.2.4 last sentence: captured as part of valid Train Data,
      --  the train length is the max safe consist length in rear of the
      --  engine, not the overall length entered
      Check (EVC_Train_Data.Valid
             and then Natural (EVC_Train_Data.Length) = 40_200,
             "SCL: with valid Train Data the train length the max length "
             & "in rear of the engine (3.18.3.2.4):"
             & Boolean'Image (EVC_Train_Data.Valid)
             & EVC_Distances.Length_T'Image (EVC_Train_Data.Length));

      --  3.18.3.5 a) b): a length in front of the engine
      Valid_Before := EVC_Train_Data.Valid;
      EVC_Core.Handle_Input (TIU, SCL_Frame (1, 20, 19, 21, 400, 398, 402));
      Stand_X (300);
      Check (not EVC_Train_Data.Valid
             and then not EVC_Train_Data.Entry_Possible
             and then EVC_Train_Data.Consist_In_Front,
             "SCL: a length in front of the engine, no valid Train Data "
             & "(valid before:" & Boolean'Image (Valid_Before) & ") and no "
             & "driver entry (3.18.3.5 a), b))");

      --  3.18.3.2.5: unavailable, the values kept
      EVC_Core.Handle_Input (TIU, SCL_Frame (0));
      Stand_X (300);
      Check (not EVC_Train_Data.Consist_Available
             and then EVC_Train_Data.Consist_Known
             and then EVC_Train_Data.Consist.Front_Max = 21
             and then EVC_Train_Data.Entry_Possible,
             "SCL: unavailable, the safe consist length kept (3.18.3.2.5)");
      Consist_Lost_In_SM;
   end Scenario_Safe_Consist;

   procedure Scenario_Consist_To_Stand_By is
      function State return String is
        (" mode " & Mode_T'Image (EVC_Core.Mode) & " valid "
         & Boolean'Image (EVC_Train_Data.Valid));
   begin
      Start_X;
      EVC_Core.Set_Mode_For_Test (M_SR, L1);
      Stand_X (300);
      --  a length in rear of the engine only: no transition
      EVC_Core.Handle_Input (TIU, SCL_Frame (1, 0, 0, 0, 400, 398, 402));
      Stand_X (300);
      Check (EVC_Core.Mode = M_SR and then EVC_Train_Data.Valid,
             "SCL to SB: a length in rear of the engine only, SR kept with "
             & "valid Train Data (4.6.3 [83]):" & State);
      --  20 m in front of the engine (19 .. 21)
      EVC_Core.Handle_Input (TIU, SCL_Frame (1, 20, 19, 21, 400, 398, 402));
      Stand_X (300);
      Check (EVC_Core.Mode = M_SB and then not EVC_Train_Data.Valid
             and then EVC_Train_Data.Consist_In_Front,
             "SCL to SB: the length in front of the engine becomes different "
             & "from zero with valid Train Data, SR to SB, the Train Data "
             & "invalid (4.6.3 [83], 4.6.2, 3.18.3.5 a)):" & State);
      --  without valid Train Data before the input: no transition
      EVC_Core.Handle_Input (TIU, SCL_Frame (0));
      EVC_Core.Set_Mode_For_Test (M_SR, L1);
      Stand_X (300);
      EVC_Train_Data.Invalidate;
      EVC_Core.Handle_Input (TIU, SCL_Frame (1, 20, 19, 21, 400, 398, 402));
      Stand_X (300);
      Check (EVC_Core.Mode = M_SR,
             "SCL to SB: without valid Train Data the length in front of the "
             & "engine brings no transition (4.6.3 [83]):" & State);
      --  from Unfitted, level 0 (4.6.2: UN to SB, priority 6)
      EVC_Core.Handle_Input (TIU, SCL_Frame (0));
      EVC_Core.Set_Mode_For_Test (M_UN, L0);
      Stand_X (300);
      EVC_Core.Handle_Input (TIU, SCL_Frame (1, 5, 4, 6, 400, 398, 402));
      Stand_X (300);
      Check (EVC_Core.Mode = M_SB and then not EVC_Train_Data.Valid,
             "SCL to SB: from Unfitted the same (4.6.2 UN to SB, [83]):"
             & State);
      EVC_Core.Handle_Input (TIU, SCL_Frame (0));
   end Scenario_Consist_To_Stand_By;

   --  The on-board's T_TRAIN now
   function Now_Stamp return Unsigned_64 is
     (Unsigned_64 (EVC_Radio.T_Train_At (Unsigned_64 (EVC_Core.Time_Ms))));

   --  Stand until the on-board sends message Kind (at most Max_Ms); its
   --  T_TRAIN, 0 when none was sent
   function Wait_For (Kind : MCat.Message_Kind_T; Max_Ms : Natural)
     return Unsigned_64
   is
      M  : ETCS_Message.Message_T;
      St : ETCS_Message.Status_T;
   begin
      for C in 1 .. Max_Ms / 100 loop
         Stand_X (100);
         for N in 1 .. Radio_Outputs loop
            Decode_Radio_Message (N, M, St);
            if St = ETCS_Message.Accepted and then M.Kind = Kind then
               return M.Values (3);
            end if;
         end loop;
      end loop;
      return 0;
   end Wait_For;

   --  V_MAXTRAIN of the packet 12 of the message 131 among the RTM outputs
   --  of the last Take; -1 when there is no such packet
   function Request_P12_Speed return Integer is
      M  : ETCS_Message.Message_T;
      S  : ETCS_Message.Status_T;
      R  : ETCS_Bits.Reader (ETCS_Bits.Max_Bytes);
      P  : ETCS_Train_Packets.P12.Packet_T;
      OK : Boolean;
      use type ETCS_Catalogue.Packet_Kind_T;
   begin
      for N in 1 .. Radio_Outputs loop
         Decode_Radio_Message (N, M, S);
         if S = ETCS_Message.Accepted and then M.Kind = MCat.Train_M131 then
            for I in 1 .. M.Count loop
               if M.Index (I).Kind = ETCS_Catalogue.Train_P12 then
                  ETCS_Message.Open_Packet (M, I, R);
                  ETCS_Train_Packets.P12.Decode (R, P, OK);
                  return (if OK then Integer (P.V_MAXTRAIN) else -1);
               end if;
            end loop;
         end if;
      end loop;
      return -1;
   end Request_P12_Speed;

   --  Stand until the on-board sends a position report (message 136, at
   --  most Max_Ms); the Q_INTEGRITY of its packet 0 or 1, -1 when none
   function Report_Integrity (Max_Ms : Natural) return Integer is
      M  : ETCS_Message.Message_T;
      S  : ETCS_Message.Status_T;
      R  : ETCS_Bits.Reader (ETCS_Bits.Max_Bytes);
      P0 : ETCS_Train_Packets.P0.Packet_T;
      P1 : ETCS_Train_Packets.P1.Packet_T;
      OK : Boolean;
      use type ETCS_Catalogue.Packet_Kind_T;
   begin
      for C in 1 .. Max_Ms / 100 loop
         Stand_X (100);
         for N in 1 .. Radio_Outputs loop
            Decode_Radio_Message (N, M, S);
            if S = ETCS_Message.Accepted and then M.Kind = MCat.Train_M136
            then
               for I in 1 .. M.Count loop
                  if M.Index (I).Kind = ETCS_Catalogue.Train_P0 then
                     ETCS_Message.Open_Packet (M, I, R);
                     ETCS_Train_Packets.P0.Decode (R, P0, OK);
                     return (if OK then Integer (P0.Q_INTEGRITY) else -1);
                  elsif M.Index (I).Kind = ETCS_Catalogue.Train_P1 then
                     ETCS_Message.Open_Packet (M, I, R);
                     ETCS_Train_Packets.P1.Decode (R, P1, OK);
                     return (if OK then Integer (P1.Q_INTEGRITY) else -1);
                  end if;
               end loop;
            end if;
         end loop;
      end loop;
      return -1;
   end Report_Integrity;

   --  Wait_For on session S only
   function Wait_On (Kind : MCat.Message_Kind_T; S : Natural; Max_Ms : Natural)
     return Unsigned_64
   is
      M  : ETCS_Message.Message_T;
      St : ETCS_Message.Status_T;
   begin
      for C in 1 .. Max_Ms / 100 loop
         Stand_X (100);
         for N in 1 .. Radio_Outputs loop
            Decode_Radio_Message (N, M, St);
            if St = ETCS_Message.Accepted and then M.Kind = Kind
              and then Radio_Output (N).Session = S
            then
               return M.Values (3);
            end if;
         end loop;
      end loop;
      return 0;
   end Wait_On;

   --  The level 2 start of the authority scenarios: FS in level 2, the
   --  LRBG 10 at 100 m passed, an established session 1 whose RBC
   --  acknowledged the Train Data (message 8), the safe consist length
   --  available (nothing in front of the engine, 400 m in rear)
   procedure Start_L2_SM is
      T : Unsigned_64;
      V : ETCS_Message.Value_Array := (others => 0);
   begin
      Start_X;
      EVC_Core.Set_Mode_For_Test (Legacy_Mode, L2);
      Add_Group (Group (10, 100));
      EVC_Radio.Set_Peer (1, (NID_C => 123, NID_RBC => 1), 0);
      EVC_Radio.Set_State (1, EVC_Radio.Established);
      EVC_Radio.Set_Version (1, 48);
      EVC_Radio.Set_Roles (1, EVC_Radio.No_Session);
      T := Wait_For (MCat.Train_M129, 16_000);
      V (3) := Now_Stamp;
      V (7) := T;
      Give_Radio_Message (1, Message_Of (MCat.Track_M8, V));
      Run_X (15_000);
      Stand_X (1_000);
      EVC_Core.Handle_Input (TIU, SCL_Frame (1, 0, 0, 0, 400, 398, 402));
      Stand_X (300);
   end Start_L2_SM;

   --  The driver selects 'Initiate SM' (MSG_DRIVER_ACTION 17, arg 0)
   procedure Select_SM is
   begin
      Input (DMI, (16#40#, 3, 0, 0, 0, 17, 0, 0));
   end Select_SM;

   --  Message 5 (SM refused) answering the request of time stamp Req
   function SM_Refused (Req : Unsigned_64) return Byte_Array is
      V : ETCS_Message.Value_Array := (others => 0);
   begin
      V (3) := Now_Stamp;
      V (5) := 123;
      V (6) := 10;
      V (7) := Req;
      return Message_Of (MCat.Track_M5, V);
   end SM_Refused;

   --  Message 4 (SM authorisation) answering the request of time stamp
   --  Req: an MA of 500 m from the LRBG 10 in the direction Q_DIR, flat,
   --  100 km/h, V_SM 30 km/h (V_SM codes of 5 km/h; Length_M the MA's;
   --  Grad_End_M, when not 0, the end of the gradient profile, short of
   --  the MA for 4.8.3 [4]; LRBG the group its header names; Start_M the
   --  start of the gradient and the SSP beyond the group)
   function SM_Authorisation (Req        : Unsigned_64;
                              Q_DIR      : Natural := 1;
                              V_SM       : Natural := 6;
                              Length_M   : Natural := 500;
                              Grad_End_M : Natural := 0;
                              Later      : Natural := 0;
                              LRBG       : Natural := 10;
                              Start_M    : Natural := 0)
     return Byte_Array
   is
      V  : ETCS_Message.Value_Array := (others => 0);
      W  : Writer_T;
      A  : ETCS_Track_Packets.P15.Packet_T;
      G  : ETCS_Track_Packets.P21.Packet_T :=
        (if Grad_End_M = 0 then Grad ((1 => (Start_M, 0)))
         else Grad ((1 => (Start_M, 0), 2 => (Grad_End_M, End_Mark))));
      S  : ETCS_Track_Packets.P27.Packet_T :=
        SSP ((1 => (Start_M, 100, False)));
      OK : Boolean;
   begin
      V (3) := Now_Stamp + Unsigned_64 (Later);
      V (5) := 123;
      V (6) := Unsigned_64 (LRBG);
      V (7) := Req;
      V (8) := 1;
      V (10) := Unsigned_64 (V_SM);
      Start_Message (W, MCat.Track_M4, V);
      A.Q_DIR := ETCS_Variables.Q_DIR_T (Q_DIR);
      A.Q_SCALE := 1;
      A.L_ENDSECTION := ETCS_Variables.L_ENDSECTION_T (Length_M);
      G.Q_DIR := ETCS_Variables.Q_DIR_T (Q_DIR);
      S.Q_DIR := ETCS_Variables.Q_DIR_T (Q_DIR);
      ETCS_Track_Packets.P15.Encode (A, W, OK);
      Check (OK, "SM: packet 15 encoded");
      ETCS_Track_Packets.P21.Encode (G, W, OK);
      Check (OK, "SM: packet 21 encoded");
      ETCS_Track_Packets.P27.Encode (S, W, OK);
      Check (OK, "SM: packet 27 encoded");
      return Message_Bytes (W);
   end SM_Authorisation;

   --  The report of message 131 with the safe consist received equals
   --  the position report
   function Same_Report return Boolean is
     (ETCS_Train_Packets.P0."="
        (EVC_Position.Consist_Report (EVC_Core.Mode, L2,
                                      EVC_Train_Data.Consist),
         EVC_Position.Position_Report (EVC_Core.Mode, L2)));

   --  The report of message 131 has its estimated front end Ahead cm
   --  further than the position report and its confidence interval
   --  More_Over and More_Under cm wider, to the resolution of its scale
   function Front_Moved (Ahead, More_Over, More_Under : Length_T)
     return Boolean
   is
      C : constant ETCS_Train_Packets.P0.Packet_T :=
        EVC_Position.Consist_Report (EVC_Core.Mode, L2,
                                     EVC_Train_Data.Consist);
      P : constant ETCS_Train_Packets.P0.Packet_T :=
        EVC_Position.Position_Report (EVC_Core.Mode, L2);
      use type ETCS_Variables.Q_SCALE_T, ETCS_Variables.Q_DLRBG_T;
      Q : constant Natural := Natural (C.Q_SCALE);
      R : constant Length_T := Scaled (1, Q);
      function Near (A, B : Length_T) return Boolean is
        (A <= B + R and then B <= A + R);
   begin
      return C.Q_SCALE = P.Q_SCALE and then C.Q_DLRBG = P.Q_DLRBG
        and then Near (Scaled (Natural (C.D_LRBG), Q),
                       Scaled (Natural (P.D_LRBG), Q) + Ahead)
        and then Near (Scaled (Natural (C.L_DOUBTOVER), Q),
                       Scaled (Natural (P.L_DOUBTOVER), Q) + More_Over)
        and then Near (Scaled (Natural (C.L_DOUBTUNDER), Q),
                       Scaled (Natural (P.L_DOUBTUNDER), Q) + More_Under);
   end Front_Moved;

   --  4.4.21.1.12 in SM: the safe consist length of the TIU lost while
   --  moving, the service brake (3.14.1.7.6), message 133 to the RBC
   --  (3.18.3.10), the MA shortened to the train at standstill, which
   --  releases the brake; lost at standstill, shortened at once; the
   --  driver informed by DMI Table 68 "Safe consist length no longer
   --  available" (entry 19), its end at the brake's release, at once at
   --  standstill, the JRU's bit 31 (SUBSET-027 4.2.4.23)
   procedure Consist_Lost_In_SM is
      T     : Unsigned_64;
      Sent  : Natural;
      SCL   : constant Natural :=
        Natural (EVC_DMI_Port.SS_Safe_Consist_Length);
      Shown : Natural;
      Ended : Natural;
   begin
      Check (EVC_JRU_Records.SS_Bit (EVC_DMI_Port.SS_Safe_Consist_Length)
             = 31,
             "SCL: the DMI's entry 19 'Safe consist length no longer "
             & "available', the JRU's system status bit 31 (DMI Table 68, "
             & "SUBSET-027 4.2.4.23)");
      Start_L2_SM;
      Select_SM;
      T := Wait_For (MCat.Train_M131, 1_000);
      Give_Radio_Message (1, SM_Authorisation (T));
      Stand_X (300);
      Run_X (Train_Cm + 5_000, 500);
      Sent := EVC_Sessions.SM_Consist_Sent;
      Shown := SS_Seen (SCL);
      Ended := SS_Ended (SCL);
      EVC_Core.Handle_Input (TIU, SCL_Frame (0));
      Run_X (Train_Cm + 500, 250);
      Check (SS_Seen (SCL) = Shown + 1 and then SS_Ended (SCL) = Ended,
             "SCL: lost in SM while moving, the driver informed, DMI "
             & "entry 19 started and not ended while braking "
             & "(4.4.21.1.12); started"
             & Natural'Image (SS_Seen (SCL) - Shown) & ", ended"
             & Natural'Image (SS_Ended (SCL) - Ended));
      Check (EVC_Core.Mode = M_SM
             and then EVC_Stored_Information.Consist_Brake
             and then EVC_Procedures.Any_SB (EVC_Procedures.Brake_Demand)
             and then EVC_Movement_Authority.MA.Present
             and then not EVC_Movement_Authority.MA.Withdrawn,
             "SCL: lost in SM while moving, the service brake, the MA "
             & "kept until standstill (4.4.21.1.12, 3.14.1.7.6); mode "
             & Mode_T'Image (EVC_Core.Mode));
      Check (EVC_Sessions.SM_Consist_Sent > Sent,
             "SCL: lost in SM, the trackside informed by message 133 "
             & "(4.4.21.1.12, 3.18.3.10)");
      Stand_X (1_000);
      Check (not EVC_Stored_Information.Consist_Brake
             and then not EVC_Procedures.Any_SB (EVC_Procedures.Brake_Demand)
             and then EVC_Movement_Authority.MA.Withdrawn,
             "SCL: lost in SM, at standstill the MA shortened to the "
             & "train and the brake released (4.4.21.1.12, A.3.4.1.2 o), "
             & "3.14.1.7.6)");
      Check (SS_Seen (SCL) = Shown + 1 and then SS_Ended (SCL) = Ended + 1,
             "SCL: the brake released at standstill, DMI entry 19 ended "
             & "(its 30 s kept by the DMI, Table 68, 3.14.1.7.6)");
      Start_L2_SM;
      Select_SM;
      T := Wait_For (MCat.Train_M131, 1_000);
      Give_Radio_Message (1, SM_Authorisation (T));
      Stand_X (300);
      Shown := SS_Seen (SCL);
      Ended := SS_Ended (SCL);
      EVC_Core.Handle_Input (TIU, SCL_Frame (0));
      T := Wait_For (MCat.Train_M133, 300);
      Check (SS_Seen (SCL) = Shown + 1 and then SS_Ended (SCL) = Ended + 1,
             "SCL: lost in SM at standstill, the driver informed, DMI "
             & "entry 19 started and ended in the same cycle, no brake "
             & "(4.4.21.1.12, Table 68's 30 s)");
      Check (EVC_Core.Mode = M_SM
             and then not EVC_Stored_Information.Consist_Brake
             and then not EVC_Procedures.Any_SB (EVC_Procedures.Brake_Demand)
             and then EVC_Movement_Authority.MA.Withdrawn,
             "SCL: lost in SM at standstill, the MA shortened at once, "
             & "no brake (4.4.21.1.12)");
      --  3.18.3.10: the unavailability sent and acknowledged, the length
      --  available again is sent too
      Give_Radio_Message (1, Consist_Ack (T));
      Stand_X (300);
      Sent := EVC_Sessions.SM_Consist_Sent;
      EVC_Core.Handle_Input (TIU, SCL_Frame (1, 0, 0, 0, 410, 408, 412));
      T := Wait_For (MCat.Train_M133, 1_000);
      Check (T /= 0 and then EVC_Sessions.SM_Consist_Sent = Sent + 1
             and then EVC_Sessions.SM_Consist_Awaited,
             "SCL: available again in SM after the acknowledged "
             & "unavailability, message 133 sent (3.18.3.10):"
             & Natural'Image (EVC_Sessions.SM_Consist_Sent - Sent));
   end Consist_Lost_In_SM;

   procedure Scenario_SM_Authorisation is
      --  An immediate order to level 1 by message 24, stored in SM for
      --  later evaluation (4.8.4 [7], 4.4.21.1.11)
      procedure Give_Level_Order is
         P : ETCS_Track_Packets.P41.Packet_T :=
           EVC_Test_Levels.Order (ETCS_Variables.M_LEVELTR_Level_1, -1);
      begin
         P.Q_DIR := 2;
         Give_Radio_Message (1, EVC_Test_Levels.Level_Message (10, P));
         Stand_X (200);
         Check (EVC_Levels.Deferred,
                "SM authorisation: the level transition order stored in SM "
                & "(4.8.4 [7])");
      end Give_Level_Order;
      T  : Unsigned_64;
      --  the distance to the EOA of the same MA (500 m from the LRBG 10)
      --  with the front end at the engine's end, cm
      D1 : Integer_64;
      --  the distance to the first Indication location (its EOA at
      --  standstill, 3.13.10.3.8), cm; -1 without one
      function Indication_Cm return Integer_64 is
        (if EVC_Core.Supervision.Indication
         then Integer_64 (EVC_Core.Supervision.Indication_D) else -1);
   begin
      Start_L2_SM;
      Select_SM;
      T := Wait_For (MCat.Train_M131, 1_000);
      Give_Radio_Message (1, SM_Authorisation (T + 1));
      Stand_X (300);
      Check (EVC_Sessions.SM_Waiting and then EVC_Core.Mode = M_FS,
             "SM authorisation: one answering another request not taken "
             & "(4.8.4 [14])");
      Give_Radio_Message (1, SM_Authorisation (T));
      Stand_X (300);
      Check (not EVC_Sessions.SM_Waiting and then EVC_Sessions.SM_Answer = 1
             and then EVC_Core.Mode = M_SM,
             "SM authorisation: message 4 answering the request, SM entered "
             & "(4.6.3 [81], 5.21.2.2 E115, D080, A050; 4.4.21.1.2); mode "
             & Mode_T'Image (EVC_Core.Mode));
      Check (not EVC_Radio_Authority.SM_Opposite
               and then EVC_Position.Orientation = Plus,
             "SM authorisation: packet 15 with Q_DIR nominal, the train "
             & "not turned (5.21.2.2 A075)");
      Check (EVC_Position.Manoeuvre_Orientation and then EVC_Mission.Mission,
             "SM authorisation: the same direction, the orientation fixed "
             & "by it (3.6.1.5.1, 3.7.3.4 a)");
      D1 := Indication_Cm;
      Check (D1 > 0, "SM authorisation: the EOA ahead, an Indication "
             & "location (3.13.10.3.8)");
      --  50 m in front of the engine (49 .. 52), the authorisation in the
      --  train orientation: the front end at the far end of that consist
      Start_L2_SM;
      EVC_Core.Handle_Input (TIU, SCL_Frame (1, 50, 49, 52, 400, 398, 402));
      --  the message 133 of the change that brought SB acknowledged
      --  (3.18.3.10): 4.8.3 [17] would reject the SM authorisation below
      T := Wait_For (MCat.Train_M133, 300);
      Give_Radio_Message (1, Consist_Ack (T));
      Stand_X (300);
      --  4.6.3 [83] took the train to Stand-By: the mode and the valid
      --  Train Data set back, the subject is the front end in SM
      EVC_Core.Set_Mode_For_Test (Legacy_Mode, L2);
      Stand_X (300);
      Select_SM;
      T := Wait_For (MCat.Train_M131, 1_000);
      declare
         E0 : constant Dist_T := EVC_Position.Estimated_Front;
         --  the odometer's part (the request's gamma 1 is in the
         --  interval already, Scenario_SM_Gamma)
         O0 : constant Length_T := EVC_Position.Doubt_Over;
         U0 : constant Length_T := EVC_Position.Doubt_Under;
      begin
         Give_Radio_Message (1, SM_Authorisation (T));
         Stand_X (300);
         Check (EVC_Core.Mode = M_SM
                and then EVC_Position.Estimated_Front = E0 + 5_000
                and then EVC_Position.Interval_Over = O0 + 100
                and then EVC_Position.Interval_Under = U0 + 200,
                "SM same direction: the front end 50 m ahead, 1 m and 2 m "
                & "wider, from the consist in front (3.18.3.2.5.1):"
                & Dist_T'Image (E0)
                & Dist_T'Image (EVC_Position.Estimated_Front)
                & Length_T'Image (EVC_Position.Interval_Over - O0)
                & Length_T'Image (EVC_Position.Interval_Under - U0));
         Check (Same_Report,
                "SM same direction: the report of 131 is the position "
                & "report from it (5.21.2.2 A045, 3.18.3.2.5.1)");
         --  the EOA supervised from the moved front end: the same MA,
         --  the target 50 m nearer (and the 2 m of the wider interval)
         declare
            D2 : constant Integer_64 :=
              Indication_Cm;
         begin
            Check (D1 - D2 in 5_000 .. 5_300,
                   "SM same direction: the distance to the EOA from the "
                   & "moved front end, 50 m less (3.18.3.2.5.1):"
                   & Integer_64'Image (D1) & Integer_64'Image (D2));
         end;
      end;
      --  the MA in the direction opposite to the train orientation: the
      --  front end at the far end of the 400 m in rear of the engine
      --  (4.4.21.1.7)
      Start_L2_SM;
      Select_SM;
      T := Wait_For (MCat.Train_M131, 1_000);
      declare
         E0 : constant Dist_T := EVC_Position.Estimated_Front;
         O0 : constant Length_T := EVC_Position.Interval_Over;
         U0 : constant Length_T := EVC_Position.Interval_Under;
         S0 : constant Sense_T := EVC_Position.Orientation;
      begin
         Give_Radio_Message (1, SM_Authorisation (T, Q_DIR => 0));
         Check (Wait_For (MCat.Train_M136, 1_000) /= 0,
                "SM opposite: the position reported (5.21.2.2 A095)");
         Check (EVC_Position.Orientation = Opposite (S0)
                and then EVC_Position.Manoeuvre_Orientation,
                "SM opposite: the orientation turned (5.21.2.2 A075, "
                & "3.6.1.5.1)");
         Check (EVC_Position.Estimated_Front = 40_000 - E0,
                "SM opposite: the estimated front end 400 m back "
                & "(4.4.21.1.7 a)):" & Dist_T'Image (E0)
                & Dist_T'Image (EVC_Position.Estimated_Front));
         Check (EVC_Position.Interval_Over = U0 + 200
                and then EVC_Position.Interval_Under = O0 + 200,
                "SM opposite: the min / max safe front ends from the max / "
                & "min ones and the min / max consist in rear (4.4.21.1.7 "
                & "b) c)):" & Length_T'Image (EVC_Position.Interval_Over)
                & Length_T'Image (EVC_Position.Interval_Under));
         Check (not EVC_Position.Linking.Stored,
                "SM opposite: the location based information deleted "
                & "(3.7.3.4 b))");
         Stand_X (300);
         Check (EVC_Core.Mode = M_SM
                  and then EVC_Movement_Authority.MA_Present,
                "SM opposite: SM entered from FS, the MA of the "
                & "authorisation kept (4.6.3 [81], 4.10, 5.21.2.2 A050); "
                & "mode " & Mode_T'Image (EVC_Core.Mode));
         Check (Same_Report,
                "SM opposite: the position shifted to the consist's end, "
                & "the report of 131 is the position report (5.21.2.2 "
                & "A045)");
      end;
      declare
         Selected : constant Natural := JRU_Actions (8);
      begin
         --  'Continue in SM' (MSG_DRIVER_ACTION 17, argument 1)
         Input (DMI, (16#40#, 3, 0, 0, 0, 17, 1, 0));
         T := Wait_For (MCat.Train_M131, 1_000);
         Check (T /= 0 and then JRU_Actions (8) = Selected + 1,
                "SM: 'Continue in SM' sends 131 and is recorded as "
                & "Supervised Manoeuvre selected (5.21.2.2 S0, E015, "
                & "SUBSET-027 4.2.4.11 M_DRIVERACTIONS 8)");
      end;
      --  3.7.3.4 b) in SM (entering SM deleted the orders already, 4.10):
      --  an order stored in SM, an authorisation opposite to the train
      --  orientation (turned back to the LRBG's) deletes it; one in the
      --  same direction keeps it (3.7.3.4 a))
      Give_Level_Order;
      Give_Radio_Message (1, SM_Authorisation (T, Q_DIR => 1));
      Stand_X (300);
      Check (EVC_Core.Mode = M_SM
             and then not EVC_Levels.Deferred
             and then not EVC_Sessions.RBC_Order_Stored,
             "SM in SM, opposite: the level transition order and the RBC "
             & "transition order deleted (3.7.3.4 b), 3.6.1.1 a))");
      Input (DMI, (16#40#, 3, 0, 0, 0, 17, 1, 0));
      T := Wait_For (MCat.Train_M131, 1_000);
      Give_Level_Order;
      Give_Radio_Message (1, SM_Authorisation (T, Q_DIR => 1));
      Stand_X (300);
      Check (EVC_Core.Mode = M_SM and then EVC_Levels.Deferred,
             "SM in SM, same direction: the level transition order kept "
             & "(3.7.3.4 a))");
   end Scenario_SM_Authorisation;

   --  4.8.3, the row "Movement authority (SM Authorisation)", From RBC,
   --  level 2: A [4] [5] [17], note [5] "rejected if emergency stop(s)
   --  have been accepted and are not yet revoked or deleted onboard";
   --  3.10.2.4. Level 2 FS with an MA to 600 m, a conditional stop 2000
   --  m beyond the group 10 accepted (beyond the SvL, 3.10.2.2 b), the
   --  driver asks for SM, message 4 answers: rejected, the mode stays FS
   --  (4.6.3 [81] not met), the MA unchanged; after the revocation
   --  (message 18) message 4 is taken, SM entered. What the driver sees
   --  of the rejected message 4: the letter is silent on whether an
   --  authorisation that 4.8.3 rejects is "received" (5.21.2.2 S050 E115)
   --  or leaves the request awaiting its answer (5.21.4.1); SUBSET-076
   --  4080300_18 (steps 88, 102, 103 for [4], 108, 120, 121 for [5])
   --  expects the Main window and a new selection of the driver, which
   --  sends message 131. Pinned here: the wait ends, no refusal shown,
   --  the selection taken again (the user's one rule of 2026-12-10: a
   --  later message 4 with the rejected answer's stamp is taken too,
   --  4.8.4 [14], Scenario_SM_Stamp_Rule)
   procedure Scenario_SM_Under_Stop is
      --  message 15 (a stop D_M metres beyond the group 10) or 18
      function Stop_Message (Kind : MCat.Known_Message_T; D_M : Natural)
        return Byte_Array
      is
         V : ETCS_Message.Value_Array := (others => 0);
      begin
         V (3) := Now_Stamp;
         V (5) := 123;
         V (6) := 10;
         V (7) := 5;
         if Kind = MCat.Track_M15 then
            V (8) := 1;
            V (10) := 2;
            V (11) := Unsigned_64 (D_M);
         end if;
         return Message_Of (Kind, V);
      end Stop_Message;
      T     : Unsigned_64;
      EOA   : Integer_64;
      Shown : Natural;
   begin
      Start_L2_SM;
      Give_Radio_Message (1, EVC_Test_Authority.Radio_MA (10, (300, 200)));
      Stand_X (300);
      Give_Radio_Message (1, Stop_Message (MCat.Track_M15, 2000));
      Stand_X (300);
      EOA := Integer_64 (EVC_Stored_Information.Current.MA.EOA);
      Check (EVC_Radio_Authority.Emergency_Stops = 1
             and then EVC_Core.Mode = M_FS and then EOA > 0,
             "SM under a stop: an MA, a conditional stop beyond the SvL "
             & "accepted in FS (3.10.2.2 b); stops"
             & Natural'Image (EVC_Radio_Authority.Emergency_Stops)
             & ", mode " & Mode_T'Image (EVC_Core.Mode));
      Select_SM;
      T := Wait_For (MCat.Train_M131, 1_000);
      Shown := SS_Seen (Natural (EVC_DMI_Port.SS_SM_Refused));
      Give_Radio_Message (1, SM_Authorisation (T));
      Stand_X (300);
      Check (EVC_Core.Mode = M_FS
             and then Integer_64 (EVC_Stored_Information.Current.MA.EOA)
                      = EOA,
             "SM under a stop: message 4 rejected while the stop is "
             & "accepted and not revoked, FS kept, the MA unchanged (4.8.3 "
             & "[5], 3.10.2.4, 4.6.3 [81]); mode "
             & Mode_T'Image (EVC_Core.Mode));
      Check (not EVC_Sessions.SM_Waiting and then Onboard_Field (7) /= 5
             and then SS_Seen (Natural (EVC_DMI_Port.SS_SM_Refused))
                      = Shown,
             "SM under a stop: the rejected message 4 ends the wait, the "
             & "hour glass gone (MSG_ONBOARD waiting, field 7), no 'SM "
             & "refused' (4080300_18 steps 120, 121); DMI waiting"
             & Natural'Image (Onboard_Field (7)));
      Give_Radio_Message (1, Stop_Message (MCat.Track_M18, 0));
      Stand_X (300);
      Select_SM;
      T := Wait_For (MCat.Train_M131, 1_000);
      Check (T /= 0 and then EVC_Sessions.SM_Waiting
             and then Onboard_Field (7) = 5,
             "SM under a stop: after the revocation the driver's new "
             & "selection taken, message 131 sent, the hour glass shown "
             & "(5.21.2.2 E015, A045, S050)");
      Give_Radio_Message (1, SM_Authorisation (T));
      Stand_X (300);
      Check (EVC_Radio_Authority.Emergency_Stops = 0
             and then EVC_Core.Mode = M_SM,
             "SM under a stop: after the revocation message 4 taken, SM "
             & "entered (4.6.3 [81]); mode " & Mode_T'Image (EVC_Core.Mode));
   end Scenario_SM_Under_Stop;

   --  4.8.3, the row "Movement authority (SM Authorisation)", From RBC,
   --  level 2: A [4] [5] [17], note [17] "rejected if a Safe consist
   --  length information for SM message has been sent to the RBC and the
   --  corresponding acknowledgment has not been received yet in the
   --  ongoing mission". Decision of the user (2026-12-09, 2026-12-10):
   --  ERA's sequences are the rule where 5.21.2.2 is silent; one rule for
   --  [4], [5] and [17]: the answer to the last request sent ends the
   --  wait, accepted or rejected, and a later message 4 with that
   --  request's time stamp is taken (4.8.4 [14]); the witness for [17] is
   --  SUBSET-076 4080300_21 (message 4 rejected at step 103, message 7 at
   --  step 108, message 4 taken at step 110 with no new selection, SM01
   --  at step 114; no DMI step between 103 and 110). Level 2 FS, a
   --  message 133 sent and not acknowledged, the driver asks for SM,
   --  message 4 answers: rejected, FS kept, the wait over, no refusal
   --  shown; after the acknowledgement (message 7) message 4 answering
   --  the same request gives SM
   procedure Scenario_SM_Consist_Keeps_Request is
      T, T133 : Unsigned_64;
      Shown   : Natural;
   begin
      Start_L2_SM;
      EVC_Core.Handle_Input (TIU, SCL_Frame (1, 50, 49, 52, 400, 398, 402));
      T133 := Wait_For (MCat.Train_M133, 300);
      EVC_Core.Set_Mode_For_Test (Legacy_Mode, L2);
      Stand_X (300);
      Select_SM;
      T := Wait_For (MCat.Train_M131, 1_000);
      Check (T133 /= 0 and then T /= 0
             and then EVC_Sessions.SM_Consist_Awaited
             and then EVC_Sessions.SM_Waiting,
             "SM consist request: message 133 sent and not acknowledged, "
             & "the driver's request sent (message 131)");
      Shown := SS_Seen (Natural (EVC_DMI_Port.SS_SM_Refused));
      Give_Radio_Message (1, SM_Authorisation (T));
      Stand_X (300);
      Check (EVC_Core.Mode /= M_SM and then not EVC_Sessions.SM_Waiting
             and then Onboard_Field (7) /= 5
             and then SS_Seen (Natural (EVC_DMI_Port.SS_SM_Refused))
                      = Shown,
             "SM consist request: message 4 rejected by 4.8.3 [17] ends the "
             & "wait (4080300_21 step 103), no SM, the hour glass gone, no "
             & "'SM refused'; mode "
             & Mode_T'Image (EVC_Core.Mode)
             & ", DMI waiting" & Natural'Image (Onboard_Field (7)));
      Give_Radio_Message (1, Consist_Ack (T133));
      Stand_X (300);
      Give_Radio_Message (1, SM_Authorisation (T));
      Stand_X (300);
      Check (not EVC_Sessions.SM_Consist_Awaited
             and then not EVC_Sessions.SM_Waiting
             and then EVC_Core.Mode = M_SM,
             "SM consist request: after the acknowledgement (message 7) "
             & "message 4 answering the same request taken, SM entered "
             & "(4.6.3 [81], 4080300_21 steps 108 to 114); mode "
             & Mode_T'Image (EVC_Core.Mode));
   end Scenario_SM_Consist_Keeps_Request;

   --  4.8.4, the rows "SM Authorisation" and "SM refused", note [14]
   --  "rejected if the time stamp referring to the on-board request does
   --  not match the time stamp of the last sent request"; 4.8.3, the row
   --  "Movement authority (SM Authorisation)", notes [4], [5], [17].
   --  Level 2: the driver asks for SM, message 4 answers and is rejected
   --  by [5] (a stop accepted), [4] (the gradient short of the MA) or
   --  [17] (a message 133 not acknowledged); then, with no new
   --  selection, the cause gone, message 4 with the same request's time
   --  stamp: taken (the user's one rule of 2026-12-10; on the code
   --  before it, refused for [4] and [5], and the wait kept for [17]);
   --  last, a request refused (message 5), a new one, and message 4 with
   --  the first one's stamp (the control: rejected by [14])
   procedure Scenario_SM_Stamp_Rule is
      function Stop_Message (Kind : MCat.Known_Message_T)
        return Byte_Array
      is
         V : ETCS_Message.Value_Array := (others => 0);
      begin
         V (3) := Now_Stamp;
         V (5) := 123;
         V (6) := 10;
         V (7) := 5;
         if Kind = MCat.Track_M15 then
            V (8) := 1;
            V (10) := 2;
            V (11) := 2000;
         end if;
         return Message_Of (Kind, V);
      end Stop_Message;
      T, T2, T133 : Unsigned_64;
   begin
      --  [5]
      Start_L2_SM;
      Give_Radio_Message (1, EVC_Test_Authority.Radio_MA (10, (300, 200)));
      Stand_X (300);
      Give_Radio_Message (1, Stop_Message (MCat.Track_M15));
      Stand_X (300);
      Select_SM;
      T := Wait_For (MCat.Train_M131, 1_000);
      Give_Radio_Message (1, SM_Authorisation (T));
      Stand_X (300);
      Check (T /= 0 and then EVC_Core.Mode = M_FS
             and then not EVC_Sessions.SM_Waiting
             and then Onboard_Field (7) /= 5,
             "SM stamp [5]: message 4 rejected under the stop, the wait "
             & "ended; mode " & Mode_T'Image (EVC_Core.Mode));
      Give_Radio_Message (1, Stop_Message (MCat.Track_M18));
      Stand_X (300);
      Give_Radio_Message (1, SM_Authorisation (T));
      Stand_X (300);
      Check (EVC_Core.Mode = M_SM,
             "SM stamp [5]: after the revocation, message 4 with the last "
             & "sent request's stamp, no new selection: taken (4.8.4 [14]); "
             & "mode " & Mode_T'Image (EVC_Core.Mode));
      --  [4]
      Start_L2_SM;
      Select_SM;
      T := Wait_For (MCat.Train_M131, 1_000);
      Give_Radio_Message (1, SM_Authorisation (T, Grad_End_M => 200));
      Stand_X (300);
      --  the MA, not the mode: the mode becomes SM on the rejected MA
      --  (B9705)
      Check (T /= 0 and then not EVC_Movement_Authority.MA_Present
             and then not EVC_Sessions.SM_Waiting,
             "SM stamp [4]: message 4 with the gradient short of its MA, "
             & "the MA rejected, the wait ended");
      Give_Radio_Message (1, SM_Authorisation (T));
      Stand_X (300);
      Check (EVC_Movement_Authority.MA_Present,
             "SM stamp [4]: message 4 with the last sent request's stamp, "
             & "the gradient covering it, no new selection: its MA taken "
             & "(4.8.4 [14])");
      --  [17]
      Start_L2_SM;
      EVC_Core.Handle_Input (TIU, SCL_Frame (1, 50, 49, 52, 400, 398, 402));
      T133 := Wait_For (MCat.Train_M133, 300);
      EVC_Core.Set_Mode_For_Test (Legacy_Mode, L2);
      Stand_X (300);
      Select_SM;
      T := Wait_For (MCat.Train_M131, 1_000);
      Give_Radio_Message (1, SM_Authorisation (T));
      Stand_X (300);
      Check (T133 /= 0 and then T /= 0 and then EVC_Core.Mode /= M_SM
             and then not EVC_Sessions.SM_Waiting
             and then Onboard_Field (7) /= 5,
             "SM stamp [17]: message 4 rejected while message 133 is not "
             & "acknowledged, the wait ended; mode "
             & Mode_T'Image (EVC_Core.Mode)
             & ", DMI waiting" & Natural'Image (Onboard_Field (7)));
      Give_Radio_Message (1, Consist_Ack (T133));
      Stand_X (300);
      Give_Radio_Message (1, SM_Authorisation (T));
      Stand_X (300);
      Check (EVC_Core.Mode = M_SM,
             "SM stamp [17]: after message 7, message 4 with the last sent "
             & "request's stamp taken (4.8.4 [14]); mode "
             & Mode_T'Image (EVC_Core.Mode));
      --  the control: an older request's stamp
      Start_L2_SM;
      Select_SM;
      T := Wait_For (MCat.Train_M131, 1_000);
      Give_Radio_Message (1, SM_Refused (T));
      Stand_X (300);
      Select_SM;
      T2 := Wait_For (MCat.Train_M131, 1_000);
      Give_Radio_Message (1, SM_Authorisation (T));
      Stand_X (300);
      Check (T2 /= 0 and then T2 /= T and then EVC_Core.Mode /= M_SM
             and then EVC_Sessions.SM_Waiting,
             "SM stamp control: message 4 with the stamp of a request older "
             & "than the last sent rejected (4.8.4 [14]), the wait kept; "
             & "mode " & Mode_T'Image (EVC_Core.Mode));
      Give_Radio_Message (1, SM_Authorisation (T2));
      Stand_X (300);
      Check (EVC_Core.Mode = M_SM and then not EVC_Sessions.SM_Waiting,
             "SM stamp control: message 4 answering the last sent request "
             & "taken; mode " & Mode_T'Image (EVC_Core.Mode));
   end Scenario_SM_Stamp_Rule;

   --  4.8.3, the row "Movement authority (SM Authorisation)", note [4]
   --  "rejected if the SSP and gradient already available on-board or
   --  given together with the MA do not cover the full length of the
   --  MA"; 4.6.3 [81] "An MA, which is included in a Supervised
   --  Manoeuvre authorisation ..., is received". Level 2 FS with an MA,
   --  the driver asks for SM, message 4 with its gradient ending at
   --  200 m of an MA of 800 m: FS kept, the MA the old one, the wait
   --  ended (4.8.4 [14]); message 4 again with the same stamp and the
   --  gradient covering it: SM
   procedure Scenario_SM_Rejected_MA is
      T   : Unsigned_64;
      EOA : Integer_64;
   begin
      Start_L2_SM;
      Give_Radio_Message (1, EVC_Test_Authority.Radio_MA (10, (300, 200)));
      Stand_X (300);
      EOA := Integer_64 (EVC_Stored_Information.Current.MA.EOA);
      Select_SM;
      T := Wait_For (MCat.Train_M131, 1_000);
      Give_Radio_Message
        (1, SM_Authorisation (T, Length_M => 800, Grad_End_M => 200));
      Stand_X (300);
      Check (T /= 0 and then EOA > 0 and then EVC_Core.Mode = M_FS
             and then EVC_Movement_Authority.MA_Present
             and then Integer_64 (EVC_Stored_Information.Current.MA.EOA)
                      = EOA
             and then not EVC_Sessions.SM_Waiting,
             "SM rejected MA: message 4 whose MA 4.8.3 [4] rejects, FS "
             & "kept, the MA the old one, the wait ended (4.6.3 [81]); mode "
             & Mode_T'Image (EVC_Core.Mode));
      Give_Radio_Message (1, SM_Authorisation (T, Length_M => 800));
      Stand_X (300);
      Check (EVC_Core.Mode = M_SM,
             "SM rejected MA: message 4 with the same stamp, the gradient "
             & "covering its MA: SM (4.6.3 [81]); mode "
             & Mode_T'Image (EVC_Core.Mode));
   end Scenario_SM_Rejected_MA;

   --  4.8.3, the row "Movement authority (SM Authorisation)", notes [4]
   --  and [5]; 4.8.1.2, Figure 3: rejected information leaves at the
   --  first filter; 5.21.2.2: A075 (the turn, 4.4.21.1.7; the deletion,
   --  3.7.3.4 b)) and A095 (the position report) follow E115 "an SM
   --  authorisation is received", D080 and A050; 3.6.3.1.3 and the user's
   --  decision of 2026-12-10: the packets of a rejected authorisation are
   --  ignored. Inside a level 2 mission (FS entered from SR, a level
   --  transition order stored), a message 4 whose MA is rejected leaves
   --  the mode, the MA, the track description, the linking, the orders,
   --  the position, the orientation and the Train Data as they were and
   --  sends no position report: in the opposite direction by [4] from FS
   --  and from SR, by [5] and with a group the on-board does not know; in
   --  the same direction by [4]. The controls: the same direction and the
   --  opposite direction accepted from FS: SM, the orientation fixed or
   --  turned, the manoeuvre's Train Data, a position report
   procedure Scenario_SM_Opposite_Rejected is
      --  Message 15: a conditional stop 2000 m beyond the group 10
      function Stop_Message return Byte_Array is
         V : ETCS_Message.Value_Array := (others => 0);
      begin
         V (3) := Now_Stamp;
         V (5) := 123;
         V (6) := 10;
         V (7) := 5;
         V (8) := 1;
         V (10) := 2;
         V (11) := 2000;
         return Message_Of (MCat.Track_M15, V);
      end Stop_Message;

      --  The mission: FS entered from SR by an MA to 500 m (5.4.6.1), a
      --  level transition order to level 1 at 1500 m stored; then Mode
      --  set (SR: without the MA) and, when Stop, a conditional stop
      procedure Start_Mission (Mode : Mode_T; Stop : Boolean) is
         P : ETCS_Track_Packets.P41.Packet_T :=
           EVC_Test_Levels.Order (ETCS_Variables.M_LEVELTR_Level_1, 1500);
      begin
         Start_L2_SM;
         EVC_Core.Set_Mode_For_Test (M_SR, L2);
         Stand_X (300);
         Give_Radio_Message (1, EVC_Test_Authority.Radio_MA (10, (300, 200)));
         Stand_X (300);
         P.Q_DIR := 2;
         Give_Radio_Message (1, EVC_Test_Levels.Level_Message (10, P));
         Stand_X (300);
         if Mode = M_SR then
            EVC_Core.Set_Mode_For_Test (M_SR, L2);
            EVC_Movement_Authority.Delete_MA;
            Stand_X (300);
         end if;
         if Stop then
            Give_Radio_Message (1, Stop_Message);
            Stand_X (300);
         end if;
         Check (EVC_Core.Mode = Mode and then EVC_Mission.Mission
                and then EVC_Levels.Announced
                and then (Mode /= M_FS
                          or else EVC_Movement_Authority.MA_Present)
                and then (EVC_Radio_Authority.Emergency_Stops = 1) = Stop,
                "SM rejected in a mission: " & Mode_T'Image (Mode)
                & " inside a mission, a level transition order stored; mode "
                & Mode_T'Image (EVC_Core.Mode) & ", mission "
                & EVC_Mission.Mission'Image);
      end Start_Mission;

      --  The driver asks SM; message 4 answers with Q_DIR, its MA of 800
      --  m, its gradient ending at Grad_End_M (0: open), from the group
      --  LRBG: Accepted, SM and the authorisation acted on, else nothing
      --  of it taken
      procedure Answer (Name       : String;
                        Mode       : Mode_T;
                        Q_DIR      : Natural;
                        Grad_End_M : Natural;
                        LRBG       : Natural := 10;
                        Accepted   : Boolean := False;
                        Stop       : Boolean := False;
                        Beyond_M   : Integer := Integer'First;
                        Again      : Boolean := False)
      is
         T       : Unsigned_64;
         Report  : Unsigned_64;
         EOA     : Integer_64 := 0;
         Steps   : Natural;
         Linked  : Boolean;
         Group   : Dist_T;
         E0      : Dist_T;
         O0, U0  : Length_T;
         S0      : Sense_T;
         Valid_0 : Boolean;
         RBC_0   : Boolean;
         Gap_M   : Integer := 0;
         Start_M : Natural := 0;
         N       : constant String := "SM rejected in a mission, " & Name & ": ";
      begin
         Start_Mission (Mode, Stop);
         if Mode = M_FS then
            EOA := Integer_64 (EVC_Stored_Information.Current.MA.EOA);
         end if;
         Steps := EVC_Stored_Information.Current.MRSP.Count;
         Linked := EVC_Position.Linking.Stored;
         Group := EVC_Position.LRBG.X;
         Valid_0 := EVC_Train_Data.Valid;
         RBC_0 := EVC_Sessions.RBC_Order_Stored;
         Select_SM;
         T := Wait_For (MCat.Train_M131, 1_000);
         E0 := EVC_Position.Estimated_Front;
         O0 := EVC_Position.Interval_Over;
         U0 := EVC_Position.Interval_Under;
         S0 := EVC_Position.Orientation;
         --  3.7.2.3.2: the profiles begin Beyond_M beyond the turned
         --  estimated front end (4.4.21.1.7 a)), counted from the group in
         --  the new direction (Gap_M, the front end beyond the group)
         if Beyond_M /= Integer'First then
            Gap_M := Integer
              (abs (EVC_Position.Turned_Front_X (EVC_Train_Data.Consist)
                    - Group) / 100);
            Start_M := Natural (Integer'Max (0, Gap_M + Beyond_M));
         end if;
         Give_Radio_Message
           (1, SM_Authorisation (T, Q_DIR => Q_DIR, Length_M => 800,
                                 Grad_End_M => Grad_End_M, LRBG => LRBG,
                                 Start_M => Start_M));
         Report := Wait_For (MCat.Train_M136, 600);
         Stand_X (300);
         if Accepted then
            Check (T /= 0 and then EVC_Core.Mode = M_SM
                   and then EVC_Position.Manoeuvre_Orientation
                   and then (EVC_Position.Orientation = S0) = (Q_DIR = 1)
                   and then EVC_Train_Data.Manoeuvre_Set
                   and then not EVC_Train_Data.Valid
                   and then Report /= 0,
                   N & "SM, the orientation fixed or turned, the manoeuvre's "
                   & "Train Data, a position report (4.6.3 [81], 5.21.2.2 "
                   & "A075, A095, 3.18.3.9); mode "
                   & Mode_T'Image (EVC_Core.Mode) & ", report" & Report'Image);
            Check (Q_DIR = 1
                   or else (not EVC_Levels.Announced
                            and then EVC_Position.Estimated_Front /= E0),
                   N & "the opposite direction: the orders deleted, the "
                   & "position shifted (3.7.3.4 b), 4.4.21.1.7); profiles"
                   & Natural'Image (Start_M) & " m beyond the group, the "
                   & "turned front end" & Integer'Image (Gap_M) & " m");
            if Again then
               --  4.4.21.1.10: at standstill in SM a new authorisation,
               --  back in the first direction, replaces the first
               declare
                  EOA_1 : constant Integer_64 :=
                    Integer_64 (EVC_Stored_Information.Current.MA.EOA);
                  S1    : constant Sense_T := EVC_Position.Orientation;
                  T2    : Unsigned_64;
               begin
                  Select_SM;
                  T2 := Wait_For (MCat.Train_M131, 1_000);
                  Give_Radio_Message
                    (1, SM_Authorisation (T2, Q_DIR => 1, Length_M => 300));
                  Report := Wait_For (MCat.Train_M136, 600);
                  Stand_X (300);
                  Check (T2 /= 0 and then EVC_Core.Mode = M_SM
                         and then EVC_Position.Manoeuvre_Orientation
                         and then EVC_Position.Orientation = S0
                         and then EVC_Position.Orientation /= S1
                         and then EVC_Train_Data.Manoeuvre_Set
                         and then EVC_Movement_Authority.MA_Present
                         and then Integer_64
                           (EVC_Stored_Information.Current.MA.EOA) /= EOA_1
                         and then Report /= 0,
                         N & "a second authorisation in SM (4.4.21.1.10): "
                         & "SM kept, the orientation turned back, the "
                         & "manoeuvre's Train Data, its MA replacing the "
                         & "first, a position report; request" & T2'Image
                         & ", mode " & Mode_T'Image (EVC_Core.Mode)
                         & ", EOA" & EOA_1'Image & Integer_64'Image
                           (Integer_64
                              (EVC_Stored_Information.Current.MA.EOA))
                         & ", report" & Report'Image);
               end;
            end if;
            return;
         end if;
         Check (T /= 0 and then EVC_Core.Mode = Mode
                and then not EVC_Sessions.SM_Waiting,
                N & "the mode kept, the wait ended (4.6.3 [81]); mode "
                & Mode_T'Image (EVC_Core.Mode));
         Check (EVC_Position.Orientation = S0
                and then not EVC_Position.Manoeuvre_Orientation
                and then EVC_Position.LRBG.X = Group
                and then EVC_Position.Estimated_Front = E0
                and then EVC_Position.Interval_Over >= O0
                and then EVC_Position.Interval_Under >= U0,
                N & "the orientation and the position kept (5.21.2.2 A075 "
                & "not reached, 4.4.21.1.7); front" & Dist_T'Image (E0)
                & Dist_T'Image (EVC_Position.Estimated_Front)
                & ", manoeuvre orientation "
                & EVC_Position.Manoeuvre_Orientation'Image);
         Check (not EVC_Train_Data.Manoeuvre_Set
                and then EVC_Train_Data.Valid = Valid_0,
                N & "the Train Data kept (3.18.3.9 not reached); manoeuvre "
                & "set " & EVC_Train_Data.Manoeuvre_Set'Image);
         Check (Report = 0,
                N & "no position report for it (5.21.2.2 A095 not reached); "
                & "report" & Report'Image);
         --  the same direction from a known group: its gradient and SSP
         --  are judged by their own rows (4.8.3: A [3] [17]) and taken
         Check (EVC_Position.Linking.Stored = Linked
                and then (EVC_Stored_Information.Current.MRSP.Count = Steps
                          or else (Q_DIR = 1 and then LRBG = 10))
                and then (Mode /= M_FS or else Steps > 0)
                and then EVC_Levels.Announced
                and then EVC_Sessions.RBC_Order_Stored = RBC_0
                and then (Mode /= M_FS
                          or else (EVC_Movement_Authority.MA_Present
                                   and then Integer_64
                                     (EVC_Stored_Information.Current.MA.EOA)
                                   = EOA)),
                N & "the MA, the track description, the linking and the "
                & "orders kept, its own packets not taken (3.7.3.4 b) not "
                & "applied, 3.6.3.1.3); MRSP steps" & Natural'Image (Steps)
                & Natural'Image (EVC_Stored_Information.Current.MRSP.Count)
                & ", order " & EVC_Levels.Announced'Image);
      end Answer;
   begin
      Answer ("opposite, [4], FS", M_FS, 0, 200);
      Answer ("opposite, [4], SR", M_SR, 0, 200);
      Answer ("opposite, [5], FS", M_FS, 0, 0, Stop => True);
      Answer ("opposite, unknown group, FS", M_FS, 0, 0, LRBG => 99);
      Answer ("same, [4], FS", M_FS, 1, 200);
      Answer ("same, unknown group, FS", M_FS, 1, 0, LRBG => 99);
      Answer ("same, accepted, FS", M_FS, 1, 0, Accepted => True);
      Answer ("opposite, accepted, FS", M_FS, 0, 0, Accepted => True);
      --  3.7.2.3.2, the start side: the profiles beginning beyond the
      --  turned front end leave it uncovered (rejected); beginning at or
      --  behind it, accepted
      Answer ("opposite, profiles 20 m beyond the turned front, FS", M_FS,
              0, 0, Beyond_M => 20);
      Answer ("opposite, profiles 1 m beyond the turned front, FS", M_FS,
              0, 0, Beyond_M => 1);
      Answer ("opposite, profiles 20 m behind the turned front, FS", M_FS,
              0, 0, Accepted => True, Beyond_M => -20);
      Answer ("opposite, profiles at the turned front, FS", M_FS,
              0, 0, Accepted => True, Beyond_M => 0);
      Answer ("opposite, accepted, SR", M_SR, 0, 0, Accepted => True);
      Answer ("opposite, accepted, then a second one in SM, FS", M_FS,
              0, 0, Accepted => True, Again => True);
   end Scenario_SM_Opposite_Rejected;

   --  4.6.3 [81] "An MA, which is included in a Supervised Manoeuvre
   --  authorisation ..., is received": the verdict on the MA of that
   --  message 4. Level 2 FS, the driver asks for SM; in one cycle message
   --  3 with an MA the track description covers and message 4 whose
   --  gradient ends short of its MA (4.8.3 [4]): no SM
   procedure Scenario_SM_Verdict_Per_Message is
      T : Unsigned_64;
   begin
      Start_L2_SM;
      Give_Radio_Message (1, EVC_Test_Authority.Radio_MA (10, (300, 200)));
      Stand_X (300);
      Select_SM;
      T := Wait_For (MCat.Train_M131, 1_000);
      Give_Radio_Message (1, EVC_Test_Authority.Radio_MA (10, (400, 200)));
      Give_Radio_Message
        (1, SM_Authorisation (T, Length_M => 800, Grad_End_M => 200,
                              Later => 1));
      Stand_X (300);
      Check (T /= 0 and then EVC_Core.Mode = M_FS
             and then EVC_Movement_Authority.MA_Present
             and then Integer_64 (EVC_Stored_Information.Current.MA.EOA)
                      = 70_000
             and then not EVC_Sessions.SM_Waiting,
             "SM verdict per message: message 3 accepted (EOA at 700 m) and "
             & "message 4 whose MA 4.8.3 [4] rejects in one cycle: no SM "
             & "(4.6.3 [81]); mode " & Mode_T'Image (EVC_Core.Mode)
             & Dist_T'Image (EVC_Stored_Information.Current.MA.EOA));
      --  the control: the two in one cycle, message 4's MA covered: SM
      Select_SM;
      T := Wait_For (MCat.Train_M131, 1_000);
      Give_Radio_Message (1, EVC_Test_Authority.Radio_MA (10, (300, 200)));
      Give_Radio_Message
        (1, SM_Authorisation (T, Length_M => 800, Later => 1));
      Stand_X (300);
      Check (T /= 0 and then EVC_Core.Mode = M_SM,
             "SM verdict per message: message 3 and message 4 whose MA is "
             & "covered in one cycle: SM (4.6.3 [81]); mode "
             & Mode_T'Image (EVC_Core.Mode));
   end Scenario_SM_Verdict_Per_Message;

   --  3.18.3.9, 3.18.3.2.4, 3.18.3.2.5.1, 4.4.21.1.8, 4.4.21.3.1: SM
   --  without valid Train Data, the safe consist length 100 m in front
   --  of the engine and 400 m in rear: from the authorisation the
   --  configured default set (EVC_Config) with the train length of the
   --  max safe consist lengths, the MRSP and the EOA supervised; the set
   --  gone when the mission ends
   procedure Scenario_SM_Default_Data is
      T : Unsigned_64;
   begin
      Start_L2_SM;
      EVC_Core.Handle_Input
        (TIU, SCL_Frame (1, 100, 98, 102, 400, 398, 402));
      --  the message 133 of the change that brought SB acknowledged
      --  (3.18.3.10): 4.8.3 [17] would reject the SM authorisation below
      T := Wait_For (MCat.Train_M133, 300);
      Give_Radio_Message (1, Consist_Ack (T));
      Stand_X (300);
      Check (not EVC_Train_Data.Valid and then not EVC_Train_Data.Manoeuvre_Set,
             "SM data: a consist in front of the engine, no valid Train "
             & "Data (3.18.3.5 a))");
      Select_SM;
      T := Wait_For (MCat.Train_M131, 1_000);
      --  V_SM 600 km/h: the default set's 80 km/h the lower ceiling
      Give_Radio_Message (1, SM_Authorisation (T, V_SM => 120));
      Stand_X (300);
      Check (EVC_Core.Mode = M_SM and then EVC_Train_Data.Manoeuvre_Set
             and then not EVC_Train_Data.Valid
             and then EVC_Train_Data.Data.Max_Speed = 2_222
             and then EVC_Train_Data.Data.Brake_Percentage = 100,
             "SM data: from the authorisation the default Train Data in "
             & "force, no valid Train Data (3.18.3.9); mode "
             & Mode_T'Image (EVC_Core.Mode));
      Check (EVC_Train_Data.Length = 50_400
             and then EVC_Position.Train_Length_Known
             and then EVC_Position.Length_Of_Train = 50_400,
             "SM data: the train length the sum of the max safe consist "
             & "lengths, 102 + 402 m (3.18.3.2.4, 3.18.3.2.5.1):"
             & Length_T'Image (EVC_Train_Data.Length));
      Check (EVC_Core.Supervision.Active
             and then Natural (EVC_Core.Supervision.V_Perm) = 2_222
             and then EVC_Movement_Authority.MA_Present,
             "SM data: the MRSP and the EOA supervised with the default "
             & "set, the permitted speed its 80 km/h under the SSP's 100 "
             & "(4.4.21.1.8, 4.4.21.3.1):"
             & Natural'Image (Natural (EVC_Core.Supervision.V_Perm)));
      Input (TIU, (Byte (TIU_Signal_T'Pos (Cab_A_Active) + 1), 0));
      Stand_X (300);
      Check (not EVC_Mission.Mission and then not EVC_Train_Data.Manoeuvre_Set
             and then not EVC_Train_Data.Valid,
             "SM data: the mission ended, the default set no longer in "
             & "force, the Train Data still not valid (3.18.3.9)");
   end Scenario_SM_Default_Data;

   --  4.4.21.1.5: SM entered with the SSP and gradient of the
   --  authorisation from its LRBG at 100 m, the front end at 150 m, the
   --  consist 102 m in rear of the engine; 4.4.21.1.6: "Entering SM"
   --  shown while they do not reach the consist's rear end, withdrawn
   --  once its rear end passed the LRBG
   procedure Scenario_SM_Entering is
      Entering : constant Natural := Natural (EVC_DMI_Port.SS_Entering_SM);
      T        : Unsigned_64;
      Shown    : Natural;
      Ended    : Natural;
   begin
      Start_L2_SM;
      EVC_Core.Handle_Input (TIU, SCL_Frame (1, 0, 0, 0, 100, 98, 102));
      Stand_X (300);
      Shown := SS_Seen (Entering);
      Ended := SS_Ended (Entering);
      Select_SM;
      T := Wait_For (MCat.Train_M131, 1_000);
      Check (SS_Seen (Entering) = Shown,
             "SM entering: not shown before the authorisation");
      Give_Radio_Message (1, SM_Authorisation (T));
      Stand_X (300);
      Check (EVC_Core.Mode = M_SM
             and then SS_Seen (Entering) = Shown + 1
             and then SS_Ended (Entering) = Ended,
             "SM entering: in SM with the consist's rear end behind the "
             & "SSP and gradient's start, 'Entering SM' shown (4.4.21.1.5, "
             & "4.4.21.1.6); mode " & Mode_T'Image (EVC_Core.Mode));
      Speed_Cms := 500;
      Run_X (26_000);
      Stand_X (300);
      Speed_Cms := 1000;
      Check (EVC_Core.Mode = M_SM
             and then SS_Ended (Entering) = Ended + 1
             and then SS_Seen (Entering) = Shown + 1,
             "SM entering: the rear end past the LRBG, the SSP and gradient "
             & "known for the whole consist, the indication withdrawn "
             & "(4.4.21.1.6); mode " & Mode_T'Image (EVC_Core.Mode));
   end Scenario_SM_Entering;

   --  Message 7 acknowledging the message 133 of time stamp Sent
   function Consist_Ack (Sent : Unsigned_64) return Byte_Array is
      V : ETCS_Message.Value_Array := (others => 0);
   begin
      V (3) := Now_Stamp;
      V (5) := 123;
      V (6) := 10;
      V (7) := Sent;
      return Message_Of (MCat.Track_M7, V);
   end Consist_Ack;

   --  3.18.3.10, 3.18.3.10.1, 3.18.3.10.2: the safe consist length
   --  information for SM (message 133) sent on a change in SB in level 2
   --  with a session and after a request for SM, acknowledged by message
   --  7, sent again after the connection lost and re-established before
   --  the acknowledgement; not sent outside those periods
   procedure Scenario_SM_Integrity is
      T : Unsigned_64;
      Q : Integer;
      function Status return String is
        (" status" & Natural'Image (EVC_Sessions.Integrity_Status)
         & " mode " & Mode_T'Image (EVC_Core.Mode));
   begin
      --  a consist of the same length in both orientations (3.6.1.7: the
      --  min in front and the max in rear, or the reverse), so that the
      --  turn does not change the confirmed length ([7])
      Start_L2_SM;
      EVC_Core.Handle_Input (TIU, SCL_Frame (1, 0, 0, 0, 400, 400, 400));
      Stand_X (300);
      Select_SM;
      T := Wait_For (MCat.Train_M131, 1_000);
      Give_Radio_Message (1, SM_Authorisation (T, Q_DIR => 1));
      Stand_X (300);
      EVC_Core.Handle_Input (TIU, (14, 1));
      Stand_X (300);
      Check (EVC_Core.Mode = M_SM and then EVC_Sessions.Integrity_Status = 1,
             "SM integrity: in SM with the safe consist length, confirmed by "
             & "the TIU (Table 2c [3]):" & Status);
      --  'Continue in SM' (MSG_DRIVER_ACTION 17, argument 1), an
      --  authorisation opposite to the train orientation
      Input (DMI, (16#40#, 3, 0, 0, 0, 17, 1, 0));
      T := Wait_For (MCat.Train_M131, 1_000);
      Give_Radio_Message (1, SM_Authorisation (T, Q_DIR => 0));
      --  the status changes when the authorisation is received, so the
      --  position report of 5.21.2.2 A095 that follows it carries none
      Q := Report_Integrity (300);
      Check (Q = 0,
             "SM integrity: the position report after an SM authorisation "
             & "changing the train orientation, no information (Table 2c "
             & "[10], 5.21.2.2 A095): Q_INTEGRITY" & Integer'Image (Q));
      Stand_X (300);
      Check (EVC_Core.Mode = M_SM and then EVC_Sessions.Integrity_Status = 0,
             "SM integrity: an SM authorisation changing the train "
             & "orientation, no information (Table 2c [10]):" & Status);
      EVC_Core.Handle_Input (TIU, (14, 1));
      Stand_X (300);
      Check (EVC_Sessions.Integrity_Status = 0,
             "SM integrity: confirmed by the TIU after that authorisation, "
             & "no information kept (Table 2c [3], its last term):"
             & Status);
      --  the driver confirms (MSG_DRIVER_ACTION 10): the train known to be
      --  integer again, the report sent ([2], [5]); the TIU's next
      --  confirmation counts
      Input (DMI, (16#40#, 3, 0, 0, 0, 10, 0, 0));
      Stand_X (300);
      --  the TIU's confirmation in a cycle of reverse movement (towards
      --  cab B, cab A active): [3] asks no reverse movement currently
      --  performed
      EVC_Core.Handle_Input (TIU, (14, 1));
      Sample (-1);
      Cycle_X;
      Check (EVC_Sessions.Integrity_Status = 0,
             "SM integrity: confirmed by the TIU during a reverse movement, "
             & "no information kept (Table 2c [3]):" & Status);
      Stand_X (300);
      EVC_Core.Handle_Input (TIU, (14, 1));
      Stand_X (300);
      Check (EVC_Sessions.Integrity_Status = 1,
             "SM integrity: after the driver's confirmation the TIU's "
             & "counts again (Table 2c [2], [3]):" & Status);

      --  in SB without valid Train Data, a changed safe consist length
      --  sent by message 133 and not yet acknowledged
      Start_L2_SM;
      EVC_Core.Set_Mode_For_Test (M_SB, L2);
      Stand_X (300);
      EVC_Train_Data.Invalidate;
      EVC_Core.Handle_Input (TIU, SCL_Frame (1, 0, 0, 0, 300, 298, 302));
      T := Wait_For (MCat.Train_M133, 1_000);
      EVC_Core.Handle_Input (TIU, (14, 1));
      Stand_X (300);
      Check (T /= 0 and then EVC_Sessions.SM_Consist_Awaited
             and then EVC_Sessions.Integrity_Status = 0,
             "SM integrity: the safe consist length information for SM not "
             & "yet acknowledged, the TIU's confirmation not taken (Table "
             & "2c [3], 3.18.3.10.1):" & Status);
      Give_Radio_Message (1, Consist_Ack (T));
      Stand_X (300);
      EVC_Core.Handle_Input (TIU, (14, 1));
      Stand_X (300);
      Check (not EVC_Sessions.SM_Consist_Awaited
             and then EVC_Sessions.Integrity_Status = 1,
             "SM integrity: acknowledged by message 7, confirmed by the TIU "
             & "(Table 2c [3]):" & Status);
   end Scenario_SM_Integrity;

   procedure Scenario_SM_Consist_Info is
      T  : Unsigned_64;
      N0 : Natural;
   begin
      Start_L2_SM;
      EVC_Core.Handle_Input (TIU, SCL_Frame (1, 0, 0, 0, 300, 298, 302));
      Check (Wait_For (MCat.Train_M133, 1_000) = 0,
             "SM consist: in FS without a request no message 133 "
             & "(3.18.3.10)");
      EVC_Core.Set_Mode_For_Test (M_SB, L2);
      Stand_X (300);
      EVC_Core.Handle_Input (TIU, SCL_Frame (1, 0, 0, 0, 400, 398, 402));
      T := Wait_For (MCat.Train_M133, 1_000);
      Check (T /= 0 and then EVC_Sessions.SM_Consist_Awaited,
             "SM consist: in SB in level 2 with a session, a changed safe "
             & "consist length sent by message 133 (3.18.3.10)");
      Give_Radio_Message (1, Consist_Ack (T));
      Stand_X (300);
      Check (not EVC_Sessions.SM_Consist_Awaited,
             "SM consist: message 7 acknowledges it (3.18.3.10.1)");
      --  after a request for SM in FS: the safe consist length becoming
      --  unavailable is sent; the connection lost before the
      --  acknowledgement, the information sent again once re-established
      Start_L2_SM;
      Select_SM;
      Check (Wait_For (MCat.Train_M131, 1_000) /= 0,
             "SM consist: the request for SM sent");
      N0 := EVC_Sessions.SM_Consist_Sent;
      EVC_Core.Handle_Input (TIU, SCL_Frame (0));
      T := Wait_For (MCat.Train_M133, 1_000);
      Check (T /= 0 and then EVC_Sessions.SM_Consist_Sent = N0 + 1,
             "SM consist: after the request, the safe consist length "
             & "unavailable sent by message 133 (3.18.3.10)");
      EVC_Radio.Set_State (1, EVC_Radio.Connection_Lost);
      Stand_X (300);
      EVC_Radio.Set_State (1, EVC_Radio.Established);
      T := Wait_For (MCat.Train_M133, 1_000);
      Check (T /= 0 and then EVC_Sessions.SM_Consist_Sent = N0 + 2,
             "SM consist: the connection lost before the acknowledgement "
             & "and re-established, message 133 sent again (3.18.3.10.2)");
      Give_Radio_Message (1, Consist_Ack (T));
      Stand_X (300);
      Check (not EVC_Sessions.SM_Consist_Awaited,
             "SM consist: the resent one acknowledged (3.18.3.10.1)");
      --  6.5.1.6.6.3.1, 6.5.1.6.6.2.2: an RBC of system version 1.0
      --  takes neither message 133 nor message 131
      Start_L2_SM;
      EVC_Radio.Set_Version (1, 16);
      EVC_Core.Set_Mode_For_Test (M_SB, L2);
      Stand_X (300);
      N0 := EVC_Sessions.SM_Consist_Sent;
      EVC_Core.Handle_Input (TIU, SCL_Frame (1, 0, 0, 0, 500, 498, 502));
      Check (Wait_For (MCat.Train_M133, 1_000) = 0
             and then EVC_Sessions.SM_Consist_Sent = N0
             and then not EVC_Sessions.SM_Consist_Awaited,
             "SM consist: in SB in level 2 with an RBC of version 1.0, no "
             & "message 133 (6.5.1.6.6.3.1)");
      EVC_Radio.Set_Version (1, 34);
      EVC_Core.Handle_Input (TIU, SCL_Frame (1, 0, 0, 0, 400, 398, 402));
      Check (Wait_For (MCat.Train_M133, 1_000) = 0,
             "SM consist: nor to an RBC of version 2.2 (6.5.2.3.7.1)");
      EVC_Radio.Set_Version (1, 16);
      Select_SM;
      Check (Wait_For (MCat.Train_M131, 1_000) = 0,
             "SM consist: no request for SM (message 131) to an RBC of "
             & "version 1.0 (6.5.1.6.6.2.2)");
   end Scenario_SM_Consist_Info;

   procedure Scenario_Consist_To_Stand_By_L2 is
      T : Unsigned_64;
   begin
      Start_L2_SM;
      Check (EVC_Core.Mode = M_FS and then EVC_Train_Data.Valid,
             "SCL to SB in L2: FS with valid Train Data and a session");
      EVC_Core.Handle_Input (TIU, SCL_Frame (1, 1, 1, 1, 400, 400, 400));
      T := Wait_For (MCat.Train_M133, 1_000);
      Check (EVC_Core.Mode = M_SB and then not EVC_Train_Data.Valid,
             "SCL to SB in L2: 1 m in front of the engine, FS to SB "
             & "(4.6.3 [83])");
      Check (T /= 0 and then EVC_Sessions.SM_Consist_Awaited,
             "SCL to SB in L2: the safe consist length of the cycle that "
             & "brought SB sent by message 133 once in SB (3.18.3.10)");
      Give_Radio_Message (1, Consist_Ack (T));
      Stand_X (300);
      EVC_Core.Handle_Input (TIU, SCL_Frame (0));
      Stand_X (300);
   end Scenario_Consist_To_Stand_By_L2;

   --  3.15.1.3.3: in Supervised Manoeuvre the session with the Accepting
   --  RBC, once established, gets the safe consist length information
   --  (message 133) instead of the Train Data (129); message 7 on that
   --  session acknowledges it (3.18.3.10.1)
   procedure Scenario_SM_Handover is
      T  : Unsigned_64;
      N0 : Natural;
      D0 : Natural;
   begin
      Start_L2_SM;
      Select_SM;
      T := Wait_For (MCat.Train_M131, 1_000);
      Give_Radio_Message (1, SM_Authorisation (T));
      Stand_X (300);
      Check (EVC_Core.Mode = M_SM, "SM handover: SM entered");
      N0 := EVC_Sessions.SM_Consist_Sent;
      D0 := EVC_Sessions.Train_Data_Sent;
      EVC_Radio.Set_Peer (2, (NID_C => 123, NID_RBC => 2), 0);
      EVC_Radio.Set_State (2, EVC_Radio.Established);
      EVC_Radio.Set_Version (2, 48);
      EVC_Radio.Set_Roles (1, 2);
      T := Wait_On (MCat.Train_M133, 2, 1_000);
      Check (T /= 0 and then EVC_Sessions.SM_Consist_Sent = N0 + 1
             and then EVC_Sessions.Train_Data_Sent = D0
             and then EVC_Sessions.SM_Consist_Awaited,
             "SM handover: the session with the Accepting RBC established, "
             & "message 133 sent on it, not the Train Data (3.15.1.3.3)");
      Give_Radio_Message (2, Consist_Ack (T));
      Stand_X (300);
      Check (not EVC_Sessions.SM_Consist_Awaited,
             "SM handover: message 7 of the Accepting RBC acknowledges it "
             & "(3.18.3.10.1)");
      Check (Wait_On (MCat.Train_M133, 2, 1_000) = 0
             and then EVC_Sessions.Train_Data_Sent = D0,
             "SM handover: sent once (3.15.1.3.3)");
   end Scenario_SM_Handover;

   --  In SM with 70 m of the consist in front of the engine, the order to
   --  hand over to RBC 400 at 200 m from the LRBG 10 (the border at
   --  300 m), no session with RBC 400 established; the groups 30 (at
   --  265 m) and 40 (at 330 m) order the version 2.0 (packet 2): the
   --  first is read when the train's max safe front end has passed the
   --  border and the engine's not, the second after the engine's
   procedure Scenario_SM_Border_Engine is
      T : Unsigned_64;

      procedure Order_Version (NID : Natural; At_M : Integer_64) is
         P  : ETCS_Track_Packets.P2.Packet_T;
         W  : Writer_T;
         OK : Boolean;
      begin
         Add_Group (Group (NID, At_M));
         Version (Track_N) := 32;
         P.Q_DIR := 2;
         P.L_PACKET := 0;
         P.M_VERSION := 32;
         ETCS_Track_Packets.P2.Encode (P, W, OK);
         Finish_Carry (Track_N, 0, W, OK);
      end Order_Version;

      function Order return Byte_Array is
         W  : Writer_T;
         V  : ETCS_Message.Value_Array := (others => 0);
         OK : Boolean;
      begin
         V (3) := Now_Stamp;
         V (5) := 123;
         V (6) := 10;
         Start_Message (W, MCat.Track_M24, V);
         ETCS_Track_Packets.P131.Encode
           ((NID_PACKET     => 131,
             Q_DIR          => 2,
             L_PACKET       => 0,
             Q_SCALE        => 1,
             D_RBCTR        => 200,
             NID_C          => 5,
             NID_RBC        => 400,
             NID_RADIO      => 16#0077#,
             Q_SLEEPSESSION => 0), W, OK);
         Check (OK, "SM border: packet 131 encoded");
         return Message_Bytes (W);
      end Order;
   begin
      Start_L2_SM;
      EVC_Core.Set_Mode_For_Test (M_SB, L2);
      Stand_X (300);
      EVC_Core.Handle_Input (TIU, SCL_Frame (1, 70, 70, 70, 400, 398, 402));
      T := Wait_For (MCat.Train_M133, 1_000);
      Give_Radio_Message (1, Consist_Ack (T));
      Stand_X (300);
      Select_SM;
      T := Wait_For (MCat.Train_M131, 1_000);
      Give_Radio_Message (1, SM_Authorisation (T));
      Stand_X (300);
      Order_Version (30, 265);
      Order_Version (40, 330);
      Give_Radio_Message (1, Order);
      Stand_X (300);
      Check (EVC_Core.Mode = M_SM and then EVC_Sessions.RBC_Order_Stored
             and then EVC_System_Version.Operated = 3,
             "SM border: in SM, the order stored, the RBC's 3.0 operated: "
             & Mode_T'Image (EVC_Core.Mode) & " "
             & Boolean'Image (EVC_Sessions.RBC_Order_Stored) & " "
             & Boolean'Image (EVC_Sessions.SM_Consist_Awaited)
             & Natural'Image (EVC_System_Version.Operated));
      Run_X (27_000, 250);
      Stand_X (300);
      Check (EVC_Position.Engine_Short_Of_Border
             and then EVC_System_Version.Operated = 3,
             "SM border: the train's max safe front end past the border, "
             & "the engine's not: the group's order 2.0 not taken, 3.0 "
             & "kept (3.17.2.8 e); operated"
             & Natural'Image (EVC_System_Version.Operated) & " short "
             & Boolean'Image (EVC_Position.Engine_Short_Of_Border));
      Run_X (33_500, 250);
      Stand_X (300);
      Check (not EVC_Position.Engine_Short_Of_Border
             and then EVC_System_Version.Operated = 2,
             "SM border: the engine's max safe front end past the border, "
             & "the group's order 2.0 taken (3.17.2.8 e); operated"
             & Natural'Image (EVC_System_Version.Operated));
   end Scenario_SM_Border_Engine;

   --  The sm_direction of the last MSG_STATUS sent in Max_Ms, 16#FFFF#
   --  when none was sent
   function Last_SM_Direction (Max_Ms : Natural) return Natural is
      Last : Natural := 16#FFFF#;
   begin
      for C in 1 .. Max_Ms / 100 loop
         Stand_X (100);
         if Status_SM_Direction /= 16#FFFF# then
            Last := Status_SM_Direction;
         end if;
      end loop;
      return Last;
   end Last_SM_Direction;

   --  4.4.21.1.9, DMI 8.2.3.10: the SM authorised direction to the DMI,
   --  forward (SM01) after an authorisation in the orientation of the
   --  active cab, backward (SM02) after one opposite to it, none outside
   --  Supervised Manoeuvre
   procedure Scenario_SM_Direction is
      T : Unsigned_64;
   begin
      Start_L2_SM;
      Check (Last_SM_Direction (300) in 0 | 16#FFFF#,
             "SM direction: none in FS (4.4.21.1.9)");
      Select_SM;
      T := Wait_For (MCat.Train_M131, 1_000);
      Give_Radio_Message (1, SM_Authorisation (T));
      Check (Last_SM_Direction (500) = 1 and then EVC_Core.Mode = M_SM,
             "SM direction: the authorisation in the active cab's "
             & "orientation shown forward, SM01 (4.4.21.1.9, DMI "
             & "8.2.3.10)");
      EVC_Core.Set_Mode_For_Test (M_FS, L2);
      Check (Last_SM_Direction (300) = 0,
             "SM direction: none once the mode is no longer SM "
             & "(4.4.21.1.9)");
      Start_L2_SM;
      Select_SM;
      T := Wait_For (MCat.Train_M131, 1_000);
      Give_Radio_Message (1, SM_Authorisation (T, Q_DIR => 0));
      Check (Last_SM_Direction (500) = 2 and then EVC_Core.Mode = M_SM,
             "SM direction: the authorisation opposite to the active "
             & "cab shown backward, SM02 (4.4.21.1.9, DMI 8.2.3.10)");
   end Scenario_SM_Direction;

   --  4.12.1.2 Table: the brake command reasons over the mode changes of
   --  SM. "Safe consist length information no longer available" (R in
   --  SB): the consist lost in SM while moving, the desks closed (4.6.3
   --  [28]) before standstill, SB revokes the service brake and ends the
   --  DMI's entry 19. Footnote [2], "Roll Away Protection" (M [2] in SM):
   --  the train rolls back in FS, the protection brakes, at standstill
   --  without the acknowledgement the driver selects SM,
   --  the authorisation opposite to the train orientation (Q_DIR 0)
   --  revokes the brake
   procedure Scenario_SM_Brake_Reasons is
      function Reasons_Image return String is
        (" RA " & Boolean'Image (Cmd.Reasons (EVC_Brake_Commands.Roll_Away))
         & " DIR " & Boolean'Image (Cmd.Reasons (EVC_Brake_Commands.Direction))
         & " SDM " & Boolean'Image
                       (Cmd.Reasons (EVC_Brake_Commands.Speed_Distance))
         & " SS " & Boolean'Image
                      (Cmd.Reasons (EVC_Brake_Commands.Standstill_Supervision))
         & " OPP " & Boolean'Image (EVC_Radio_Authority.SM_Opposite)
         & " SBF " & Boolean'Image
                       (Cmd.Reasons (EVC_Brake_Commands.Service_Brake_Failed)));
      T     : Unsigned_64;
      SCL   : constant Natural :=
        Natural (EVC_DMI_Port.SS_Safe_Consist_Length);
      Ended : Natural;
   begin
      Start_L2_SM;
      Select_SM;
      T := Wait_For (MCat.Train_M131, 1_000);
      Give_Radio_Message (1, SM_Authorisation (T));
      Stand_X (300);
      Run_X (Train_Cm + 5_000, 500);
      EVC_Core.Handle_Input (TIU, SCL_Frame (0));
      Run_X (Train_Cm + 500, 250);
      Ended := SS_Ended (SCL);
      Check (EVC_Core.Mode = M_SM
             and then EVC_Stored_Information.Consist_Brake
             and then EVC_Procedures.Any_SB (EVC_Procedures.Brake_Demand),
             "SM brake reasons: the consist lost in SM while moving, the "
             & "service brake (4.4.21.1.12)");
      Input (TIU, (Byte (TIU_Signal_T'Pos (Cab_A_Active) + 1), 0));
      Run_X (Train_Cm + 300, 100);
      Run_X (Train_Cm + 300, 100);
      Check (EVC_Core.Mode = M_SB
             and then not EVC_Procedures.Any_SB (EVC_Procedures.Brake_Demand)
             and then SS_Ended (SCL) = Ended + 1,
             "SM brake reasons: the desks closed while moving, SB revokes "
             & "the consist's service brake, entry 19 ended (4.12.1.2 "
             & "Table: R in SB); mode " & Mode_T'Image (EVC_Core.Mode)
             & ", SB " & Boolean'Image (EVC_Procedures.Any_SB (EVC_Procedures.Brake_Demand))
             & ", ended" & Natural'Image (SS_Ended (SCL) - Ended));
      Start_L2_SM;
      Input (TIU, (Byte (TIU_Signal_T'Pos (Direction_Controller) + 1), 1));
      Run_X (Train_Cm - 400, 100);
      Stand_X (300);
      Check (EVC_Core.Mode = M_FS and then Cmd.EB
             and then Cmd.Reasons (EVC_Brake_Commands.Roll_Away),
             "SM brake reasons: the controller forward, the train rolls "
             & "back 4 m in FS: the roll away protection (3.14.2); mode "
             & Mode_T'Image (EVC_Core.Mode) & ", EB "
             & Boolean'Image (Cmd.EB));
      Select_SM;
      T := Wait_For (MCat.Train_M131, 1_000);
      Give_Radio_Message (1, SM_Authorisation (T, Q_DIR => 0));
      Stand_X (300);
      Check (EVC_Core.Mode = M_SM
             and then not Cmd.Reasons (EVC_Brake_Commands.Roll_Away)
             and then not Cmd.EB,
             "SM brake reasons: SM entered by an authorisation that changes "
             & "the train orientation revokes the protection (4.12.1.2 "
             & "Table-footnote [2]); mode " & Mode_T'Image (EVC_Core.Mode)
             & ", EB " & Boolean'Image (Cmd.EB) & Reasons_Image);
   end Scenario_SM_Brake_Reasons;

   --  3.14.1.11.1, 3.14.1.11.2, 4.12.1.2 Table, "Roll Away Protection":
   --  the train rolls back in FS and the protection brakes; at standstill
   --  without the acknowledgement, an SM authorisation in the train
   --  orientation enters SM, where the cell is M [2]: the brake is kept;
   --  again from FS, the desk closed enters SB, where the cell is R: the
   --  brake is revoked
   procedure Scenario_Brake_Reason_Mode_Change is
      T : Unsigned_64;

      procedure Roll_Back (What : String) is
      begin
         Start_L2_SM;
         Input (TIU, (Byte (TIU_Signal_T'Pos (Direction_Controller) + 1), 1));
         Run_X (Train_Cm - 400, 100);
         Stand_X (300);
         Check (EVC_Core.Mode = M_FS and then Cmd.EB
                and then Cmd.Reasons (EVC_Brake_Commands.Roll_Away),
                "brake reason over a mode change, " & What & ": the train "
                & "rolls back 4 m in FS, the roll away protection brakes "
                & "(3.14.2); mode " & Mode_T'Image (EVC_Core.Mode) & ", EB "
                & Boolean'Image (Cmd.EB));
      end Roll_Back;
   begin
      Roll_Back ("M");
      Select_SM;
      T := Wait_For (MCat.Train_M131, 1_000);
      Give_Radio_Message (1, SM_Authorisation (T));
      Stand_X (300);
      Check (EVC_Core.Mode = M_SM
             and then not EVC_Radio_Authority.SM_Opposite
             and then Cmd.Reasons (EVC_Brake_Commands.Roll_Away)
             and then Cmd.EB,
             "brake reason over a mode change, M: SM entered by an "
             & "authorisation in the train orientation keeps the roll away "
             & "protection's brake (4.12.1.2 Table: M [2]); mode "
             & Mode_T'Image (EVC_Core.Mode) & ", EB "
             & Boolean'Image (Cmd.EB));
      Roll_Back ("R");
      Input (TIU, (Byte (TIU_Signal_T'Pos (Cab_A_Active) + 1), 0));
      Stand_X (300);
      Check (EVC_Core.Mode = M_SB
             and then not Cmd.Reasons (EVC_Brake_Commands.Roll_Away)
             and then not Cmd.EB,
             "brake reason over a mode change, R: SB entered by the desk "
             & "closed revokes the roll away protection's brake (4.12.1.2 "
             & "Table: R in SB); mode " & Mode_T'Image (EVC_Core.Mode)
             & ", EB " & Boolean'Image (Cmd.EB));
   end Scenario_Brake_Reason_Mode_Change;

   procedure Scenario_SM_Request is
      T : Unsigned_64;
   begin
      Start_L2_SM;
      Check (EVC_Core.Mode = M_FS and then not EVC_Sessions.SM_Waiting,
             "SM request: FS in level 2, the safe consist length available");
      Select_SM;
      T := Wait_For (MCat.Train_M131, 1_000);
      Check (T /= 0 and then EVC_Sessions.SM_Waiting
             and then EVC_Sessions.SM_Requests_Sent = 1,
             "SM request: 'Initiate SM' at standstill sends message 131 "
             & "and waits for the RBC (5.21.2.2 S0, E015, A045, S050)");
      Check (Request_P12_Speed
               = Natural'Min
                   (((Natural (EVC_Train_Data.Data.Max_Speed) * 36 + 500)
                     / 1000) / 5, 120),
             "SM request: outside SM the request carries packet 12, "
             & "V_MAXTRAIN from the Train Data (5.21.2.2 A045 b), 8.6.2.1); "
             & "got" & Integer'Image (Request_P12_Speed));
      Give_Radio_Message (1, SM_Refused (T + 1));
      Stand_X (200);
      Check (EVC_Sessions.SM_Waiting,
             "SM request: an answer to another request not taken (4.8.4 "
             & "[14])");
      declare
         Shown : constant Natural :=
           SS_Seen (Natural (EVC_DMI_Port.SS_SM_Refused));
      begin
         EVC_Core.Set_Mode_For_Test (M_FS, L1);
         Give_Radio_Message (1, SM_Refused (T));
         Stand_X (200);
         Check (EVC_Sessions.SM_Waiting
                and then SS_Seen (Natural (EVC_DMI_Port.SS_SM_Refused))
                         = Shown,
                "SM request: SM refused in level 1, rejected by 4.8.3, "
                & "neither ends the wait nor is shown (4.8.4, B952)");
         EVC_Core.Set_Mode_For_Test (M_FS, L2);
         Stand_X (200);
      end;
      Give_Radio_Message (1, SM_Refused (T));
      Stand_X (200);
      Check (not EVC_Sessions.SM_Waiting and then EVC_Sessions.SM_Answer = 0
             and then EVC_Core.Mode = M_FS,
             "SM request: SM refused ends the wait, the mode stays "
             & "(5.21.2.2 E215, A220)");

      --  5.21.4.1: no answer
      Select_SM;
      Check (Wait_For (MCat.Train_M131, 1_000) /= 0
             and then Wait_For (MCat.Train_M131, 14_000) = 0
             and then Wait_For (MCat.Train_M131, 2_000) /= 0
             and then Wait_For (MCat.Train_M131, 16_000) /= 0
             and then Wait_For (MCat.Train_M131, 16_000) /= 0,
             "SM request: no answer, 131 repeated every 15 s, 3 times "
             & "(5.21.4.1)");
      Check (Wait_For (MCat.Train_M131, 16_000) = 0
             and then not EVC_Sessions.SM_Waiting
             and then EVC_Core.Mode = M_FS,
             "SM request: then the request ends, the driver informed "
             & "(5.21.4.1)");

      --  S0: no request without the safe consist length
      EVC_Core.Handle_Input (TIU, SCL_Frame (0));
      Stand_X (300);
      Select_SM;
      Check (Wait_For (MCat.Train_M131, 2_000) = 0
             and then not EVC_Sessions.SM_Waiting,
             "SM request: none without the safe consist length available "
             & "(5.21.2.2 S0, 4.4.21.1.3)");

      --  A045: the report's front end from the safe consist length in
      --  front of the engine
      EVC_Core.Handle_Input (TIU, SCL_Frame (1, 0, 0, 0, 400, 398, 402));
      Stand_X (300);
      Check (Same_Report,
             "SM request: nothing in front of the engine, the report of 131 "
             & "is the position report (5.21.2.2 A045)");
      EVC_Core.Handle_Input (TIU, SCL_Frame (1, 50, 49, 52, 400, 398, 402));
      Stand_X (300);
      --  4.6.3 [83] took the train to Stand-By: the mode and the valid
      --  Train Data set back, the subject is the report of 131
      EVC_Core.Set_Mode_For_Test (Legacy_Mode, L2);
      Stand_X (300);
      Check (Front_Moved (5_000, 100, 200),
             "SM request: 50 m in front of the engine (49 .. 52), the report "
             & "of 131 has its front end 50 m ahead, the confidence interval "
             & "1 m and 2 m wider (5.21.2.2 A045, 3.18.3.2.5.1)");
      Select_SM;
      Check (Wait_For (MCat.Train_M131, 1_000) /= 0,
             "SM request: 131 sent with the consist in front (5.21.2.2 "
             & "A045)");
   end Scenario_SM_Request;

   --  4.8.4 [1] in level 2, Post Trip: message 5 (SM refused) is taken
   --  only after the recognition of the exit from TR (message 6) with a
   --  more recent time stamp than the trip; a message 6 stamped before
   --  the trip does not count, for the session half (message 5) and the
   --  authority half (EVC_Radio_Authority.Trip_Exit_Recognised) alike
   procedure Scenario_SM_Post_Trip is
      T, Before : Unsigned_64;
      Shown     : Natural;
      function M6 (Stamp : Unsigned_64) return Byte_Array is
         V : ETCS_Message.Value_Array := (others => 0);
      begin
         V (3) := Stamp;
         V (5) := 123;
         V (6) := 10;
         return Message_Of (MCat.Track_M6, V);
      end M6;
   begin
      Start_L2_SM;
      Stand_X (200);
      Before := Now_Stamp;
      --  the trip by an unconditional emergency stop (message 16), then
      --  the driver's acknowledgement: PT
      declare
         V : ETCS_Message.Value_Array := (others => 0);
      begin
         V (3) := Before;
         V (5) := 123;
         V (6) := 10;
         V (7) := 3;
         Give_Radio_Message (1, Message_Of (MCat.Track_M16, V));
      end;
      Stand_X (500);
      EVC_Core.Handle_Input
        (DMI, Frame (EVC_DMI_Port.MSG_DRIVER_ACTION, (2, 1, 0, 0, 0)));
      Stand_X (500);
      Check (EVC_Core.Mode = M_PT,
             "SM post trip: the trip acknowledged, PT, got "
             & EVC_Core.Mode'Image);
      --  5.11.2.2 S120: before any message 6 the choices of S140 are not
      --  offered (MSG_ONBOARD rbc bit1, the DMI's "pending emergency stop")
      Check (Onboard_Field (3) / 2 mod 2 = 1,
             "SM post trip: before the acknowledgement of the PT report, "
             & "Initiate SM not offered (5.11.2.2 S120)");
      --  consistent (3.16.3.3.3: above message 16) but before the trip
      Give_Radio_Message (1, M6 (Before + 1));
      Stand_X (200);
      Select_SM;
      T := Wait_For (MCat.Train_M131, 1_000);
      Shown := SS_Seen (Natural (EVC_DMI_Port.SS_SM_Refused));
      Give_Radio_Message (1, SM_Refused (T));
      Stand_X (200);
      Check (T /= 0 and then EVC_Sessions.SM_Waiting
             and then SS_Seen (Natural (EVC_DMI_Port.SS_SM_Refused))
                      = Shown,
             "SM post trip: message 6 stamped before the trip, SM refused "
             & "rejected (4.8.4 [1])");
      --  one recognition for both halves: the authority half takes no
      --  exit from TR the session half did not recognise
      Check (not EVC_Radio.Trip_Exit_Recognised
             and then not EVC_Radio_Authority.Trip_Exit_Recognised,
             "SM post trip: message 6 stamped before the trip, no exit "
             & "from TR recognised by either half (4.8.4 [1])");
      --  5.11.2.2 A115, S120, E125: any message 6 in PT acknowledges the
      --  PT report: "Start" requests an MA (S140 b), S150)
      Check (EVC_Radio_Authority.Trip_Exit_Acknowledged,
             "SM post trip: message 6 stamped before the trip acknowledges "
             & "the PT report (5.11.2.2 S120)");
      Check (EVC_Radio_Authority.Emergency_Stops = 1
             and then Onboard_Field (3) / 2 mod 2 = 1,
             "SM post trip: acknowledged, the emergency stop pending, "
             & "Initiate SM still not offered (5.11.2.2 D130, S130)");
      Give_Radio_Message (1, M6 (Now_Stamp));
      Stand_X (200);
      Check (EVC_Radio.Trip_Exit_Recognised
             and then EVC_Radio_Authority.Trip_Exit_Recognised,
             "SM post trip: message 6 more recent than the trip, the exit "
             & "from TR recognised by both halves (4.8.4 [1])");
      Give_Radio_Message (1, SM_Refused (T));
      Stand_X (200);
      Check (not EVC_Sessions.SM_Waiting
             and then SS_Seen (Natural (EVC_DMI_Port.SS_SM_Refused))
                      > Shown,
             "SM post trip: message 6 more recent than the trip, SM "
             & "refused taken and shown (4.8.4 [1])");
      --  the stop revoked (message 18, E135): S140, Initiate SM offered
      declare
         V : ETCS_Message.Value_Array := (others => 0);
      begin
         V (3) := Now_Stamp;
         V (5) := 123;
         V (6) := 10;
         V (7) := 3;
         Give_Radio_Message (1, Message_Of (MCat.Track_M18, V));
      end;
      Stand_X (200);
      Check (EVC_Core.Mode = M_PT
             and then EVC_Radio_Authority.Emergency_Stops = 0
             and then Onboard_Field (3) / 2 mod 2 = 0,
             "SM post trip: the stop revoked, Initiate SM offered "
             & "(5.11.2.2 E135, S140 c)); rbc"
             & Natural'Image (Onboard_Field (3)));
      --  5.11.2.2 S140 c): the driver selects SM (E190), the procedure of
      --  5.21 runs from PT; refused (E200), back to S140, then authorised
      Select_SM;
      T := Wait_For (MCat.Train_M131, 1_000);
      Check (T /= 0 and then EVC_Sessions.SM_Waiting,
             "SM post trip: 'Initiate SM' in PT sends message 131 "
             & "(5.11.2.2 S140 c) E190, 5.21.2.2 A045)");
      Give_Radio_Message (1, SM_Refused (T));
      Stand_X (200);
      Check (EVC_Core.Mode = M_PT and then not EVC_Sessions.SM_Waiting,
             "SM post trip: SM refused, back to S140 in PT (5.11.2.2 "
             & "E200)");
      Select_SM;
      T := Wait_For (MCat.Train_M131, 1_000);
      Give_Radio_Message (1, SM_Authorisation (T));
      Stand_X (300);
      Check (T /= 0 and then EVC_Core.Mode = M_SM,
             "SM post trip: the authorisation, SM entered from PT (5.11.2.2 "
             & "S140 c), 4.6.3 [81])");
   end Scenario_SM_Post_Trip;

   procedure Scenario_SM_Start_Of_Mission is
      T : Unsigned_64;
   begin
      Start_L2_SM;
      EVC_Core.Set_Mode_For_Test (M_SB, L2);
      Stand_X (300);
      Check (EVC_Core.Mode = M_SB and then EVC_Position.LRBG.Valid
             and then EVC_Train_Data.Consist_Available,
             "SM at S10: Stand-By in level 2, the position referred to an "
             & "LRBG, the safe consist length available (5.4.3.2 S10)");
      Select_SM;
      T := Wait_For (MCat.Train_M131, 1_000);
      Check (T /= 0 and then EVC_Sessions.SM_Waiting,
             "SM at S10: 'Initiate SM' in Stand-By sends message 131 "
             & "(5.4.3.2 S10 E34, 5.21.2.2 A045)");
      Give_Radio_Message (1, SM_Refused (T));
      Stand_X (200);
      Check (EVC_Core.Mode = M_SB and then not EVC_Sessions.SM_Waiting,
             "SM at S10: SM refused, back to S10 in Stand-By (5.4.3.2 "
             & "E35)");
      Select_SM;
      T := Wait_For (MCat.Train_M131, 1_000);
      Give_Radio_Message (1, SM_Authorisation (T));
      Stand_X (300);
      Check (T /= 0 and then EVC_Core.Mode = M_SM
             and then EVC_Mission.Mission,
             "SM at S10: the authorisation, the mission starts in SM "
             & "(5.4.3.2 S10 E34, 4.6.3 [81])");
   end Scenario_SM_Start_Of_Mission;

   --  SM entered as in the Start of Mission of S10 (session 1 with RBC 1
   --  established), then the group 30 at 230 m orders a session with RBC
   --  300 and the group 40 at 320 m the termination of the sessions
   procedure Scenario_SM_Session_Order is
      use type ETCS_Variables.NID_RBC_T;
      use type ETCS_Variables.NID_BG_T;
      use type EVC_Radio.RBC_Contact_T;
      use type EVC_Radio.Session_State_T;
      T      : Unsigned_64;
      Before : EVC_Radio.RBC_Contact_T;

      function With_300 return Boolean is
        (for some S in EVC_Radio.Session_T =>
            EVC_Radio.Info (S).State /= EVC_Radio.Idle
            and then EVC_Radio.Info (S).RBC.NID_RBC = 300);
   begin
      Start_L2_SM;
      EVC_Core.Set_Mode_For_Test (M_SB, L2);
      Stand_X (300);
      Select_SM;
      T := Wait_For (MCat.Train_M131, 1_000);
      Give_Radio_Message (1, SM_Authorisation (T));
      Stand_X (300);
      Check (T /= 0 and then EVC_Core.Mode = M_SM,
             "SM order: Supervised Manoeuvre entered (5.4.3.2 S10 E34)");
      Before := EVC_Radio.Contact;
      Order_Session_Group (30, 230, Q_RBC => 1, NID_RBC => 300);
      Order_Session_Group (40, 320, Q_RBC => 0, NID_RBC => 1);
      Run_X (27_000, 250);
      Stand_X (300);
      Check (EVC_Core.Mode = M_SM and then EVC_Position.LRBG.Id.NID_BG = 30
             and then not With_300 and then EVC_Radio.Contact = Before
             and then EVC_Radio.Info (1).State = EVC_Radio.Established,
             "SM order: in SM the order to establish a session with RBC "
             & "300 rejected, no session, the contact unchanged (4.8.4.2 "
             & "[12]); LRBG" & EVC_Position.LRBG.Id.NID_BG'Image & " with 300 "
             & With_300'Image & " session 1 "
             & EVC_Radio.Info (1).State'Image);
      Run_X (33_500, 250);
      Stand_X (300);
      Check (EVC_Position.LRBG.Id.NID_BG = 40
             and then EVC_Radio.Info (1).State
                      in EVC_Radio.Terminating | EVC_Radio.Idle,
             "SM order: in SM the order to terminate taken, session 1 "
             & "terminated (4.8.4.2 [12], 3.5.5.1 a); LRBG"
             & EVC_Position.LRBG.Id.NID_BG'Image & " session 1 "
             & EVC_Radio.Info (1).State'Image);
   end Scenario_SM_Session_Order;

   procedure Scenario_SM_Gamma is
      T   : Unsigned_64;
      F   : Dist_T;
      D   : EVC_Supervision_Input.Train_Data_T;
      Cat : EVC_Train_Data.Categories_T;
      --  the interval of 3.6.4.1.5 is the odometer's part widened by
      --  Over and Under (cm)
      function Widened (Over, Under : Length_T) return Boolean is
        (EVC_Position.LRBG.Valid
         and then EVC_Position.Interval_Over
                    = EVC_Position.Doubt_Over + Over
         and then EVC_Position.Interval_Under
                    = EVC_Position.Doubt_Under + Under);
      function Terms return String is
        (Length_T'Image (EVC_Position.Gamma_Over)
         & Length_T'Image (EVC_Position.Gamma_Under)
         & " mode " & Mode_T'Image (EVC_Core.Mode));
   begin
      Start_L2_SM;
      D := EVC_Train_Data.Data;
      Cat := EVC_Train_Data.Categories;
      Check (Widened (0, 0), "SM gamma: FS with valid Train Data, gamma 0 "
             & "(3.6.4.1.5):" & Terms);
      --  50 m in front of the engine (49 .. 52), 40 m in rear (398 ..
      --  402): the Train Data no longer valid (3.18.3.5 a)
      EVC_Core.Set_Mode_For_Test (M_SB, L2);
      EVC_Core.Handle_Input (TIU, SCL_Frame (1, 50, 49, 52, 400, 398, 402));
      --  the message 133 of the change acknowledged: 4.8.3 [17] would
      --  reject the SM authorisation below
      T := Wait_For (MCat.Train_M133, 300);
      Give_Radio_Message (1, Consist_Ack (T));
      Stand_X (300);
      Check (EVC_Core.Mode = M_SB and then not EVC_Train_Data.Valid
             and then Widened (100, 200),
             "SM gamma: Stand-By without valid Train Data with the safe "
             & "consist length, the interval wider by the consist in front "
             & "of the engine, the orientation the active cab's, 1 m and "
             & "2 m (3.6.4.1.5 last sentence):" & Terms);
      --  4.4.7.1.6 b), 3.6.1.7: in SB the rear end by the consist, the
      --  min length in front and the max in rear of the engine
      Check (EVC_Core.Mode = M_SB
             and then EVC_Position.Train_Length_Known
             and then Natural (EVC_Position.Length_Of_Train) = 45_100
             and then EVC_Position.Min_Safe_Rear
                      = EVC_Position.Min_Safe_Front - 45_100,
             "SM gamma: in SB without valid Train Data the min safe rear end "
             & "by the consist's min in front and max in rear (4.4.7.1.6 b), "
             & "3.6.1.7):"
             & EVC_Distances.Length_T'Image (EVC_Position.Length_Of_Train));
      --  3.6.1.3.4, 4.4.7.1.6 b): the front end by the consist in front
      F := EVC_Position.Estimated_Front;
      Check (EVC_Position.Front_Shifted and then Same_Report,
             "SM gamma: in SB without valid Train Data with the safe consist "
             & "length the estimated front end takes the consist in front "
             & "into account, the position report with it (3.6.1.3.4, "
             & "4.4.7.1.6 b)):" & Dist_T'Image (F));
      EVC_Train_Data.Set (D, Cat);
      Stand_X (300);
      Check (EVC_Train_Data.Valid and then Widened (0, 0),
             "SM gamma: valid Train Data in Stand-By, gamma 0 (3.6.4.1.5):"
             & Terms);
      Check (not EVC_Position.Front_Shifted
             and then F - EVC_Position.Estimated_Front = 5_000,
             "SM gamma: valid Train Data in Stand-By, the front end the "
             & "engine's again, 50 m behind (3.6.1.3.4):"
             & Dist_T'Image (F - EVC_Position.Estimated_Front));
      EVC_Core.Set_Mode_For_Test (M_FS, L2);
      Stand_X (300);
      Select_SM;
      T := Wait_For (MCat.Train_M131, 1_000);
      Stand_X (200);
      Check (EVC_Sessions.SM_Waiting and then Widened (100, 200),
             "SM gamma: a Supervised Manoeuvre request awaiting its answer, "
             & "gamma 1 (3.6.4.1.5 last sentence):" & Terms);
      Give_Radio_Message (1, SM_Refused (T));
      Stand_X (200);
      Check (not EVC_Sessions.SM_Waiting and then Widened (0, 0),
             "SM gamma: the request refused, gamma 0 (3.6.4.1.5):" & Terms);
      Select_SM;
      T := Wait_For (MCat.Train_M131, 1_000);
      Give_Radio_Message (1, SM_Authorisation (T));
      Stand_X (300);
      Check (EVC_Core.Mode = M_SM and then Widened (100, 200),
             "SM gamma: from the first authorisation the consist's term "
             & "once, not twice (3.6.4.1.5 last sentence, 4.4.21.1.7):"
             & Terms);
      EVC_Core.Set_Mode_For_Test (M_NL, L2);
      Stand_X (300);
      Check (not EVC_Position.Manoeuvre_Orientation
             and then EVC_Core.Mode = M_SB
             and then not EVC_Train_Data.Valid
             and then Widened (100, 200),
             "SM gamma: Non Leading ends the manoeuvre's term; back in "
             & "Stand-By without valid Train Data with the safe consist "
             & "length, the Stand-By term (3.6.4.1.5 last sentence):"
             & Terms);
      F := EVC_Position.Estimated_Front;
      EVC_Core.Handle_Input (TIU, SCL_Frame (0));
      Stand_X (300);
      Check (Widened (0, 0),
             "SM gamma: the safe consist length no longer available, gamma "
             & "0 (3.6.4.1.5):" & Terms);
      Check (not EVC_Position.Front_Shifted
             and then F - EVC_Position.Estimated_Front = 5_000,
             "SM gamma: the safe consist length no longer available, the "
             & "front end the engine's again (3.6.1.3.4):"
             & Dist_T'Image (F - EVC_Position.Estimated_Front));
   end Scenario_SM_Gamma;

   --  M_REMOTE_SHUNTING_STATE of the last JRU record 51 (SUBSET-027
   --  4.2.4.51) written during the last RS_Within, -1 when none was
   RS_Record : Integer := -1;

   --  The remote shunting information of the TIU output (EVC_Ports,
   --  TIU_RS_Tag) last sent while standing Max_Ms, -1 when none was
   function RS_Within (Max_Ms : Natural) return Integer is
      Last : Integer := -1;
   begin
      RS_Record := -1;
      for C in 1 .. Max_Ms / 100 loop
         Stand_X (100);
         if JRU_Count (51) > 0 then
            RS_Record := JRU_Field (51, 0, 1);
         end if;
         for I in 1 .. Rec_Count loop
            if Recs (I).Port = TIU
              and then Rec_Length (I) = EVC_Ports.TIU_RS_Length
              and then Byte_At (I, 1) = Natural (EVC_Ports.TIU_RS_Tag)
            then
               Last := Byte_At (I, 2);
            end if;
         end loop;
      end loop;
      return Last;
   end RS_Within;

   procedure Scenario_SM_Remote_Shunting is
      T : Unsigned_64;
      R : Integer;
   begin
      Start_L2_SM;
      Select_SM;
      T := Wait_For (MCat.Train_M131, 1_000);
      Check (RS_Within (300) = -1,
             "SM remote shunting: nothing sent before SM, not permitting "
             & "(SUBSET-034 2.2.6)");
      Give_Radio_Message (1, SM_Authorisation (T));
      R := RS_Within (500);
      Check (EVC_Core.Mode = M_SM
             and then R = Natural (EVC_Ports.TIU_RS_Ready),
             "SM remote shunting: in SM ready for remote shunting, the "
             & "engine orientation the same as the MA's direction "
             & "(4.4.21.1.13, SUBSET-034 2.2.6):" & Integer'Image (R));
      Check (RS_Record = 1,
             "SM remote shunting: the JRU records the output permitting "
             & "remote shunting, record 51 with 1 (SUBSET-027 4.2.4.51):"
             & Integer'Image (RS_Record));
      EVC_Core.Set_Mode_For_Test (M_SB, L2);
      R := RS_Within (300);
      Check (R = 0, "SM remote shunting: out of SM, not permitting "
             & "(SUBSET-034 2.2.6):" & Integer'Image (R));
      Check (RS_Record = 0,
             "SM remote shunting: the JRU records the output no longer "
             & "permitting, record 51 with 0 (SUBSET-027 4.2.4.51):"
             & Integer'Image (RS_Record));
      Start_L2_SM;
      Select_SM;
      T := Wait_For (MCat.Train_M131, 1_000);
      Give_Radio_Message (1, SM_Authorisation (T, Q_DIR => 0));
      R := RS_Within (500);
      Check (EVC_Core.Mode = M_SM
             and then R = Natural (EVC_Ports.TIU_RS_Ready
                                   or EVC_Ports.TIU_RS_Opposite),
             "SM remote shunting: the MA opposite, the engine orientation "
             & "opposite to its direction (4.4.21.1.13):"
             & Integer'Image (R));
      Start_X;
      EVC_Core.Set_Mode_For_Test (M_SH, L1);
      R := RS_Within (300);
      Check (EVC_Core.Mode = M_SH
             and then R = Natural (EVC_Ports.TIU_RS_Ready),
             "SH remote shunting: in Shunting ready for remote shunting "
             & "(4.4.8.1.4, SUBSET-034 2.2.6):" & Integer'Image (R)
             & " mode " & Mode_T'Image (EVC_Core.Mode));
   end Scenario_SM_Remote_Shunting;

   --  4.8.3 [17] (SUBSET-076 4080300_21 steps 122 to 127): in SM in level
   --  2, a message 133 sent and not acknowledged, a general message with
   --  a level crossing (packet 88, the row Level Crossing information,
   --  level 2: A [3] [17]) or a TSR (packet 65, A [3] [17]) rejected;
   --  after the acknowledgement (message 7, 3.18.3.10.1) both taken
   procedure Scenario_SM_Consist_Rejects is
      T : Unsigned_64;
      function General (With_LX : Boolean) return Byte_Array is
         W  : Writer_T;
         V  : ETCS_Message.Value_Array := (others => 0);
         OK : Boolean;
      begin
         V (3) := Now_Stamp;
         V (5) := 123;
         V (6) := 10;
         Start_Message (W, MCat.Track_M24, V);
         if With_LX then
            ETCS_Track_Packets.P88.Encode
              (Sim_Telegrams.Level_Crossing
                 (7, 300, 20, Guarded => False, Kmh => 20, Stop => True,
                  L_Stop_M => 30), W, OK);
         else
            ETCS_Track_Packets.P65.Encode
              (Sim_Telegrams.TSR (3, 300, 100, 40), W, OK);
         end if;
         Check (OK, "SM consist: packet encoded");
         return Message_Bytes (W);
      end General;
      function LX_Stored return Boolean is
        (for some I in 1 .. EVC_Track_Description.Max_LX =>
           EVC_Track_Description.LX_Item (I).Used);
      --  a general message with an adhesion factor (packet 71, the row
      --  Adhesion Factor, level 2: A) and the level crossing (packet 88,
      --  A [3] [17]); or with an RBC transition order (packet 131, A [3]
      --  [15] [17]) alone
      function Pair (Order : Boolean) return Byte_Array is
         W  : Writer_T;
         V  : ETCS_Message.Value_Array := (others => 0);
         AD : ETCS_Track_Packets.P71.Packet_T;
         OK : Boolean;
      begin
         V (3) := Now_Stamp;
         V (5) := 123;
         V (6) := 10;
         Start_Message (W, MCat.Track_M24, V);
         if Order then
            ETCS_Track_Packets.P131.Encode
              ((NID_PACKET     => 131,
                Q_DIR          => 2,
                L_PACKET       => 0,
                Q_SCALE        => 1,
                D_RBCTR        => 900,
                NID_C          => 5,
                NID_RBC        => 400,
                NID_RADIO      => 16#0077#,
                Q_SLEEPSESSION => 0), W, OK);
         else
            AD.Q_DIR := 2;
            AD.Q_SCALE := 1;
            AD.D_ADHESION := 200;
            AD.L_ADHESION := 300;
            AD.M_ADHESION := 0;
            ETCS_Track_Packets.P71.Encode (AD, W, OK);
            if OK then
               ETCS_Track_Packets.P88.Encode
                 (Sim_Telegrams.Level_Crossing
                    (7, 300, 20, Guarded => False, Kmh => 20, Stop => True,
                     L_Stop_M => 30), W, OK);
            end if;
         end if;
         Check (OK, "SM consist: packets encoded");
         return Message_Bytes (W);
      end Pair;
   begin
      --  the change of the safe consist length sent in SB (3.18.3.10),
      --  then SM
      Start_L2_SM;
      EVC_Core.Set_Mode_For_Test (M_SB, L2);
      Stand_X (300);
      EVC_Core.Handle_Input (TIU, SCL_Frame (1, 0, 0, 0, 500, 498, 502));
      T := Wait_For (MCat.Train_M133, 1_000);
      EVC_Core.Set_Mode_For_Test (M_SM, L2);
      Stand_X (300);
      Give_Radio_Message (1, General (With_LX => True));
      Stand_X (300);
      Give_Radio_Message (1, General (With_LX => False));
      Stand_X (300);
      Check (T /= 0 and then EVC_Sessions.SM_Consist_Awaited
             and then not LX_Stored
             and then EVC_Track_Description.TSR_Count = 0,
             "SM consist: message 133 sent, not acknowledged: the level "
             & "crossing and the TSR of a general message rejected (4.8.3 "
             & "[17]):" & Unsigned_64'Image (T) & " "
             & Boolean'Image (EVC_Sessions.SM_Consist_Awaited) & " "
             & Boolean'Image (LX_Stored)
             & Natural'Image (EVC_Track_Description.TSR_Count));
      --  the table's information is a packet (4.8.1.2, Figure 3): the
      --  adhesion factor of the same message taken, the level crossing
      --  rejected; the RBC transition order by radio rejected
      Give_Radio_Message (1, Pair (Order => False));
      Stand_X (300);
      Give_Radio_Message (1, Pair (Order => True));
      Stand_X (300);
      Check (EVC_Stored_Information.Current.Adhesion.Count = 1
             and then not LX_Stored
             and then not EVC_Sessions.RBC_Order_Stored,
             "SM consist: per packet, the adhesion factor taken, the level "
             & "crossing of its message and the RBC transition order "
             & "rejected (4.8.3 [17]):"
             & Natural'Image (EVC_Stored_Information.Current.Adhesion.Count)
             & " " & Boolean'Image (LX_Stored) & " "
             & Boolean'Image (EVC_Sessions.RBC_Order_Stored));
      Give_Radio_Message (1, Consist_Ack (T));
      Stand_X (300);
      Give_Radio_Message (1, General (With_LX => True));
      Stand_X (300);
      Give_Radio_Message (1, General (With_LX => False));
      Stand_X (300);
      Check (not EVC_Sessions.SM_Consist_Awaited and then LX_Stored
             and then EVC_Track_Description.TSR_Count = 1,
             "SM consist: after the acknowledgement the level crossing and "
             & "the TSR taken (4.8.3 [17]): "
             & Boolean'Image (EVC_Sessions.SM_Consist_Awaited) & " "
             & Boolean'Image (LX_Stored)
             & Natural'Image (EVC_Track_Description.TSR_Count));
   end Scenario_SM_Consist_Rejects;

   procedure Scenario_SM_Older_RBC is
      T      : Unsigned_64;
      Failed : Natural;
      V      : ETCS_Message.Value_Array := (others => 0);
      --  over the cycles of Max_Ms: a 159 on session 2, a 156 on it in
      --  the cycle of the 159, a 133 on it
      Saw_159, Same_Cycle_156, Saw_133 : Boolean;

      procedure Watch_Session_2 (Max_Ms : Natural) is
         Has_159, Has_156 : Boolean;
      begin
         Saw_159 := False;
         Same_Cycle_156 := False;
         Saw_133 := False;
         for C in 1 .. Max_Ms / 100 loop
            Stand_X (100);
            Has_159 := False;
            Has_156 := False;
            for N in 1 .. Radio_Outputs loop
               if not Radio_Output (N).Request
                 and then Radio_Output (N).Session = 2
               then
                  Has_159 := Has_159 or else Radio_Output (N).Kind = 159;
                  Has_156 := Has_156 or else Radio_Output (N).Kind = 156;
                  Saw_133 := Saw_133 or else Radio_Output (N).Kind = 133;
               end if;
            end loop;
            if Has_159 then
               Saw_159 := True;
               Same_Cycle_156 := Has_156;
            end if;
         end loop;
      end Watch_Session_2;

      --  In SM, the session 2 with the Accepting RBC of version Ver
      --  established by its message 32
      procedure SM_Then_Session_2 (Ver : Unsigned_64) is
      begin
         Start_L2_SM;
         Select_SM;
         T := Wait_For (MCat.Train_M131, 1_000);
         Give_Radio_Message (1, SM_Authorisation (T));
         Stand_X (300);
         Check (EVC_Core.Mode = M_SM, "SM older RBC: SM entered");
         EVC_Radio.Set_Peer (2, (NID_C => 123, NID_RBC => 2), 0);
         EVC_Radio.Set_State (2, EVC_Radio.Initiating);
         EVC_Radio.Set_Roles (1, 2);
         V (3) := Now_Stamp;
         V (7) := Ver;
         Give_Radio_Message (2, Message_Of (MCat.Track_M32, V));
         Watch_Session_2 (1_000);
      end SM_Then_Session_2;

      use type EVC_Radio.Session_State_T;
   begin
      Start_L2_SM;
      EVC_Radio.Set_Version (1, 16#21#);
      Stand_X (300);
      Failed := SS_Seen (Natural (EVC_DMI_Port.SS_SM_Request_Failed));
      Select_SM;
      Check (Wait_For (MCat.Train_M131, 2_000) = 0
             and then not EVC_Sessions.SM_Waiting
             and then SS_Seen (Natural (EVC_DMI_Port.SS_SM_Request_Failed))
                      = Failed,
             "SM older RBC: an RBC of 2.1 supervising, Supervised Manoeuvre "
             & "does not apply: 'Initiate SM' sends no 131 and shows no 'SM "
             & "request failed' (6.6.4.3.1, 6.6.2.3.7)");

      SM_Then_Session_2 (16#20#);
      Check (Saw_159 and then Same_Cycle_156 and then not Saw_133
             and then EVC_Radio.Info (2).State /= EVC_Radio.Established,
             "SM older RBC: in SM the session with an RBC of 2.0: the 159 "
             & "sent, the session terminated in the same cycle (6.6.5.3.4, "
             & "6.6.3.4.1.3), no 133 to it (6.6.3.4.1.6); "
             & Boolean'Image (Saw_159) & Boolean'Image (Same_Cycle_156)
             & Boolean'Image (Saw_133));

      SM_Then_Session_2 (16#30#);
      Check (Saw_159 and then not Same_Cycle_156
             and then EVC_Radio.Info (2).State = EVC_Radio.Established,
             "SM older RBC: in SM the session with an RBC of 3.0 kept after "
             & "its 159");
   end Scenario_SM_Older_RBC;

   procedure Scenario_SM_Engine_Front is
      T      : Unsigned_64;
      Before : ETCS_Train_Packets.P0.Packet_T;
      After  : ETCS_Train_Packets.P0.Packet_T;
      F      : Dist_T;
      function Image return String is
        (" X" & Natural'Image (Natural (EVC_System_Version.Operated))
         & " front" & Dist_T'Image (EVC_Position.Estimated_Front - F)
         & " D_LRBG" & Natural'Image (Natural (Before.D_LRBG))
         & Natural'Image (Natural (After.D_LRBG))
         & " length" & Length_T'Image (EVC_Position.Length_Of_Train)
         & " gamma" & Length_T'Image (EVC_Position.Gamma_Over)
         & Length_T'Image (EVC_Position.Gamma_Under)
         & " integrity" & Natural'Image (EVC_Sessions.Integrity_Status)
         & " mode " & Mode_T'Image (EVC_Core.Mode));
   begin
      for Older in Boolean loop
         Start_L2_SM;
         EVC_Radio.Set_Version (1, (if Older then 16#21# else 16#30#));
         EVC_Core.Set_Mode_For_Test (M_SB, L2);
         Stand_X (300);
         EVC_Train_Data.Invalidate;
         EVC_Core.Handle_Input (TIU, SCL_Frame (1, 0, 0, 0, 400, 398, 402));
         T := Wait_For (MCat.Train_M133, 1_000);
         if T /= 0 then
            Give_Radio_Message (1, Consist_Ack (T));
         end if;
         Stand_X (300);
         F := EVC_Position.Estimated_Front;
         Before := EVC_Position.Position_Report (EVC_Core.Mode, L2);
         --  30 m in front of the engine (29 .. 31), 400 m in rear
         EVC_Core.Handle_Input (TIU, SCL_Frame (1, 30, 29, 31, 400, 398, 402));
         T := Wait_For (MCat.Train_M133, 1_000);
         if T /= 0 then
            Give_Radio_Message (1, Consist_Ack (T));
         end if;
         Stand_X (300);
         After := EVC_Position.Position_Report (EVC_Core.Mode, L2);
         EVC_Core.Handle_Input (TIU, (14, 1));
         Stand_X (300);
         if Older then
            Check (EVC_Core.Mode = M_SB and then not EVC_Train_Data.Valid
                   and then EVC_System_Version.Operated = 2
                   and then not EVC_Position.Front_Shifted
                   and then EVC_Position.Estimated_Front = F
                   and then Natural (After.D_LRBG) = Natural (Before.D_LRBG)
                   and then EVC_Position.Length_Of_Train
                            = EVC_Config.Current.Train.Engine_Length,
                   "SM engine front: an RBC of 2.1, in SB without valid "
                   & "Train Data with the safe consist length the front end "
                   & "and the length the engine's, the position report "
                   & "unmoved (6.6.4.1.1, 6.6.2.1.2):" & Image);
            Check (EVC_Position.Gamma_Over = 0
                   and then EVC_Position.Gamma_Under = 0,
                   "SM engine front: an RBC of 2.1, no gamma term "
                   & "(6.6.2.1.2, decision on 3.6.4.1.5):" & Image);
            Check (EVC_Sessions.Integrity_Status = 0,
                   "SM engine front: an RBC of 2.1, the TIU's confirmation "
                   & "without valid Train Data gives no integrity "
                   & "information (6.6.4.2.1, 6.6.2.2.3):" & Image);
         else
            Check (EVC_Core.Mode = M_SB and then not EVC_Train_Data.Valid
                   and then EVC_System_Version.Operated = 3
                   and then EVC_Position.Front_Shifted
                   and then EVC_Position.Estimated_Front - F = 3_000
                   and then Natural (After.D_LRBG)
                            /= Natural (Before.D_LRBG)
                   and then Natural (EVC_Position.Length_Of_Train) = 43_100,
                   "SM engine front: an RBC of 3.0, the front end 30 m "
                   & "ahead by the consist, the length 29 m + 402 m "
                   & "(3.6.1.3.4, 4.4.7.1.6 b)):" & Image);
            Check (EVC_Position.Gamma_Over = 100
                   and then EVC_Position.Gamma_Under = 100,
                   "SM engine front: an RBC of 3.0, the gamma terms 1 m "
                   & "(3.6.4.1.5):" & Image);
            Check (EVC_Sessions.Integrity_Status = 1,
                   "SM engine front: an RBC of 3.0, the TIU's confirmation "
                   & "with the safe consist length (Table 2c [3]):" & Image);
         end if;
      end loop;
   end Scenario_SM_Engine_Front;

   procedure Scenario_SM_Speed is
      use type EVC_SDM.Status_T;
      use type EVC_SDM.Monitoring_T;
      T : Unsigned_64;
      function S return EVC_SDM.Result_T is (EVC_Core.Supervision);
      function State return String is
        (" mode " & Mode_T'Image (EVC_Core.Mode)
         & " SM_Speed" & Natural'Image (EVC_Radio_Authority.SM_Speed)
         & " V_MRSP" & Integer'Image (Integer (S.V_MRSP))
         & " " & EVC_SDM.Monitoring_T'Image (S.Monitoring)
         & " " & EVC_SDM.Status_T'Image (S.Status)
         & " SB " & Boolean'Image (Cmd.SB)
         & " EB " & Boolean'Image (Cmd.EB));
      --  the train at Kmh for Ms
      procedure Drive (Kmh : Natural; Ms : Natural) is
      begin
         Speed_Cms := Unsigned_16 (Kmh * 1000 / 36);
         Run_X (Train_Cm + Integer_64 (Speed_Cms) * Integer_64 (Ms) / 1000,
                Integer_64 (Speed_Cms) / 10);
      end Drive;
   begin
      Start_L2_SM;
      Select_SM;
      T := Wait_For (MCat.Train_M131, 1_000);
      --  V_SM 40 km/h, the EOA 4 km ahead: ceiling speed monitoring
      Give_Radio_Message
        (1, SM_Authorisation (T, V_SM => 8, Length_M => 4_000));
      Stand_X (300);
      Check (EVC_Core.Mode = M_SM
             and then EVC_Radio_Authority.SM_Speed = 1_111
             and then Integer (S.V_MRSP) = 1_111,
             "SM speed: the ceiling of the MRSP in SM is V_SM of the "
             & "authorisation, 40 km/h (3.11.7.1.2, 4.5.2 Figure 1):"
             & State);
      Drive (30, 2_000);
      Check (S.Status = EVC_SDM.NoS and then not Cmd.SB and then not Cmd.EB,
             "SM speed: at 30 km/h under V_SM 40 km/h, Normal status "
             & "(3.13.10.3):" & State);
      Drive (42, 1_000);
      Check (S.Monitoring = EVC_SDM.CSM and then S.Status = EVC_SDM.OvS
             and then not Cmd.SB and then not Cmd.EB,
             "SM speed: at 42 km/h above V_SM 40 km/h, the overspeed status "
             & "of the ceiling speed monitoring (3.13.10.3.2):" & State);
      Drive (45, 1_000);
      Check (S.Status = EVC_SDM.WaS,
             "SM speed: at 45 km/h above 40 km/h + dV_warning (4 km/h, "
             & "3.13.9.2.6), the warning status:" & State);
      Drive (50, 1_000);
      Check (S.Status = EVC_SDM.IntS and then (Cmd.SB or else Cmd.EB),
             "SM speed: at 50 km/h above 40 km/h + dV_ebi (7.5 km/h, "
             & "3.13.9.2.3), the intervention status and the brake "
             & "command:" & State);
      Speed_Cms := 0;
      Stand_X (3_000);
      Select_SM;
      T := Wait_For (MCat.Train_M131, 1_000);
      --  V_SM 60 km/h, at standstill in SM (4.4.21.1.10)
      Give_Radio_Message
        (1, SM_Authorisation (T, V_SM => 12, Length_M => 4_000));
      Stand_X (100);
      Check (EVC_Core.Mode = M_SM
             and then EVC_Radio_Authority.SM_Speed = 1_666
             and then Integer (S.V_MRSP) = 1_666,
             "SM speed: a new authorisation in SM, its V_SM 60 km/h the "
             & "ceiling in the cycle it is taken (3.11.7.1.2, "
             & "4.4.21.1.10):" & State);
      Drive (50, 2_000);
      Check (S.Status = EVC_SDM.NoS and then not Cmd.SB and then not Cmd.EB,
             "SM speed: at 50 km/h under the new V_SM 60 km/h, Normal "
             & "status:" & State);
   end Scenario_SM_Speed;

   procedure Scenario_Override_SM is
      T : Unsigned_64;
      function S return EVC_SDM.Result_T is (EVC_Core.Supervision);
      function State return String is
        (" mode " & Mode_T'Image (EVC_Core.Mode)
         & " override " & Boolean'Image (EVC_Procedures.Override_Active)
         & " SM_Speed" & Natural'Image (EVC_Radio_Authority.SM_Speed)
         & " V_MRSP" & Integer'Image (Integer (S.V_MRSP)));
      --  the driver's request 6, Override (EVC_Driver_Requests)
      procedure Select_Override is
      begin
         Input (DMI, (16#40#, 3, 0, 0, 0, 6, 0, 0));
         Stand_X (200);
      end Select_Override;
      --  the train running number (5.8.2.1 c)
      procedure Enter_TRN is
      begin
         Input (DMI, (16#41#, 6, 0, 0, 0, 1, 4, 49, 50, 51, 52));
         Stand_X (100);
      end Enter_TRN;
   begin
      --  SR by the override (default V_NVSUPOVTRP 30 km/h, V_NVSTFF 40)
      Start_L2_SM;
      Enter_TRN;
      Select_Override;
      Stand_X (200);
      Check (EVC_Core.Mode = M_SR and then EVC_Procedures.Override_Active
             and then Integer (S.V_MRSP) = 833,
             "override SM: in SR the override speed 30 km/h under the SR "
             & "speed 40 km/h is the ceiling (3.11.10.1, 4.5.2 Figure 1):"
             & State);
      --  [81]: SM with V_SM 40 km/h, the override ended by its MA
      Select_SM;
      T := Wait_For (MCat.Train_M131, 1_000);
      Give_Radio_Message
        (1, SM_Authorisation (T, V_SM => 8, Length_M => 4_000));
      Stand_X (300);
      Check (EVC_Core.Mode = M_SM
             and then not EVC_Procedures.Override_Active
             and then Integer (S.V_MRSP) = 1_111,
             "override SM: SM entered by the MA of the SM authorisation, "
             & "an MA of the RBC in level 2 ([81]), ends the override "
             & "(5.8.4.1 f)); V_SM 40 km/h the ceiling:" & State);

      --  SR by the override again, then the desk closed: SB ([28]) with
      --  the override still active (no end condition of 5.8.4.1 met)
      Start_L2_SM;
      Enter_TRN;
      Select_Override;
      Stand_X (200);
      --  the TIU input Cab_A_Active (EVC_Ports) off
      Input (TIU, (Byte (TIU_Signal_T'Pos (Cab_A_Active) + 1), 0));
      Stand_X (200);
      Check (EVC_Core.Mode = M_SB and then EVC_Procedures.Override_Active,
             "override SB: SB by the desk closed, the override still "
             & "active:" & State);
      Check (EVC_Core.Mode = M_SB
             and then EVC_Stored_Information.Current.Mode_Speed
                      = EVC_Supervision_Input.No_Speed_Limit,
             "override SB: in SB the override speed is no element of the "
             & "mode speed (4.5.2 Figure 1, 4.5.2.1):" & State
             & " mode speed" & Integer'Image (Integer
                 (EVC_Stored_Information.Current.Mode_Speed)));

      --  SH: V_NVSHUNT 30 km/h, the override speed 30 km/h
      Start_X;
      EVC_Core.Set_Mode_For_Test (M_SH, L1);
      Stand_X (200);
      Select_Override;
      Check (EVC_Core.Mode = M_SH and then EVC_Procedures.Override_Active
             and then Integer (S.V_MRSP) = 833,
             "override SM: in SH the override speed is the ceiling "
             & "(3.11.10.1, 4.5.2 Figure 1):" & State);

   end Scenario_Override_SM;

   procedure Scenario_SM_Request_Mode_Change is
      T : Unsigned_64;
   begin
      Start_L2_SM;
      --  the train running number (5.8.2.1 c))
      Input (DMI, (16#41#, 6, 0, 0, 0, 1, 4, 49, 50, 51, 52));
      Stand_X (100);
      Select_SM;
      T := Wait_For (MCat.Train_M131, 1_000);
      Check (T /= 0 and then EVC_Sessions.SM_Waiting
             and then EVC_Core.Mode = M_FS,
             "SM request, mode change: 131 sent in FS, the reply awaited "
             & "(5.21.2.2 A045, S050)");
      --  the driver's Override at standstill: FS to SR (5.8.2.1)
      Input (DMI, (16#40#, 3, 0, 0, 0, 6, 0, 0));
      Stand_X (400);
      Check (EVC_Core.Mode = M_SR and then EVC_Sessions.SM_Waiting,
             "SM request, mode change FS to SR: the reply still awaited "
             & "(5.21.2.2 S050 left by E115, E215 only; 5.21.4.1), mode "
             & Mode_T'Image (EVC_Core.Mode));
      Give_Radio_Message (1, SM_Authorisation (T));
      Stand_X (300);
      Check (not EVC_Sessions.SM_Waiting and then EVC_Sessions.SM_Answer = 1
             and then EVC_Core.Mode = M_SM,
             "SM request, mode change FS to SR: message 4 answering it "
             & "accepted in SR (4.8.4 'SM Authorisation', SR: A [14]; "
             & "5.21.2.2 E115, A050), mode " & Mode_T'Image (EVC_Core.Mode));
   end Scenario_SM_Request_Mode_Change;

end EVC_Test_Manoeuvre;
