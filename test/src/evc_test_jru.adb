--  ETCS on-board (EVC)

with EVC_Bytes;
with EVC_Core;
with EVC_JRU_Records;
with EVC_Modes;         use EVC_Modes;
with EVC_Supervision_Input;
with EVC_Track_Conditions;
with EVC_Train_Data;
with EVC_JRU_Messages;  use EVC_JRU_Messages;
with EVC_Outbox;
with EVC_Ports;         use EVC_Ports;
with EVC_Test_Support;  use EVC_Test_Support;
with EVC_Test_Modes;
with EVC_DMI_Port;
with Interfaces;        use Interfaces;

package body EVC_Test_JRU is

   use type EVC_Bytes.Byte_Array;

   Buf : Byte_Array (1 .. Max_Length);

   --  2026-10-16 12:34:56 UTC in seconds since 2000-01-01
   Reference : constant Unsigned_32 := 845_469_296;

   --  A message NID with header H and the complementary variables F in
   --  Buf (1 .. Last)
   procedure Build (NID : Byte; H : Header_T; F : Fields_T;
                    Last : out Natural)
   is
      Pos : Natural := 0;
   begin
      Buf := (others => 0);
      Put_Header (Buf, Pos, NID, H);
      for I in F'Range loop
         if F (I).Bits > 0 then
            Put_Bits (Buf, Pos, F (I).Value, F (I).Bits);
         end if;
      end loop;
      Last := (Pos + 7) / 8;
      Put_Length (Buf, Last);
   end Build;

   function Same (A, B : Reference_T) return Boolean is
     (A.Q_Scale = B.Q_Scale and then A.NID = B.NID and then A.D = B.D
      and then A.Q_Dir = B.Q_Dir and then A.Q_D = B.Q_D
      and then A.Over = B.Over and then A.Under = B.Under);

   --  SUBSET-027 4.2.2, 4.2.3: the header read back field by field, with
   --  and without the LRBG part; 4.2.4: every message of an event of
   --  EVC_Ports gives the event back (EVC_JRU_Messages.View)
   procedure Scenario_JRU_Format is
      H, G : Header_T;
      Last : Natural;
      NID  : Byte;
      F    : Fields_T;
      type Case_T is record
         Event, B2, B3, B4 : Byte;
         NID               : Byte;
         Bits              : Natural;   -- of the complementary part
      end record;
      --  4.2.4.50: M_TRAIN_INTEGRITY_INFO 0 confirmed and 2 unknown
      Cases : constant array (1 .. 17) of Case_T :=
        ((50, 0, 0, 0, 50, 2), (50, 2, 0, 0, 50, 2),
         (11, 37, 0, 0, 11, 8), (30, 1, 0, 0, 30, 1), (31, 0, 0, 0, 31, 1),
         (39, 2, 0, 0, 39, 2), (51, 1, 0, 0, 51, 1), (132, 1, 0, 0, 32, 1),
         (38, 1, 1, 0, 38, 3), (38, 1, 0, 0, 38, 2),
         (48, 16#26#, 16#20#, 16#1F#, 48, 24),
         (23, 1, 1, 0, 255, 32), (40, 1, 3, 0, 255, 32),
         (9, 1, 0, 0, 15, 2), (7, 1, 0, 0, 52, 8), (7, 2, 0, 0, 52, 8),
         (7, 0, 0, 0, 255, 32));
      V    : View_T;
   begin
      Set_Time (H, Reference, 100);
      Check (H.Year = 26 and then H.Month = 10 and then H.Day = 16
             and then H.Hour = 12 and then H.Minutes = 34
             and then H.Seconds = 56 and then H.TTS = 2,
             "SUBSET-027 4.2.3.3, 4.2.3.4: DATE and TIME in UTC "
             & "(2026-10-16 12:34:56.10)");
      Set_Time (G, 0, 86_399_950);
      Check (G.Year = 0 and then G.Month = 1 and then G.Day = 1
             and then G.Hour = 23 and then G.Minutes = 59
             and then G.Seconds = 59 and then G.TTS = 19,
             "4.2.3.4: the last 50 ms of 2000-01-01");
      H.Q_LRBG := 2;
      H.SOLR := (Q_Scale => 1, NID => 123 * 2**14 + 7, D => 250,
                 Q_Dir => 1, Q_D => 0, Over => 5, Under => 6);
      H.LRBG := (Q_Scale => 2, NID => 123 * 2**14 + 8, D => 32,
                 Q_Dir => 0, Q_D => 1, Over => 1, Under => 2);
      H.V_Train := 87;
      H.Driver_Id := (others => 0);
      H.Driver_Id (1 .. 4) := (65, 66, 67, 49);
      H.NID_Engine := 16#ABCDEF#;
      H.M_Version := 16#21#;
      H.M_Level := 3;
      H.M_Mode := 0;
      Build (NID_General, H, No_Fields, Last);
      Get_Header (Buf (1 .. Last), G);
      Check (Is_Message (Buf (1 .. Last)) and then Last = 49
             and then Header_Bits (H) = Max_Header_Bits
             and then Body_Bit (Buf (1 .. Last)) = Max_Header_Bits,
             "4.2.2.2: the header with an LRBG other than the SOLR, 386 "
             & "bits in 49 bytes, L_MESSAGE");
      Check (G.Year = 26 and then G.TTS = 2 and then G.Q_LRBG = 2
             and then Same (G.SOLR, H.SOLR) and then Same (G.LRBG, H.LRBG)
             and then G.V_Train = 87 and then G.Driver_Id = H.Driver_Id
             and then G.NID_Engine = 16#ABCDEF# and then G.M_Version = 16#21#
             and then G.M_Level = 3 and then G.M_Mode = 0,
             "4.2.3.3 to 4.2.3.11: the header read back");
      H.Q_LRBG := 1;
      Build (NID_General, H, No_Fields, Last);
      Get_Header (Buf (1 .. Last), G);
      Check (Is_Message (Buf (1 .. Last)) and then Last = 39
             and then G.Q_LRBG = 1 and then Same (G.SOLR, H.SOLR)
             and then G.NID_Engine = 16#ABCDEF# and then G.M_Mode = 0
             and then View (Buf (1 .. Last)).Event = 0,
             "4.2.3.5: the header without the LRBG part (Q_LRBG 1), 311 "
             & "bits in 39 bytes; the general message records no event");
      Check (not Is_Message (Buf (1 .. Last - 1)),
             "4.2.3.2: a payload shorter than L_MESSAGE is no message");
      for C of Cases loop
         Event_Message (C.Event, C.B2, C.B3, C.B4, NID, F);
         Build (NID, H, F, Last);
         V := View (Buf (1 .. Last));
         Check (NID = C.NID and then Is_Message (Buf (1 .. Last))
                and then Last = (Min_Header_Bits + C.Bits + 7) / 8
                and then V.Event = C.Event and then V.B2 = C.B2
                and then V.B3 = C.B3 and then V.B4 = C.B4,
                "4.2.4: the message" & C.NID'Image & " of the event"
                & C.Event'Image & " read back");
      end loop;
      --  4.2.4.12: an unexpected group (event 5) of NID_C 123, NID_BG 7
      Paired_Message (5, 16#07#, 16#C0#, 16#1E#, NID, F);
      Build (NID, H, F, Last);
      Check (NID = NID_BG_Error
             and then Get_Bits (Buf (1 .. Last), Min_Header_Bits, 10) = 123
             and then Get_Bits (Buf (1 .. Last), Min_Header_Bits + 10, 14)
                      = 7
             and then Get_Bits (Buf (1 .. Last), Min_Header_Bits + 24, 8) = 0
             and then View (Buf (1 .. Last)).Event = 0,
             "4.2.4.12: NID_C, NID_ERRORBG and M_ERROR 0 (linking "
             & "consistency) before the proprietary message of the event");
      Paired_Message (10, 7, 0, 0, NID, F);
      Check (NID = 0, "4.2.4.255: no paired message for a new LRBG");
   end Scenario_JRU_Format;

   --  SUBSET-027 4.2.4.10: a message to the RBC put on the RTM port is
   --  recorded as the message 10 with the RBC of its session and the
   --  message as sent (EVC_Outbox.Put_JRU_Sent)
   procedure Scenario_JRU_To_RBC is
      Msg  : constant Byte_Array := (129, 0, 9, 1, 2, 3, 4, 5, 6);
      Out_B : Byte_Array (1 .. 2048);
      Last : Natural;
      H    : Header_T;
      B    : Natural;
      P    : Natural := 0;
   begin
      EVC_Outbox.Clear;
      EVC_Outbox.Put (TIU, (1, 0, 0));
      EVC_Outbox.Put (RTM, Byte_Array'(RTM_Tag_Message, 2) & Msg);
      EVC_Outbox.Put_JRU_Sent (3 + 3, 500, (1 => 0, 2 => 123 * 2**14 + 45));
      EVC_Outbox.Flush_JRU (H, False, 0);
      EVC_Outbox.Take (Out_B, Last);
      --  the records: TIU, RTM, then the JRU message
      P := 3 + 3 + 3 + 2 + Msg'Length + 3;
      Check (Last = P + 39 + (24 + 8 * Msg'Length + 7) / 8
             and then Out_B (P - 2) = Port_T'Pos (JRU)
             and then Out_B (P + 1) = NID_To_RBC,
             "4.2.4.10: the message to the RBC recorded once, after it");
      if Last > P then
         B := Body_Bit (Out_B (P + 1 .. Last));
         Check (Get_Bits (Out_B (P + 1 .. Last), B, 10) = 123
                and then Get_Bits (Out_B (P + 1 .. Last), B + 10, 14) = 45
                and then Get_Bits (Out_B (P + 1 .. Last), B + 24, 8) = 129
                and then Get_Bits (Out_B (P + 1 .. Last), B + 24 + 64, 8)
                         = 6
                and then View (Out_B (P + 1 .. Last)).Event = 0,
                "4.2.4.10: NID_C and NID_RBC of the session, the message "
                & "as sent");
      end if;
      EVC_Outbox.Clear;
   end Scenario_JRU_To_RBC;

   --  SUBSET-027 4.2.4.2: the Train Data of a lambda and of a gamma train
   --  read back (EVC_JRU_Records.Train_Data_Body): one configuration is
   --  N_BRAKE_CONF 0 (the range 1 to 16 in 4 bits), the correction
   --  factors of a gamma section the 1.00 the braking applies
   procedure Scenario_JRU_Train_Data is
      use EVC_Supervision_Input;
      D    : Train_Data_T;
      C    : EVC_Train_Data.Categories_T;
      B    : EVC_JRU_Records.Body_T;
      Bits : Natural;
      function G (At_Bit : Natural; W : Width_T) return Natural is
        (Natural (Get_Bits (B, At_Bit, W)));
   begin
      D.Model := Lambda;
      D.Brake_Percentage := 120;
      EVC_JRU_Records.Train_Data_Body (D, C, B, Bits);
      Check (G (57, 1) = 0 and then G (58, 8) = 120 and then G (66, 4) = 0,
             "SUBSET-027 4.2.4.2: a lambda train, its brake percentage, "
             & "N_BRAKE_CONF 0 for one configuration");
      D.Model := Gamma;
      D.A_Brake_Emergency.Count := 1;
      D.A_Brake_Emergency.Steps (1).Decel := 900;
      EVC_JRU_Records.Train_Data_Body (D, C, B, Bits);
      Check (G (57, 1) = 1 and then G (58, 4) = 0 and then G (90, 3) = 1
             and then G (103, 8) = 90
             and then (for all K in 0 .. 10 => G (111 + 5 * K, 5) = 20),
             "SUBSET-027 4.2.4.2: a gamma train, N_BRAKE_CONF 0, one "
             & "section, M_KDRY_RST and M_KWET_RST 1.00");

      --  4.2.4.54: OVERALL CONSIST LENGTH at every safe consist length
      --  input of the train interface (SUBSET-034 2.6.2), a repeated one
      --  too; the six lengths only when available
      EVC_Core.Initialise;
      EVC_Core.Tick (100);
      declare
         Frame : Byte_Array (1 .. TIU_SCL_Length) := (others => 0);
         L     : constant array (0 .. 5) of Natural :=
           (300, 295, 305, 120, 118, 122);
      begin
         Frame (1) := 15;
         Frame (2) := 1;
         for K in L'Range loop
            Frame (3 + 2 * K) := Byte (L (K) mod 256);
            Frame (4 + 2 * K) := Byte (L (K) / 256);
         end loop;
         for Repeat in 1 .. 2 loop
            EVC_Core.Handle_Input (TIU, Frame);
            Reset_Capture;
            EVC_Core.Tick (100);
            Take;
            Check (JRU_Field (154, 0, 1) = 1
                   and then (for all K in L'Range =>
                               JRU_Field (154, 1 + 12 * K, 12) = L (K)),
                   "4.2.4.54: Q_OVCONSISTLENGTH 1 and the six lengths of "
                   & "the input, input" & Repeat'Image);
         end loop;
         Frame (2) := 0;
         EVC_Core.Handle_Input (TIU, Frame);
         Reset_Capture;
         EVC_Core.Tick (100);
         Take;
         Check (JRU_Field (154, 0, 1) = 0 and then JRU_Field (154, 1, 12) = 0,
                "4.2.4.54: Q_OVCONSISTLENGTH 0 alone when not available");
         Reset_Capture;
         EVC_Core.Tick (100);
         Take;
         Check (JRU_Field (154, 0, 1) = Natural'Last,
                "4.2.4.54: no message 54 without an input");
      end;
   end Scenario_JRU_Train_Data;

   --  SUBSET-027 4.2.4.45: the list of the track conditions for the
   --  external functions, read back (EVC_JRU_Records.Track_Conditions_Body)
   procedure Scenario_JRU_Track_Conditions is
      use EVC_Track_Conditions;
      Info : External_T;
      B    : EVC_JRU_Records.Body_T;
      Bits : Natural;
      function G (At_Bit : Natural; W : Width_T) return Natural is
        (Natural (Get_Bits (B, At_Bit, W)));
   begin
      Info.Count := 2;
      Info.List (1) := (Kind => Ext_Pantograph, Id => 1, Has_Start => True,
                        To_Start => 50_000, Has_End => True,
                        To_End => 70_000, Value => 0, Phase => 0);
      Info.List (2) := (Kind => Ext_Platform, Id => 193, Has_Start => False,
                        To_Start => 0, Has_End => True, To_End => 12_000,
                        Value => 3 * 4 + 1, Phase => 1);
      EVC_JRU_Records.Track_Conditions_Body (Info, B, Bits);
      Check (Bits = 7 + 36 + 42
             and then G (0, 2) = 1 and then G (2, 5) = 2
             and then G (7, 4) = 0 and then G (11, 16) = 700
             and then G (27, 16) = 500
             and then G (43, 4) = 9 and then G (47, 16) = 120
             and then G (63, 4) = 3 and then G (67, 2) = 1
             and then G (69, 16) = 32_768,
             "4.2.4.45: Q_SCALE 1 m, two conditions: a powerless section "
             & "(D_MINSFE_TO_END 700 m, D_MAXSFE_TO_START 500 m), a station "
             & "platform passed (its end at 120 m, M_PLATFORM 3, "
             & "Q_PLATFORM 1, the start not relevant)");
   end Scenario_JRU_Track_Conditions;

   --  SUBSET-027 4.3.1.1: at the start-up the information from the cold
   --  movement detector (4.2.4.15) and the brake and traction interface
   --  configuration (4.2.4.47) once, the general message with the mode
   --  change; then, without a change, the general message every 5 s
   procedure Scenario_JRU_General is
      N1, N15, N47, At_47 : Natural := 0;
      Times : array (1 .. 4) of Natural := (others => 0);
      procedure Count (Now : Natural) is
      begin
         for I in 1 .. Rec_Count loop
            if Recs (I).Port = JRU then
               case JRU_NID (I) is
                  when NID_General =>
                     N1 := N1 + 1;
                     if N1 <= Times'Last then
                        Times (N1) := Now;
                     end if;
                  when NID_Cold_Movement => N15 := N15 + 1;
                  when NID_Brake_Config =>
                     N47 := N47 + 1;
                     At_47 := I;
                  when others => null;
               end case;
            end if;
         end loop;
      end Count;
      P : Natural;
   begin
      EVC_Core.Initialise;
      Reset_Capture;
      EVC_Core.Tick (100);
      Take;
      Count (100);
      Check (N15 = 1 and then N47 = 1 and then N1 = 1,
             "4.3.1.1: at the start-up the messages 15 and 47 once, the "
             & "general message with the mode change");
      if At_47 /= 0 then
         P := Body_Bit (Out_Buf (Recs (At_47).First .. Recs (At_47).Last));
         Check (Get_Bits (Out_Buf (Recs (At_47).First .. Recs (At_47).Last),
                          P, 12) = 2#1_1_11_11_01_10_0_1#,
                "4.2.4.47: the service brake interface with its feedback, "
                & "regenerative, eddy current brakes for both models, the "
                & "magnetic shoe brake, the ep brake, the traction cut-off "
                & "(the default configuration)");
      end if;
      for T in 2 .. 120 loop
         EVC_Core.Tick (100);
         Take;
         Count (T * 100);
      end loop;
      Check (N1 = 3 and then Times (2) = 5_100 and then Times (3) = 10_100
             and then N15 = 1 and then N47 = 1,
             "4.3.1.1: the general message every 5 s at standstill in SB, "
             & "got" & N1'Image & " at" & Times (2)'Image & Times (3)'Image);
   end Scenario_JRU_General;

   --  The JRU record I as a message
   function Payload (I : Positive) return Byte_Array is
     (Out_Buf (Recs (I).First .. Recs (I).Last));

   --  SUBSET-027 4.1.1.2, 4.2.3: the header the on-board captures at the
   --  power-up (UTC from EVC_Core.Set_UTC, SB, standstill, the driver
   --  unknown)
   procedure Scenario_JRU_On_Board is
      H     : Header_T;
      Found : Natural := 0;
      Before : Natural;
   begin
      EVC_Core.Initialise;
      Reset_Capture;
      EVC_Core.Set_UTC (Reference);
      EVC_Core.Tick (100);
      Take;
      for I in 1 .. Rec_Count loop
         if Recs (I).Port = JRU and then JRU_NID (I) = NID_General then
            Found := I;
         end if;
      end loop;
      Check (Found /= 0, "4.3.1.1: the general message at the mode change");
      if Found /= 0 then
         Get_Header (Payload (Found), H);
         Check (H.Year = 26 and then H.Month = 10 and then H.Day = 16
                and then H.Hour = 12 and then H.Minutes = 34
                and then H.Seconds = 56 and then H.TTS = 2,
                "4.1.1.2 a), 4.2.3.3, 4.2.3.4: the time of the event, UTC");
         Check (H.M_Mode = 6 and then H.M_Level = 0
                and then H.V_Train = 1023
                and then H.Driver_Id = (1 .. 16 => Character'Pos ('?'))
                and then H.Q_LRBG = 0 and then H.SOLR.NID = 16_777_215,
                "4.2.3.5 to 4.2.3.11: SB in level 0 at standstill, the "
                & "driver ID and the LRBG unknown");
      end if;
      --  4.2.4.50: the TIU's train integrity at its first reception and
      --  at each change (1 confirmed -> 0, 2 lost -> 1)
      for Value in Byte range 1 .. 2 loop
         for Repeat in 1 .. 2 loop
            EVC_Core.Handle_Input (TIU, (14, Value));
            Reset_Capture;
            EVC_Core.Tick (100);
            Take;
            Found := 0;
            for I in 1 .. Rec_Count loop
               if Recs (I).Port = JRU and then JRU_NID (I) = NID_Integrity
               then
                  Check (View (Payload (I)).B2 = Value - 1,
                         "4.2.4.50: M_TRAIN_INTEGRITY_INFO of the input"
                         & Value'Image);
                  Found := Found + 1;
               end if;
            end loop;
            Check (Found = (if Repeat = 1 then 1 else 0),
                   "4.2.4.50: message 50 once at the TIU's integrity"
                   & Value'Image & ", not again while it holds");
         end loop;
      end loop;
      Check (EVC_Outbox.JRU_Lost = 0, "4.1.1.4: no message lost");
      --  4.2.4.23, 4.3.1.1: SYSTEM_STATUS_MESSAGE, bit N for 2 ** (N - 1),
      --  at each appearance and disappearance of a system status message
      Check (EVC_JRU_Records.SS_Bit (1) = 1
             and then EVC_JRU_Records.SS_Bit (2) = 1
             and then EVC_JRU_Records.SS_Bit (9) = 6
             and then EVC_JRU_Records.SS_Bit (8) = 30
             and then EVC_JRU_Records.SS_Bit (36) = 27
             and then EVC_JRU_Records.SS_Bit (13) = 0,
             "4.2.4.23: the bits of the DMI's catalogue entries");
      EVC_Test_Modes.Start_E4;
      Before := JRU_Seen (123);
      Run_X (Train_Cm + 5_000, 100);
      Check (JRU_Seen (123) > Before
             and then JRU_Last (123, 2) = 2 ** 5,
             "4.2.4.23: message 23 with bit 6 'Runaway movement' at the "
             & "movement in SB" & JRU_Seen (123)'Image
             & JRU_Last (123, 2)'Image);
      --  an end the DMI owns, reported by MSG_STATUS_ENDED: a frame of
      --  another length is ignored, the frame of entry 9 clears bit 6
      Before := JRU_Seen (123);
      EVC_Core.Handle_Input (DMI, (16#42#, 2, 0, 0, 0, 9, 0));
      EVC_Core.Tick (100);
      Take;
      Collect;
      Check (JRU_Seen (123) = Before,
             "4.2.4.23: a malformed report of the DMI changes nothing");
      EVC_Core.Handle_Input (DMI, (16#42#, 1, 0, 0, 0, 9));
      EVC_Core.Tick (100);
      Take;
      Collect;
      Check (JRU_Seen (123) = Before + 1
             and then JRU_Last (123, 2) = 0,
             "4.2.4.23: message 23 without bit 6 at the DMI's end of "
             & "Runaway movement" & JRU_Seen (123)'Image
             & JRU_Last (123, 2)'Image);
      declare
         Changed : Boolean := False;
      begin
         EVC_JRU_Records.Reset;
         EVC_JRU_Records.System_Status (35, 0, Changed);
         Check (Changed and then EVC_JRU_Records.Status_Shown = 2 ** 25,
                "4.2.4.23: bit 26 at the start of NL no longer permitted");
         Changed := False;
         EVC_JRU_Records.System_Status (35, 0, Changed);
         Check (not Changed, "4.2.4.23: no change, no message");
         EVC_JRU_Records.System_Status_Acknowledged (35, Changed);
         Check (Changed and then EVC_JRU_Records.Status_Shown = 0,
                "4.2.4.23: cleared by the driver's acknowledgement");
      end;
   end Scenario_JRU_On_Board;

   --  SUBSET-027 4.2.4.41: the type of train data entry of the train
   --  interface (SUBSET-034 2.6.1.1, TIU signal 16) recorded as message
   --  41 at its first reception and at each change, M_TRAIN_DATA_ENTRY
   --  0 fixed, 1 flexible, 2 switchable; a value of 3 refused
   procedure Scenario_JRU_Entry_Type is
      --  the messages 41 of one cycle after the input (none when
      --  Value is 255), the value of the last
      procedure Cycle (Value : Byte; Count : out Natural; Last : out Byte)
      is
      begin
         if Value /= 255 then
            EVC_Core.Handle_Input (TIU, (16, Value));
         end if;
         Reset_Capture;
         EVC_Core.Tick (100);
         Take;
         Count := 0;
         Last := 255;
         for I in 1 .. Rec_Count loop
            if Recs (I).Port = JRU and then JRU_NID (I) = NID_Entry_Type
            then
               Count := Count + 1;
               Last := View (Payload (I)).B2;
               Check (View (Payload (I)).Event = 141,
                      "4.2.4.41: the view's event of message 41");
            end if;
         end loop;
      end Cycle;
      Count : Natural;
      Last  : Byte;
   begin
      EVC_Core.Initialise;
      EVC_Core.Set_UTC (Reference);
      Cycle (255, Count, Last);
      Check (Count = 0, "4.2.4.41: no message 41 before the first input");
      Cycle (1, Count, Last);
      Check (Count = 1 and then Last = 1,
             "4.2.4.41: message 41 at the first input, 1 flexible");
      Cycle (1, Count, Last);
      Check (Count = 0, "4.2.4.41: no message 41 while the input holds");
      Cycle (0, Count, Last);
      Check (Count = 1 and then Last = 0,
             "4.2.4.41: message 41 at the change, 0 fixed");
      Cycle (3, Count, Last);
      Check (Count = 0, "4.2.4.41: a TIU value of 3 is refused");
      Cycle (2, Count, Last);
      Check (Count = 1 and then Last = 2,
             "4.2.4.41: message 41 at the change, 2 switchable");
      Check (EVC_Outbox.JRU_Lost = 0, "4.1.1.4: no message lost");
   end Scenario_JRU_Entry_Type;

   --  SUBSET-027 4.2.4.11 M_DRIVERACTIONS 51 to 55: the driver's radio
   --  network type (DMI Table 43b, MSG_DRIVER_DATA kind 6: 1 FRMCS, 2
   --  FRMCS+GSM-R, 3 GSM-R) and the choice of the mission with only one
   --  radio system (kind 7: 1 perform, 0 do not perform), one record 11
   --  each; a value outside them is not recorded
   procedure Scenario_JRU_Driver_Choices is
      type Entry_T is record
         Kind, Value, Code : Byte;
      end record;
      Entries : constant array (1 .. 5) of Entry_T :=
        ((6, 1, 51), (6, 2, 52), (6, 3, 53), (7, 1, 54), (7, 0, 55));
      Before : Natural;
   begin
      EVC_Test_Modes.Start_E4;
      for E of Entries loop
         Before := JRU_Actions (Natural (E.Code));
         Input (DMI, Frame (EVC_DMI_Port.MSG_DRIVER_DATA,
                            (E.Kind, E.Value)));
         Stand_X (200);
         Check (JRU_Actions (Natural (E.Code)) = Before + 1,
                "4.2.4.11: the entry of kind" & E.Kind'Image & " value"
                & E.Value'Image & " recorded as M_DRIVERACTIONS"
                & E.Code'Image);
      end loop;
      Before := JRU_Seen (11);
      Input (DMI, Frame (EVC_DMI_Port.MSG_DRIVER_DATA, (6, 4)));
      Input (DMI, Frame (EVC_DMI_Port.MSG_DRIVER_DATA, (7, 2)));
      Stand_X (200);
      Check (JRU_Seen (11) = Before,
             "4.2.4.11: a network type 4 or a choice 2 has no code");
   end Scenario_JRU_Driver_Choices;

   --  SUBSET-027 4.2.4.44: V_LSSMA at the start of the LSSMA's display, at
   --  every change of its value and at its end (1023 "None"); not again
   --  while it holds; at most 600 km/h, the variable's range
   procedure Scenario_JRU_LSSMA is
      type Seen_T is record
         V     : Natural := 0;
         Mode  : Mode_T := M_SB;
         At_Cm : Integer_64 := 0;
      end record;
      V       : Natural;
      Changed : Boolean;
      Count   : Natural := 0;
      Seen    : array (1 .. 3) of Seen_T;
   begin
      EVC_JRU_Records.Reset;
      EVC_JRU_Records.LSSMA (EVC_JRU_Records.V_LSSMA_None, V, Changed);
      Check (not Changed, "4.2.4.44: no message 44 while none is shown");
      EVC_JRU_Records.LSSMA (39, V, Changed);
      Check (Changed and then V = 39,
             "4.2.4.44: message 44 at the start of the display, 39 km/h");
      EVC_JRU_Records.LSSMA (39, V, Changed);
      Check (not Changed, "4.2.4.44: no message while the value holds");
      EVC_JRU_Records.LSSMA (700, V, Changed);
      Check (Changed and then V = 600,
             "4.2.4.44: a change recorded, at most 600 km/h");
      EVC_JRU_Records.LSSMA (EVC_JRU_Records.V_LSSMA_None, V, Changed);
      Check (Changed and then V = 1023,
             "4.2.4.44: V_LSSMA 1023 (None) at the end of the display");
      --  the message's view (EVC_JRU_Messages.View event 144)
      Build (NID_LSSMA, (others => <>),
             (1 => (Value => 39, Bits => 10), others => (Value => 0,
                                                         Bits  => 0)),
             V);
      Check (View (Buf (1 .. V)).Event = 144
             and then View (Buf (1 .. V)).B2 = 39 / 4,
             "4.2.4.44: message 44 viewed as event 144, V_LSSMA / 4");

      --  On EVC_Core (5.19, 4.4.19.1.4.7): the start of mission in level
      --  1, the group 1 at 50 m with an MA of 1500 m ending in an LOA at
      --  60 km/h, the SSP 100 km/h with 45 km/h from 300 m to 500 m and
      --  a Limited Supervision area at 80 km/h from 100 m to 900 m: the
      --  message 44 at the start of the display in LS (45 km/h), when
      --  the 45 km/h element is passed (the LOA's 60 km/h) and at its
      --  end, FS beyond the area (1023)
      EVC_Test_Modes.Mission (4);
      LS_Mission_Group (1, 50, MA_M => 1500, V_LOA_Kmh => 60,
                        Speeds => ((0, 100, False), (250, 45, False),
                                   (200, 100, False),
                                   (1500, End_Mark, False)),
                        LS_From_M => 50, LS_Length_M => 800,
                        V_LS_Kmh => 80);
      Speed_Cms := 1_000;
      while Train_Cm < 100_000 loop
         Step_Acknowledged (1_000);
         V := JRU_Field (144, 0, 10);
         if V /= Natural'Last then
            Count := Count + 1;
            if Count <= Seen'Last then
               Seen (Count) := (V, EVC_Core.Mode, Train_Cm);
            end if;
         end if;
      end loop;
      Check (Count = 3, "4.2.4.44: three messages 44 in the LS mission,"
             & Count'Image);
      Check (Seen (1).V = 45 and then Seen (1).Mode = M_LS,
             "4.2.4.44: at the start of the display in LS, 45 km/h:"
             & Seen (1).V'Image & " " & Seen (1).Mode'Image & " at"
             & Seen (1).At_Cm'Image & " cm");
      --  60 km/h is 1666 cm/s on-board, recorded to the nearest km/h
      Check (Seen (2).V = 60 and then Seen (2).Mode = M_LS,
             "4.2.4.44: at the change, the LOA's 60 km/h:"
             & Seen (2).V'Image & " " & Seen (2).Mode'Image & " at"
             & Seen (2).At_Cm'Image & " cm");
      Check (Seen (3).V = 1023 and then Seen (3).Mode = M_FS,
             "4.2.4.44: 1023 at the end of the display, FS:"
             & Seen (3).V'Image & " " & Seen (3).Mode'Image & " at"
             & Seen (3).At_Cm'Image & " cm");
   end Scenario_JRU_LSSMA;

   --  SUBSET-027 4.2.4.43: TRACTION CUT OFF COMMAND STATE at every change
   --  of the traction cut-off sent to the TIU (SUBSET-034 2.4.9; commanded
   --  at the warning of target speed monitoring, SUBSET-026 Tables 8, 9,
   --  revoked by Table 10), 1 when commanded, 0 when released, none before
   procedure Scenario_JRU_Commands is
      Cut_At, Released_At : Integer_64 := -1;
      Base : Natural;
   begin
      Base := JRU_Seen (143);
      EVC_Test_Modes.Mission (4);
      Check (JRU_Seen (143) = Base,
             "4.2.4.43: no message 43 before a traction cut-off command");
      --  FS from a group at 50 m with an MA of 400 m: its EOA a target
      Add_Group (Group (1, 50));
      Carry (Track_N, 0, SSP ((1 => (0, 100, True))));
      Carry (Track_N, 0, Grad ((1 => (0, 0))));
      Carry (Track_N, 1, MA_Of ((1 => 400)));
      Speed_Cms := 1_000;
      while Train_Cm < 46_000 and then Cut_At < 0 loop
         Step_X (1_000);
         if JRU_Seen (143) = Base + 1 then
            Cut_At := Train_Cm;
         end if;
      end loop;
      Check (Cut_At > 0 and then JRU_Last (143, 2) = 1,
             "4.2.4.43: M_TCO_COMMAND_STATE 1 (commanded) at the warning "
             & "before the EOA, at" & Cut_At'Image & " cm");
      Speed_Cms := 0;
      for Second in 1 .. 20 loop
         Stand_X (1_000);
         if Released_At < 0 and then JRU_Seen (143) = Base + 2 then
            Released_At := Integer_64 (Second);
         end if;
      end loop;
      Check (Released_At > 0 and then JRU_Last (143, 2) = 0
             and then JRU_Seen (143) = Base + 2,
             "4.2.4.43: M_TCO_COMMAND_STATE 0 (not commanded) once at the "
             & "revocation at standstill, after" & Released_At'Image & " s");
   end Scenario_JRU_Commands;

   --  SUBSET-027 4.2.4.27: a safety critical fault (EVC_Core.Enter_Failure)
   --  in SL, NL or PS, where SUBSET-026 4.6.2 has no transition to SF, is
   --  recorded as the message 27 (viewed as event 127); in FS the mode
   --  becomes SF (4.6.3 [13]) and no message 27 comes. In SL, NL and PS
   --  the fault shall not stop the train if possible (4.4.6.1.6,
   --  4.4.15.1.5, 4.4.20.1.10): it is memorised, the on-board runs on with
   --  its command record and no failure record (Scenario_Fault_Memorised
   --  of EVC_Test_Modes leaves the modes); in FS the record of the
   --  emergency brake for the failure is left (4.4.5.1.2)
   procedure Scenario_JRU_Failure is
      Modes : constant array (1 .. 4) of Mode_T := (M_SL, M_NL, M_PS, M_FS);
      Base  : Natural;
      --  the TIU records of the last take, all of them and those that are
      --  the emergency brake for the failure
      function TIU_Records return Natural is
         N : Natural := 0;
      begin
         for I in 1 .. Rec_Count loop
            if Recs (I).Port = TIU then
               N := N + 1;
            end if;
         end loop;
         return N;
      end TIU_Records;
      function EB_Records return Natural is
         N : Natural := 0;
      begin
         for I in 1 .. Rec_Count loop
            if Recs (I).Port = TIU
              and then Out_Buf (Recs (I).First .. Recs (I).Last)
                       = TIU_Output (TIU_EBC, TIU_Reason_Failure)
            then
               N := N + 1;
            end if;
         end loop;
         return N;
      end EB_Records;
   begin
      for M of Modes loop
         --  the input that keeps the mode (4.6.3 [3], [47], [23]: SL and PS
         --  with the desks closed)
         EVC_Test_Modes.Start_E4 (Cab => M in M_NL | M_FS);
         if M /= M_FS then
            Input (TIU, (EVC_Bytes.Byte (TIU_Signal_T'Pos
                                           (case M is
                                               when M_SL => Sleeping_Requested,
                                               when M_NL => Non_Leading_Permitted,
                                               when others =>
                                                 Passive_Shunting_Permitted)
                                         + 1), 1));
         end if;
         EVC_Core.Set_Mode_For_Test (M, L1);
         Base := JRU_Seen (127);
         EVC_Core.Enter_Failure;
         Check ((if M = M_FS then EVC_Core.Failed and then EVC_Core.Mode = M_SF
                 else not EVC_Core.Failed and then EVC_Core.Mode = M
                      and then EVC_Core.Fault_Memorised),
                (if M = M_FS then "4.4.5.1.1: the failure in FS"
                 else "4.4.6.1.6, 4.4.15.1.5, 4.4.20.1.10: the fault "
                      & "memorised in " & M'Image)
                & ", the mode " & EVC_Core.Mode'Image);
         Stand_X (100);
         Check (Parsed
                and then (if M = M_FS
                          then TIU_Records = 1 and then EB_Records = 1
                          else TIU_Records >= 1 and then EB_Records = 0),
                (if M = M_FS
                 then "4.4.5.1.2: the emergency brake record left in FS"
                 else "4.4.6.1.6, 4.4.15.1.5, 4.4.20.1.10: the command "
                      & "record of the running cycle in " & M'Image
                      & ", no failure record")
                & "," & TIU_Records'Image & " TIU records");
         Check (JRU_Seen (127) = Base + (if M = M_FS then 0 else 1),
                "4.2.4.27: " & (if M = M_FS then "no message 27 in FS"
                                else "message 27 recorded in " & M'Image));
         Base := JRU_Seen (127);
         Stand_X (500);
         Check (JRU_Seen (127) = Base,
                "4.2.4.27: no more message 27 after the fault in "
                & M'Image);
      end loop;
      EVC_Core.Initialise;
   end Scenario_JRU_Failure;

   --  SUBSET-027 4.3.1.1: the juridical records of events that happened
   --  are kept at the failure, in their order, the other outputs dropped,
   --  then the emergency brake record (4.4.5.1.2): a fault in SL then the
   --  mode left before the host took (4.4.6.1.6: the failure in that
   --  cycle), and Enter_Failure in FS with the records of a cycle not
   --  taken yet
   procedure Scenario_JRU_Failure_Kept is
      Failure : constant TIU_Output_T :=
        TIU_Output (TIU_EBC, TIU_Reason_Failure);
      --  the JRU records of NID_MESSAGE NID of the last take
      function JRU_Of (NID : Natural) return Natural is
         N : Natural := 0;
      begin
         for I in 1 .. Rec_Count loop
            if Recs (I).Port = JRU and then JRU_NID (I) = NID then
               N := N + 1;
            end if;
         end loop;
         return N;
      end JRU_Of;
      --  the last record of the last take is the emergency brake record,
      --  every other one a JRU record
      function JRU_Then_EB return Boolean is
         OK : Boolean := Parsed and then Rec_Count >= 1;
      begin
         for I in 1 .. Rec_Count loop
            if I < Rec_Count then
               OK := OK and then Recs (I).Port = JRU;
            else
               OK := OK and then Recs (I).Port = TIU
                 and then Out_Buf (Recs (I).First .. Recs (I).Last)
                          = Failure;
            end if;
         end loop;
         return OK;
      end JRU_Then_EB;
   begin
      --  SL with the desks closed (4.6.3 [3] keeps it), the fault, then
      --  the sleeping request removed: SL to SB and the failure in the
      --  same cycle, the message 27 not taken before it
      EVC_Test_Modes.Start_E4 (Cab => False);
      Input (TIU, (EVC_Bytes.Byte (TIU_Signal_T'Pos (Sleeping_Requested)
                                   + 1), 1));
      EVC_Core.Set_Mode_For_Test (M_SL, L1);
      Stand_X (300);
      EVC_Core.Enter_Failure;
      Input (TIU, (EVC_Bytes.Byte (TIU_Signal_T'Pos (Sleeping_Requested)
                                   + 1), 0));
      Stand_X (100);
      Check (EVC_Core.Failed and then EVC_Core.Mode = M_SF,
             "4.4.6.1.6: the fault in SL handled when the mode is left, "
             & "mode " & EVC_Core.Mode'Image);
      Check (JRU_Then_EB and then JRU_Of (27) = 1 and then JRU_Of (1) >= 1,
             "SUBSET-027 4.3.1.1: the message 27 of the fault and the "
             & "message 1 of the mode left kept at the failure, then the "
             & "emergency brake record (4.4.5.1.2);" & Rec_Count'Image
             & " records," & JRU_Of (27)'Image & " message 27,"
             & JRU_Of (1)'Image & " message 1," & JRU_Of (3)'Image
             & " message 3," & JRU_Of (4)'Image & " message 4");

      --  FS: a cycle of 5 s (the message 1 of 4.3.1.1) taken, then the
      --  same not taken and the failure: its JRU records kept, its DMI
      --  records dropped
      EVC_Test_Modes.Start_E4 (Cab => True);
      EVC_Core.Set_Mode_For_Test (M_FS, L1);
      Stand_X (300);
      Sample (0);
      EVC_Core.Tick (5_000);
      Take;
      Check (Parsed and then JRU_Of (1) >= 1
             and then Count_Port (DMI) >= 1,
             "a cycle of 5 s in FS: the message 1 and DMI records,"
             & JRU_Of (1)'Image & " message 1," & Count_Port (DMI)'Image
             & " DMI records");
      Sample (0);
      EVC_Core.Tick (5_000);
      EVC_Core.Enter_Failure;
      Take;
      Check (EVC_Core.Failed and then JRU_Then_EB
             and then JRU_Of (1) >= 1 and then Count_Port (DMI) = 0,
             "SUBSET-027 4.3.1.1: Enter_Failure in FS keeps the JRU records "
             & "of the cycle not taken, drops its DMI records, then the "
             & "emergency brake record (4.4.5.1.2);" & Rec_Count'Image
             & " records," & JRU_Of (1)'Image & " message 1,"
             & Count_Port (DMI)'Image & " DMI records");
      EVC_Core.Initialise;
   end Scenario_JRU_Failure_Kept;

   --  SUBSET-027 4.2.4.33 to 4.2.4.37: the status of the regenerative,
   --  magnetic shoe, eddy current and electro pneumatic brakes and of the
   --  additional brakes (SUBSET-034 2.3.6, 2.3.7: two state inputs of the
   --  train interface, TIU signals 7 to 11) recorded as the messages 33
   --  to 37 (viewed as the events 133 to 137) at the first reception and
   --  at each change, 1 active, 0 not active; none before the first
   --  input, none while the input holds
   procedure Scenario_JRU_Brake_Status is
      --  the regenerative, eddy current, magnetic shoe, electro
      --  pneumatic and additional brakes in the order of the TIU signals
      subtype Brake_T is Positive range 1 .. 5;
      --  the TIU signal and the message of each brake
      Signal : constant array (Brake_T) of Byte := (7, 8, 9, 10, 11);
      NID    : constant array (Brake_T) of Byte := (33, 35, 34, 36, 37);
      --  the clause of the message of B
      function Clause (B : Brake_T) return String is
        ("4.2.4.3" & Character'Val (48 + Natural (NID (B)) mod 10));
      --  the messages of one cycle after the input of B (none when Value
      --  is 255) per brake, the value of the last of B
      procedure Cycle (B : Brake_T; Value : Byte;
                       Count : out Natural; Others_Count : out Natural;
                       Last : out Byte)
      is
      begin
         if Value /= 255 then
            EVC_Core.Handle_Input (TIU, (Signal (B), Value));
         end if;
         Reset_Capture;
         EVC_Core.Tick (100);
         Take;
         Count := 0;
         Others_Count := 0;
         Last := 255;
         for I in 1 .. Rec_Count loop
            if Recs (I).Port = JRU then
               for K in Brake_T loop
                  if JRU_NID (I) = Natural (NID (K)) then
                     if K = B then
                        Count := Count + 1;
                        Last := View (Payload (I)).B2;
                        Check (View (Payload (I)).Event
                                 = 100 + NID (K),
                               Clause (K)
                               & ": the view's event");
                     else
                        Others_Count := Others_Count + 1;
                     end if;
                  end if;
               end loop;
            end if;
         end loop;
      end Cycle;
      Count, Others_Count : Natural;
      Last : Byte;
   begin
      EVC_Core.Initialise;
      EVC_Core.Set_UTC (Reference);
      for B in Brake_T loop
         Cycle (B, 255, Count, Others_Count, Last);
         Check (Count = 0, Clause (B)
                & ": no message before the first input");
         Cycle (B, 1, Count, Others_Count, Last);
         Check (Count = 1 and then Last = 1 and then Others_Count = 0,
                Clause (B)
                & ": the message at the first input, 1 active");
         Cycle (B, 1, Count, Others_Count, Last);
         Check (Count = 0, Clause (B)
                & ": no message while the input holds");
         Cycle (B, 0, Count, Others_Count, Last);
         Check (Count = 1 and then Last = 0 and then Others_Count = 0,
                Clause (B)
                & ": the message at the change, 0 not active");
      end loop;
      Check (EVC_Outbox.JRU_Lost = 0, "4.1.1.4: no message lost");
   end Scenario_JRU_Brake_Status;

   --  SUBSET-027 4.2.4.21: DMI_SYMB_STATUS from the on-board's outputs to
   --  the DMI, recorded at the first cycle and at each change of the
   --  set (viewed as event 121); bit 26 MO11 (FS), 28 MO13 (SB), 3 LE03
   --  (level 1), 4 LE04 (level 2)
   procedure Scenario_JRU_Symbols is
      --  the messages 21 of one cycle, the last one's bits
      Count : Natural;
      Last  : Positive := 1;
      procedure Cycle is
      begin
         Reset_Capture;
         EVC_Core.Tick (100);
         Take;
         Count := 0;
         for I in 1 .. Rec_Count loop
            if Recs (I).Port = JRU and then JRU_NID (I) = 21 then
               Count := Count + 1;
               Last := I;
               Check (View (Payload (I)).Event = 121,
                      "4.2.4.21: the view's event of message 21");
            end if;
         end loop;
      end Cycle;
      --  bit N of DMI_SYMB_STATUS in the last message 21 (bit 1 the
      --  least significant of the 110)
      function Bit (N : Positive) return Boolean is
        (Get_Bits (Payload (Last), Body_Bit (Payload (Last)) + 110 - N, 1)
           = 1);
   begin
      EVC_Core.Initialise;
      EVC_Core.Set_UTC (Reference);
      Cycle;
      Check (Count = 1 and then Bit (28) and then not Bit (26),
             "4.2.4.21: message 21 at the first cycle, MO13 (SB)");
      Cycle;
      Check (Count = 0, "4.2.4.21: no message 21 while no symbol changes");
      --  the desk open, so that FS stays
      EVC_Test_Modes.Start_E4;
      EVC_Core.Set_Mode_For_Test (M_FS, L1);
      Cycle;
      Check (Count = 1 and then Bit (26) and then not Bit (28)
               and then Bit (3) and then not Bit (4),
             "4.2.4.21: message 21 at the mode change, MO11 (FS), LE03, got"
             & Count'Image & View (Payload (Last)).B2'Image
             & View (Payload (Last)).B3'Image & " in "
             & EVC_Core.Mode'Image);
      EVC_Core.Set_Mode_For_Test (M_FS, L2);
      Cycle;
      Check (Count = 1 and then Bit (26) and then Bit (4)
               and then not Bit (3),
             "4.2.4.21: message 21 at the level change, LE04");
      Check (EVC_Outbox.JRU_Lost = 0, "4.1.1.4: no message lost");
      EVC_Core.Initialise;
   end Scenario_JRU_Symbols;

   --  SUBSET-027 4.2.4.22, 4.3.1.1: DMI_SOUND_STATUS written when the DMI
   --  reports the start of a sound (MSG_SOUND): Sinfo bit 1, S1 bit 2, S2
   --  bit 3 from its start to its stop; no message at the S2 stop, for a
   --  click, or for a malformed frame
   procedure Scenario_JRU_Sound_Status is
      Count : Natural;
      Last  : Positive := 1;
      procedure Sound (Payload : Byte_Array) is
      begin
         Input (DMI, Frame (16#61#, Payload));
         Reset_Capture;
         EVC_Core.Tick (100);
         Take;
         Count := 0;
         for I in 1 .. Rec_Count loop
            if Recs (I).Port = JRU and then JRU_NID (I) = 22 then
               Count := Count + 1;
               Last := I;
            end if;
         end loop;
      end Sound;
      function Bits return Natural is
        (Natural (Get_Bits (Payload (Last), Body_Bit (Payload (Last)), 3)));
   begin
      EVC_Core.Initialise;
      EVC_Core.Set_UTC (Reference);
      Sound ((1 => 1));
      Check (Count = 1 and then Bits = 1
               and then View (Payload (Last)).Event = 122,
             "4.2.4.22: Sinfo started, message 22 with bit 01, got"
             & Count'Image);
      Sound ((1 => 2));
      Check (Count = 1 and then Bits = 2,
             "4.2.4.22: S1 started, message 22 with bit 02, got"
             & Count'Image);
      Sound ((1 => 3));
      Check (Count = 1 and then Bits = 4,
             "4.2.4.22: S2 started, message 22 with bit 03, got"
             & Count'Image);
      Sound ((1 => 1));
      Check (Count = 1 and then Bits = 5,
             "4.2.4.22: Sinfo started while S2 plays, bits 01 and 03, got"
             & Count'Image);
      Sound ((1 => 4));
      Check (Count = 0, "4.3.1.1: no message 22 at the S2 stop");
      Sound ((1 => 1));
      Check (Count = 1 and then Bits = 1,
             "4.2.4.22: Sinfo after the S2 stop, bit 01 alone");
      Sound ((1 => 0));
      Check (Count = 0, "4.2.4.22: a click is none of the three sounds");
      Sound ((1 => 9));
      Sound ((1, 1));
      Check (Count = 0, "a malformed sound report is ignored");
      Check (EVC_Outbox.JRU_Lost = 0, "4.1.1.4: no message lost");
      EVC_Core.Initialise;
   end Scenario_JRU_Sound_Status;

   --  SUBSET-027 4.2.4.40: the traction status (SUBSET-034 2.5.4.1, a
   --  two state input of the train interface, TIU signal 17) recorded as
   --  the message 40 (viewed as the event 140, 40 being the levels') at
   --  the first reception and at each change, 1 on, 0 off; none before
   --  the first input, none while the input holds, a frame with another
   --  value refused
   procedure Scenario_JRU_Traction_Status is
      --  the messages 40 of one cycle after the input Value (none when
      --  Value is 255), the value of the last one
      procedure Cycle (Value : Byte; Count : out Natural; Last : out Byte)
      is
      begin
         if Value /= 255 then
            EVC_Core.Handle_Input (TIU, (17, Value));
         end if;
         Reset_Capture;
         EVC_Core.Tick (100);
         Take;
         Count := 0;
         Last := 255;
         for I in 1 .. Rec_Count loop
            if Recs (I).Port = JRU and then JRU_NID (I) = 40 then
               Count := Count + 1;
               Last := View (Payload (I)).B2;
               Check (View (Payload (I)).Event = 140,
                      "4.2.4.40: the view's event 140");
            end if;
         end loop;
      end Cycle;
      Count : Natural;
      Last  : Byte;
   begin
      EVC_Core.Initialise;
      EVC_Core.Set_UTC (Reference);
      Cycle (255, Count, Last);
      Check (Count = 0, "4.2.4.40: no message before the first input");
      Cycle (1, Count, Last);
      Check (Count = 1 and then Last = 1,
             "4.2.4.40: the message at the first input, 1 on");
      Cycle (1, Count, Last);
      Check (Count = 0, "4.2.4.40: no message while the input holds");
      Cycle (0, Count, Last);
      Check (Count = 1 and then Last = 0,
             "4.2.4.40: the message at the change, 0 off");
      Cycle (2, Count, Last);
      Check (Count = 0,
             "SUBSET-034 2.5.4.1: a value other than on or off refused");
      Cycle (1, Count, Last);
      Check (Count = 1 and then Last = 1,
             "4.2.4.40: the message at the change, 1 on again");
      Check (EVC_Outbox.JRU_Lost = 0, "4.1.1.4: no message lost");
      EVC_Core.Initialise;
   end Scenario_JRU_Traction_Status;

   --  SUBSET-027 4.3.1.1: every event of the list recorded, the failure
   --  no exception: the juridical messages that wait for room in the
   --  queue (cycles not taken) are written at the failure, after the
   --  juridical records kept, before the emergency brake record
   procedure Scenario_JRU_Failure_Complete is
      Failure : constant TIU_Output_T :=
        TIU_Output (TIU_EBC, TIU_Reason_Failure);
      Pending : Natural;
      --  the last record of the last take is the emergency brake record,
      --  every other one a JRU record
      function JRU_Then_EB return Boolean is
         OK : Boolean := Parsed and then Rec_Count >= 1;
      begin
         for I in 1 .. Rec_Count loop
            if I < Rec_Count then
               OK := OK and then Recs (I).Port = JRU;
            else
               OK := OK and then Recs (I).Port = TIU
                 and then Out_Buf (Recs (I).First .. Recs (I).Last)
                          = Failure;
            end if;
         end loop;
         return OK;
      end JRU_Then_EB;
   begin
      --  FS, cycles of 5 s not taken until the queue has no room and the
      --  message 1 of every 5 s waits
      EVC_Test_Modes.Start_E4 (Cab => True);
      EVC_Core.Set_Mode_For_Test (M_FS, L1);
      Stand_X (300);
      Take;
      for I in 1 .. 400 loop
         exit when EVC_Outbox.JRU_Kept > 0;
         Sample (0);
         EVC_Core.Tick (5_000);
      end loop;
      Pending := EVC_Outbox.JRU_Kept;
      Check (Pending > 0,
             "cycles not taken: juridical messages wait for room,"
             & Pending'Image & " bytes");
      EVC_Core.Enter_Failure;
      Take;
      Check (EVC_Core.Failed and then EVC_Outbox.JRU_Kept = 0
             and then JRU_Then_EB and then Count_Port (DMI) = 0,
             "SUBSET-027 4.3.1.1: the juridical messages waiting at the "
             & "failure written after the records kept, then the emergency "
             & "brake record (4.4.5.1.2);" & EVC_Outbox.JRU_Kept'Image
             & " bytes left," & Rec_Count'Image & " records");
      EVC_Core.Initialise;
   end Scenario_JRU_Failure_Complete;

   --  the take: JRU records, the last N of them the messages Want of
   --  the header of SF (M_MODE 9), each brake state 1 for the
   --  emergency brake and 0 for the others, then the failure's record
   function Events_Then_EB (Want : Nat_List) return Boolean is
      Failure : constant TIU_Output_T :=
        TIU_Output (TIU_EBC, TIU_Reason_Failure);
      N  : constant Natural := Want'Length;
      OK : Boolean := Parsed and then Rec_Count > N;
      G  : Header_T;
   begin
      for I in 1 .. Rec_Count loop
         exit when not OK;
         if I < Rec_Count then
            OK := Recs (I).Port = JRU;
         else
            OK := Recs (I).Port = TIU
              and then Out_Buf (Recs (I).First .. Recs (I).Last)
                       = Failure;
         end if;
      end loop;
      for K in 1 .. N loop
         exit when not OK;
         declare
            I : constant Positive := Rec_Count - N - 1 + K;
            W : constant Natural := Want (Want'First + K - 1);
            P : Byte_Array renames
              Out_Buf (Recs (I).First .. Recs (I).Last);
         begin
            Get_Header (P, G);
            OK := JRU_NID (I) = W and then G.M_Mode = 9
              and then
              (W = NID_General
               or else Get_Bits (P, Body_Bit (P), 1)
                       = (if W = NID_EB_State then 1 else 0));
         end;
      end loop;
      return OK;
   end Events_Then_EB;

   --  SUBSET-027 4.3.1.1: the failure's own events recorded, each where
   --  its state changes, after the juridical records kept and before the
   --  emergency brake record: the message 1 of the mode SF, then the
   --  message 3 of the emergency brake commanded, 4 and 43 of the service
   --  brake and the traction cut-off no longer commanded where they were
   --  (the failure's command is the emergency brake alone); a repeated
   --  failure records nothing more
   procedure Scenario_JRU_Failure_Events is
      Cmds    : Byte := 0;
   begin
      --  FS towards the EOA until the traction cut-off is commanded (the
      --  warning, Tables 8, 9) and, where the train has one, the service
      --  brake, then the failure
      EVC_Test_Modes.Mission (4);
      Add_Group (Group (1, 50));
      Carry (Track_N, 0, SSP ((1 => (0, 100, True))));
      Carry (Track_N, 0, Grad ((1 => (0, 0))));
      Carry (Track_N, 1, MA_Of ((1 => 400)));
      Speed_Cms := 1_000;
      while Train_Cm < 46_000 and then (Cmds and 16#03#) = 0 loop
         Step_X (1_000);
         if TIU_Out /= 16#FFFF# then
            Cmds := Byte (TIU_Out mod 256);
         end if;
         exit when (Cmds and 16#04#) /= 0 and then Train_Cm >= 38_000;
      end loop;
      Check ((Cmds and 16#04#) /= 0 and then (Cmds and 16#01#) = 0,
             "the traction cut-off commanded before the failure, commands"
             & Cmds'Image);
      EVC_Core.Enter_Failure;
      Take;
      Check (EVC_Core.Failed
             and then Events_Then_EB
                        (if (Cmds and 16#02#) /= 0
                         then (NID_General, NID_EB_State, NID_SB_State,
                               NID_TCO_State)
                         else (NID_General, NID_EB_State, NID_TCO_State)),
             "SUBSET-027 4.3.1.1: at the failure in FS the message 1 of "
             & "SF (M_MODE 9), the message 3 of the emergency brake "
             & "commanded, 4 and 43 of the commands released (where "
             & "commanded before), with the header of SF, then the "
             & "emergency brake record (4.4.5.1.2); commands before"
             & Cmds'Image & "," & Rec_Count'Image & " records");
      --  a repeated failure: neither the mode nor a command changes
      EVC_Core.Enter_Failure;
      Take;
      Check (Parsed and then Rec_Count = 1 and then Recs (1).Port = TIU,
             "SUBSET-027 4.3.1.1: a repeated failure records no event,"
             & Rec_Count'Image & " records");
      EVC_Core.Initialise;

      --  FS, neither the service brake nor the traction cut-off commanded:
      --  the message 1 of SF and the message 3 alone
      EVC_Test_Modes.Mission (4);
      Add_Group (Group (1, 50));
      Carry (Track_N, 0, SSP ((1 => (0, 100, True))));
      Carry (Track_N, 0, Grad ((1 => (0, 0))));
      Carry (Track_N, 1, MA_Of ((1 => 400)));
      Speed_Cms := 1_000;
      Cmds := 16#FF#;
      while Train_Cm < 10_000 loop
         Step_X (1_000);
         if TIU_Out /= 16#FFFF# then
            Cmds := Byte (TIU_Out mod 256);
         end if;
      end loop;
      Check (EVC_Core.Mode = M_FS and then Cmds = 0,
             "FS with no command before the failure, commands"
             & Cmds'Image);
      EVC_Core.Enter_Failure;
      Take;
      Check (EVC_Core.Failed
             and then Events_Then_EB ((NID_General, NID_EB_State)),
             "SUBSET-027 4.3.1.1: at the failure in FS with no command, "
             & "the message 1 of SF and the message 3 of the emergency "
             & "brake commanded, no message 4 or 43, then the emergency "
             & "brake record;" & Rec_Count'Image & " records");
      EVC_Core.Initialise;
   end Scenario_JRU_Failure_Events;

   --  SUBSET-027 4.2.2.2: the header variables 3 to 11 are captured with
   --  each event. A message that waits for room in the queue (cycles not
   --  taken) is written later with the speed and the mode of the cycle it
   --  was put in, not of the cycle that writes it; the same at a failure,
   --  whose own records take the failure's header
   procedure Scenario_JRU_Held_Header is
      First_H, Last_H : Header_T;
      Found : Boolean;

      --  FS at standstill, cycles not taken until a message waits, then
      --  SR and moving, three cycles more not taken
      procedure Wait_Then_Move is
      begin
         EVC_Test_Modes.Start_E4 (Cab => True);
         EVC_Core.Set_Mode_For_Test (M_FS, L1);
         Stand_X (300);
         Take;
         for I in 1 .. 400 loop
            exit when EVC_Outbox.JRU_Kept > 0;
            Sample (0);
            EVC_Core.Tick (5_000);
         end loop;
         Check (EVC_Outbox.JRU_Kept > 0,
                "cycles not taken in FS at standstill: a juridical message "
                & "waits for room");
         EVC_Core.Set_Mode_For_Test (M_SR, L1);
         for I in 1 .. 3 loop
            Sample (1_000);
            EVC_Core.Tick (500);
         end loop;
      end Wait_Then_Move;

      --  The headers of the first and the last JRU record of the take
      --  (the last before the emergency brake record where Before_EB)
      procedure Headers (Before_EB : Boolean) is
         Last_JRU : Natural := 0;
      begin
         Found := False;
         for I in 1 .. Rec_Count loop
            if Recs (I).Port = JRU then
               if not Found then
                  Get_Header (Out_Buf (Recs (I).First .. Recs (I).Last),
                              First_H);
                  Found := True;
               end if;
               Last_JRU := I;
            end if;
         end loop;
         if Found then
            Get_Header (Out_Buf (Recs (Last_JRU).First
                                 .. Recs (Last_JRU).Last), Last_H);
         end if;
         Found := Found and then Parsed
           and then (not Before_EB or else Recs (Rec_Count).Port = TIU);
      end Headers;
   begin
      Wait_Then_Move;
      Take;
      Sample (1_000);
      EVC_Core.Tick (500);
      Take;
      Headers (Before_EB => False);
      Check (Found and then EVC_Core.Mode = M_SR
             and then First_H.M_Mode = 0 and then First_H.V_Train = 1023
             and then Last_H.M_Mode = 2 and then Last_H.V_Train /= 1023,
             "SUBSET-027 4.2.2.2: the message that waited is written with "
             & "the header of its own cycle (FS, M_MODE 0, at standstill, "
             & "V_TRAIN 1023), the last one with the header of SR, moving; "
             & "first M_MODE" & First_H.M_Mode'Image & " V_TRAIN"
             & First_H.V_Train'Image & ", last M_MODE" & Last_H.M_Mode'Image
             & " V_TRAIN" & Last_H.V_Train'Image);
      EVC_Core.Initialise;

      --  the queue taken, the failure before the next cycle: its flush
      --  writes the messages that waited first
      Wait_Then_Move;
      Take;
      EVC_Core.Enter_Failure;
      Take;
      Headers (Before_EB => True);
      Check (Found and then EVC_Core.Failed
             and then First_H.M_Mode = 0 and then First_H.V_Train = 1023
             and then Last_H.M_Mode = 9,
             "SUBSET-027 4.2.2.2: at the failure the message that waited is "
             & "written with the header of its own cycle (FS, at "
             & "standstill), the failure's records with the header of SF; "
             & "first M_MODE" & First_H.M_Mode'Image & " V_TRAIN"
             & First_H.V_Train'Image & ", last M_MODE" & Last_H.M_Mode'Image);
      EVC_Core.Initialise;
   end Scenario_JRU_Held_Header;

   --  SUBSET-027 4.3.1.1 at a failure whatever the queue holds: room is
   --  kept for the failure's own records, as for the emergency brake
   --  record. The queue full of juridical records not taken and messages
   --  waiting for room: the next take gives the records kept, then the
   --  failure's messages 1 and 3 and the emergency brake record; the
   --  messages that waited and found no room are counted lost (JRU_Lost)
   procedure Scenario_JRU_Failure_Room is
      Filler  : constant Byte_Array (1 .. 200) := (others => 16#AA#);
      Small   : constant Byte_Array (1 .. 1) := (others => 16#AA#);
      No_Data : constant Byte_Array (1 .. 0) := (others => 0);
      Cmds    : Byte := 16#FF#;
      Fillers : Natural := 0;
      Lost    : Natural;
   begin
      EVC_Test_Modes.Mission (4);
      Add_Group (Group (1, 50));
      Carry (Track_N, 0, SSP ((1 => (0, 100, True))));
      Carry (Track_N, 0, Grad ((1 => (0, 0))));
      Carry (Track_N, 1, MA_Of ((1 => 400)));
      Speed_Cms := 1_000;
      while Train_Cm < 10_000 loop
         Step_X (1_000);
         if TIU_Out /= 16#FFFF# then
            Cmds := Byte (TIU_Out mod 256);
         end if;
      end loop;
      Take;
      --  juridical records the host has not taken, the queue full
      while EVC_Outbox.Used + EVC_Outbox.Record_Header + Filler'Length
        <= EVC_Outbox.Capacity
      loop
         EVC_Outbox.Put (JRU, Filler);
         Fillers := Fillers + 1;
      end loop;
      while EVC_Outbox.Used + EVC_Outbox.Record_Header + Small'Length
        <= EVC_Outbox.Capacity
      loop
         EVC_Outbox.Put (JRU, Small);
         Fillers := Fillers + 1;
      end loop;
      --  three driver actions waiting for room
      for I in 1 .. 3 loop
         EVC_Outbox.Put_JRU (NID_Driver_Actions, 0, No_Fields, No_Data);
      end loop;
      Lost := EVC_Outbox.JRU_Lost;
      Check (EVC_Core.Mode = M_FS and then Cmds = 0
             and then EVC_Outbox.JRU_Kept > 0,
             "FS with no command, the queue full of juridical records ("
             & Fillers'Image & ") and messages waiting, commands"
             & Cmds'Image);
      EVC_Core.Enter_Failure;
      Take;
      Check (EVC_Core.Failed
             and then Rec_Count = Fillers + 3
             and then Events_Then_EB ((NID_General, NID_EB_State)),
             "SUBSET-027 4.3.1.1: the queue full at the failure, its "
             & "records taken, then the message 1 of SF and the message 3 "
             & "in the room kept for them, then the emergency brake record "
             & "(4.4.5.1.2);" & Rec_Count'Image & " records of"
             & Natural'Image (Fillers + 3));
      Check (EVC_Outbox.JRU_Kept = 0
             and then EVC_Outbox.JRU_Lost = Lost + 3,
             "SUBSET-027 4.3.1.1: the three messages that waited and found "
             & "no room are counted lost, none left kept;"
             & EVC_Outbox.JRU_Kept'Image & " bytes kept, lost"
             & Natural'Image (EVC_Outbox.JRU_Lost - Lost));
      EVC_Core.Initialise;
   end Scenario_JRU_Failure_Room;

   --  SUBSET-027 4.2.2.2: a message that waits keeps the header of the
   --  cycle it was put in however many cycles in a row leave messages
   --  waiting. The queue full, forty flushes each with a header of its
   --  own (V_TRAIN the flush's number) each leave the message put before
   --  it waiting; then the host takes the queue: every message is written
   --  in its order with the header of its own flush, none lost
   procedure Scenario_JRU_Held_Many is
      Messages : constant := 40;
      Filler   : constant Byte_Array (1 .. 200) := (others => 16#AA#);
      No_Data  : constant Byte_Array (1 .. 0) := (others => 0);
      H        : Header_T;
      Got      : Header_T;
      Lost     : Natural;
      Written  : Natural := 0;
      In_Order : Boolean := True;
   begin
      EVC_Core.Initialise;
      Take;
      while EVC_Outbox.Used + EVC_Outbox.Record_Header + Filler'Length
        <= EVC_Outbox.Capacity
      loop
         EVC_Outbox.Put (JRU, Filler);
      end loop;
      Lost := EVC_Outbox.JRU_Lost;
      for I in U10 range 1 .. Messages loop
         EVC_Outbox.Put_JRU (NID_Driver_Actions, 0, No_Fields, No_Data);
         H := (others => <>);
         H.V_Train := I;
         EVC_Outbox.Flush_JRU (H, False, 0);
      end loop;
      Check (EVC_Outbox.JRU_Kept > 0
             and then EVC_Outbox.JRU_Lost = Lost,
             "SUBSET-027 4.2.2.2: forty flushes in a row with no room each "
             & "leave their message waiting, none lost; lost"
             & Natural'Image (EVC_Outbox.JRU_Lost - Lost));
      --  the host takes the queue each cycle, the cycle's flush with a
      --  header of its own (V_TRAIN 1000)
      H := (others => <>);
      H.V_Train := 1000;
      Take;
      for Cycle in 1 .. 4 loop
         EVC_Outbox.Flush_JRU (H, False, 0);
         Take;
         for R in 1 .. Rec_Count loop
            if Recs (R).Port = JRU then
               Get_Header (Out_Buf (Recs (R).First .. Recs (R).Last), Got);
               Written := Written + 1;
               In_Order := In_Order
                 and then Natural (Got.V_Train) = Written;
            end if;
         end loop;
         exit when EVC_Outbox.JRU_Kept = 0;
      end loop;
      Check (Written = Messages and then In_Order
             and then EVC_Outbox.JRU_Kept = 0
             and then EVC_Outbox.JRU_Lost = Lost,
             "SUBSET-027 4.2.2.2: the forty messages that waited are written "
             & "in their order, each with the header of the flush that left "
             & "it waiting (V_TRAIN its number), none lost;" & Written'Image
             & " written, in order " & In_Order'Image & ", lost"
             & Natural'Image (EVC_Outbox.JRU_Lost - Lost));
      EVC_Core.Initialise;
   end Scenario_JRU_Held_Many;

   --  SUBSET-027 4.3.1.1: message 3 when the state of the emergency brake
   --  command changes; SUBSET-026 4.4.4.1.2: in No Power the on-board
   --  permanently commands the emergency brake. After a trip and a power
   --  cycle the first cycle in SB, without the emergency brake, records
   --  M_BRAKE_COMMAND_STATE 0 once and no more while the state stays; a
   --  power-up that goes on commanding it (a failure before its first
   --  cycle) records no change of message 3
   procedure Scenario_JRU_Power_Up_Brake is
      --  the messages 3 of the last take, the state of the last of them
      Count : Natural := 0;
      State : Unsigned_64 := 2;
      procedure Add_EB_Records is
      begin
         for I in 1 .. Rec_Count loop
            if Recs (I).Port = JRU and then JRU_NID (I) = NID_EB_State then
               Count := Count + 1;
               State := Get_Bits (Out_Buf (Recs (I).First .. Recs (I).Last),
                                  Body_Bit (Out_Buf (Recs (I).First
                                                     .. Recs (I).Last)), 1);
            end if;
         end loop;
      end Add_EB_Records;
      --  N cycles at standstill, their messages 3 added
      procedure Cycles (N : Positive) is
      begin
         for K in 1 .. N loop
            Reset_Capture;
            Cycle_X;
            Add_EB_Records;
         end loop;
      end Cycles;
   begin
      EVC_Test_Modes.Mission (4);
      Add_Group (Group (1, 50));
      Carry (Track_N, 0, SSP ((1 => (0, 100, True))));
      Carry (Track_N, 0, Grad ((1 => (0, 0))));
      Carry (Track_N, 1, MA_Of ((1 => 400)));
      Speed_Cms := 1_000;
      while Train_Cm < 80_000 and then EVC_Core.Mode /= M_TR loop
         Step_X (1_000);
      end loop;
      Speed_Cms := 0;
      Stand_X (2_000);
      Check (EVC_Core.Mode = M_TR,
             "4.4.4.1.2: the trip past the EOA before the power-off, the "
             & "mode " & EVC_Core.Mode'Image);
      EVC_Core.Power_Up;
      Cycles (1);
      Check (EVC_Core.Mode = M_SB and then Count = 1 and then State = 0,
             "4.4.4.1.2, SUBSET-027 4.3.1.1: the first cycle of the "
             & "power-up into SB records M_BRAKE_COMMAND_STATE 0 (No Power "
             & "commanded the emergency brake), records" & Count'Image
             & ", the mode " & EVC_Core.Mode'Image);
      Cycles (50);
      Check (Count = 1,
             "SUBSET-027 4.3.1.1: no second message 3 while the emergency "
             & "brake stays not commanded, records" & Count'Image);
      Count := 0;
      Reset_Capture;
      EVC_Core.Power_Up;
      EVC_Core.Enter_Failure;
      Take;
      Add_EB_Records;
      Cycles (10);
      Check (EVC_Core.Failed and then Count = 0,
             "4.4.4.1.2, SUBSET-027 4.3.1.1: a failure before the first "
             & "cycle keeps the emergency brake commanded since No Power: no "
             & "message 3, records" & Count'Image);
      EVC_Core.Initialise;
   end Scenario_JRU_Power_Up_Brake;

   --  The bit-by-bit writing the on-board used: one bit per step
   procedure Ref_Put_Bits (B     : in out Byte_Array;
                           Pos   : in out Natural;
                           Value : Unsigned_64;
                           Bits  : Width_T) is
   begin
      for I in reverse 0 .. Bits - 1 loop
         declare
            Index : constant Natural := B'First + Pos / 8;
            Mask  : constant Byte := Shift_Left (1, 7 - Pos mod 8);
         begin
            if (Shift_Right (Value, I) and 1) = 1 then
               B (Index) := B (Index) or Mask;
            else
               B (Index) := B (Index) and not Mask;
            end if;
         end;
         Pos := Pos + 1;
      end loop;
   end Ref_Put_Bits;

   --  The bit-by-bit reading the on-board used: 0 beyond the end
   function Ref_Get_Bits (P      : Byte_Array;
                          At_Bit : Natural;
                          Bits   : Width_T) return Unsigned_64
   is
      V : Unsigned_64 := 0;
   begin
      for I in 0 .. Bits - 1 loop
         V := Shift_Left (V, 1);
         if At_Bit + I < 8 * P'Length
           and then (Shift_Right (P (P'First + (At_Bit + I) / 8),
                                  7 - (At_Bit + I) mod 8) and 1) = 1
         then
            V := V or 1;
         end if;
      end loop;
      return V;
   end Ref_Get_Bits;

   procedure Scenario_JRU_Bits_Equal is
      Seed : Unsigned_64 := 16#2545_F491_4F6C_DD1D#;

      --  The next of a 64-bit xorshift sequence
      function Next return Unsigned_64 is
      begin
         Seed := Seed xor Shift_Left (Seed, 13);
         Seed := Seed xor Shift_Right (Seed, 7);
         Seed := Seed xor Shift_Left (Seed, 17);
         return Seed;
      end Next;

      --  A number in 0 .. N - 1
      function Below (N : Positive) return Natural is
        (Natural (Next mod Unsigned_64 (N)));

      Put_Bad, Get_Bad, Copy_Bad : Natural := 0;
      Puts, Gets, Copies         : Natural := 0;
   begin
      for Round in 1 .. 20_000 loop
         declare
            Len  : constant Positive := 1 + Below (24);
            A, B : Byte_Array (3 .. 2 + Len);
            S    : Byte_Array (7 .. 6 + 1 + Below (40));
         begin
            for I in A'Range loop
               A (I) := Byte (Next mod 256);
            end loop;
            for I in S'Range loop
               S (I) := Byte (Next mod 256);
            end loop;
            B := A;
            --  Put_Bits: a value with bits above its width set too
            declare
               P0    : constant Natural := Below (8 * Len);
               W     : constant Width_T :=
                 1 + Below (Natural'Min (64, 8 * Len - P0));
               V     : constant Unsigned_64 := Next;
               PA    : Natural := P0;
               PB    : Natural := P0;
            begin
               Ref_Put_Bits (A, PA, V, W);
               Put_Bits (B, PB, V, W);
               Puts := Puts + 1;
               if A /= B or else PA /= PB then
                  Put_Bad := Put_Bad + 1;
               end if;
            end;
            --  Get_Bits: from anywhere in S and up to 80 bits past it
            declare
               At_Bit : constant Natural := Below (8 * S'Length + 80);
               W      : constant Width_T := 1 + Below (64);
            begin
               Gets := Gets + 1;
               if Ref_Get_Bits (S, At_Bit, W) /= Get_Bits (S, At_Bit, W)
               then
                  Get_Bad := Get_Bad + 1;
               end if;
            end;
            --  Copy_Bits: as many one-bit copies, the source's end
            --  crossed
            declare
               P0   : constant Natural := Below (8 * Len + 1);
               From : constant Natural := Below (8 * S'Length + 1);
               N    : constant Natural := Below (8 * Len - P0 + 1);
               PA   : Natural := P0;
               PB   : Natural := P0;
            begin
               for K in 0 .. N - 1 loop
                  Ref_Put_Bits (A, PA, Ref_Get_Bits (S, From + K, 1), 1);
               end loop;
               Copy_Bits (B, PB, S, From, N);
               Copies := Copies + 1;
               if A /= B or else PA /= PB then
                  Copy_Bad := Copy_Bad + 1;
               end if;
            end;
         end;
      end loop;
      Check (Put_Bad = 0, "Put_Bits writes what the bit-by-bit writing "
             & "wrote, the other bits kept: differing" & Put_Bad'Image
             & " of" & Puts'Image);
      Check (Get_Bad = 0, "Get_Bits reads what the bit-by-bit reading "
             & "read, 0 beyond the end: differing" & Get_Bad'Image
             & " of" & Gets'Image);
      Check (Copy_Bad = 0, "Copy_Bits copies what as many one-bit copies "
             & "copied: differing" & Copy_Bad'Image & " of"
             & Copies'Image);
   end Scenario_JRU_Bits_Equal;

end EVC_Test_JRU;
