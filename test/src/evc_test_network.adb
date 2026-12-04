with ETCS_Message;
with ETCS_Message_Catalogue;
with ETCS_Track_Packets.P45;
with EVC_Acceptance;
with EVC_Radio_Acceptance;
with EVC_Test_Authority;
with Interfaces;          use Interfaces;
with EVC_Config;
with EVC_Modes;
with EVC_Mission;
with EVC_Core;
with EVC_DMI_Port;
with EVC_Radio;
with EVC_Sessions;
with EVC_Test_Modes;
with EVC_Train_Data;
with EVC_Bytes;
with EVC_Test_Support;    use EVC_Test_Support;
with ETCS_Variables;
with EVC_Ports;           use EVC_Ports;

package body EVC_Test_Network is

   package R renames EVC_Radio;
   use type R.Session_State_T;
   use type ETCS_Variables.NID_MN_T;

   --  The DMI's frames (dmi_protocol.ads): a driver action, a text entry
   --  (kind 0 driver ID, 4 GSM-R network), the RBC data (kind 5)
   function Action (Code : Natural; Arg : Natural := 0) return Byte_Array is
     (Frame (EVC_DMI_Port.MSG_DRIVER_ACTION,
             (Byte (Code), Byte (Arg mod 256), Byte (Arg / 256))));

   function Text_Entry (Kind : Natural; Text : String) return Byte_Array is
      Res : Byte_Array (1 .. 2 + Text'Length);
   begin
      Res (1) := Byte (Kind);
      Res (2) := Byte (Text'Length);
      for I in Text'Range loop
         Res (3 + I - Text'First) := Character'Pos (Text (I));
      end loop;
      return Frame (EVC_DMI_Port.MSG_DRIVER_DATA, Res);
   end Text_Entry;

   function RBC_Entry return Byte_Array is
      Res : Byte_Array (1 .. 23) := (others => 0);
      Id  : constant := 5 * 16_384 + 300;
   begin
      Res (1 .. 6) := (5, 0, Byte (Id mod 256), Byte (Id / 256 mod 256),
                       Byte (Id / 65_536), 0);
      Res (7 .. 11) := (4, Character'Pos ('0'), Character'Pos ('0'),
                        Character'Pos ('7'), Character'Pos ('7'));
      return Frame (EVC_DMI_Port.MSG_DRIVER_DATA, Res);
   end RBC_Entry;

   procedure Send (Bytes : Byte_Array) is
   begin
      Input (DMI, Bytes);
      Stand;
   end Send;

   --  The byte K (frame order from 1, the type first) of the last
   --  cycle's frame of type T, 16#FF# when none
   function DMI_Byte (T : Byte; K : Positive) return Natural is
     (if Find_DMI (T) = 0 then 16#FF# else Byte_At (Find_DMI (T), K));

   --  The MSG_RADIO_NETWORKS of the last cycle names A, then B if given
   function Networks_Are (A : String; B : String := "") return Boolean is
      I     : constant Natural :=
        Find_DMI (EVC_DMI_Port.MSG_RADIO_NETWORKS);
      Count : constant Natural := (if B = "" then 1 else 2);
      function Name_At (K : Positive; S : String) return Boolean is
        (Byte_At (I, K) = S'Length
         and then (for all J in S'Range =>
                     Byte_At (I, K + 1 + J - S'First)
                       = Character'Pos (S (J))));
   begin
      return I /= 0 and then Byte_At (I, 6) = Count
        and then Name_At (7, A)
        and then (B = "" or else Name_At (8 + A'Length, B));
   end Networks_Are;

   --  A MSG_SYSTEM_STATUS of catalogue entry E, event Ev (0 start, 1
   --  end) in the last cycle
   function Status_Shown (E, Ev : Natural) return Boolean is
     (for some I in 1 .. Rec_Count =>
        Recs (I).Port = DMI and then Rec_Length (I) = 7
        and then Byte_At (I, 1) = 16#0C#
        and then Byte_At (I, 6) = E and then Byte_At (I, 7) = Ev);

   --  MSG_ONBOARD waiting (byte 12): 1 registration, 2 the RBC
   function Waiting return Natural is
     (DMI_Byte (EVC_DMI_Port.MSG_ONBOARD, 12));

   --  A level 2 start of mission up to the driver's RBC contact (S1, S2,
   --  S3), one session, default network 262
   procedure SoM_To_S3 is
   begin
      EVC_Config.Set_Radio_For_Test
        ((Sessions => 1, Engine_Id => 76_000, Default_MN => 16#262FFF#,
          others => <>));
      EVC_Test_Modes.Start_E4;
      Send (Text_Entry (0, "1234"));
      Send (Action (11, 5));
      Send (RBC_Entry);
   end SoM_To_S3;

   --  A level 2 start of mission reaching A31 by D7 with the RBC contact
   --  known (5.4.3.2 D7; EVC_Sessions.Mission's decision 1: the session
   --  opened at once, the registration awaited while opening, as at S4):
   --  the level 2 by balise in SB, the Driver ID entered. The RBC data
   --  of S3 are offered only while registered (5.4.3.2 S3)
   procedure To_A31_By_D7 is
   begin
      Add_Group (Group (10, 20));
      Run_X (5_000, 100);
      Stand;
      Send (Action (11, 5));
      R.Set_Contact ((Known => True, Valid => True,
                      RBC   => (NID_C => 5, NID_RBC => 300),
                      Radio => 16#0077#));
      Send (Text_Entry (0, "1234"));
   end To_A31_By_D7;

   --  B007, DMI 11.7.1.4: the RBC contact stored on-board goes to the
   --  DMI (MSG_RBC_CONTACT) when it changes, so that the RBC data window
   --  proposes it: RBC ID 5 * 16384 + 300 (NID_C above the 14 bits of
   --  NID_RBC, DMI 11.3.5.3.1), phone 0077 (NID_RADIO, 7.5.1.95)
   procedure Scenario_RBC_Contact_To_DMI is
      Id : constant := 5 * 16_384 + 300;
   begin
      EVC_Config.Set_Radio_For_Test
        ((Sessions => 1, Engine_Id => 76_000, Default_MN => 16#262FFF#,
          others => <>));
      EVC_Test_Modes.Start_E4;
      Send (Text_Entry (0, "1234"));
      Check (Find_DMI (EVC_DMI_Port.MSG_RBC_CONTACT) = 0,
             "RBC contact to the DMI: nothing sent while none is stored "
             & "(B007)");
      Send (Action (11, 5));
      Send (RBC_Entry);
      Check (DMI_Byte (EVC_DMI_Port.MSG_RBC_CONTACT, 6) = 1
             and then DMI_Byte (EVC_DMI_Port.MSG_RBC_CONTACT, 7) = Id mod 256
             and then DMI_Byte (EVC_DMI_Port.MSG_RBC_CONTACT, 8)
                        = Id / 256 mod 256
             and then DMI_Byte (EVC_DMI_Port.MSG_RBC_CONTACT, 9) = Id / 65_536
             and then DMI_Byte (EVC_DMI_Port.MSG_RBC_CONTACT, 11) = 4
             and then DMI_Byte (EVC_DMI_Port.MSG_RBC_CONTACT, 12)
                        = Character'Pos ('0')
             and then DMI_Byte (EVC_DMI_Port.MSG_RBC_CONTACT, 15)
                        = Character'Pos ('7')
             and then DMI_Byte (EVC_DMI_Port.MSG_RBC_CONTACT, 16) = 0,
             "RBC contact to the DMI: the contact the driver entered is "
             & "sent as stored, RBC ID and the phone digits (DMI 11.7.1.4, "
             & "B007)");
      Stand;
      Check (Find_DMI (EVC_DMI_Port.MSG_RBC_CONTACT) = 0,
             "RBC contact to the DMI: sent once, not again while it does "
             & "not change (B007)");
   end Scenario_RBC_Contact_To_DMI;

   procedure Scenario_Network_List is
   begin
      SoM_To_S3;
      Send (Text_Entry (4, ""));
      Check (Networks_Are ("262")
             and then DMI_Byte (EVC_DMI_Port.MSG_ONBOARD, 15) = 0,
             "network list: the driver elects to modify the GSM-R network: "
             & "the list offers the default network (3.18.4.3.6.2)");
      Stand;
      Check (Find_DMI (EVC_DMI_Port.MSG_RADIO_NETWORKS) = 0,
             "network list: sent once (3.18.4.3.6.2)");
      Send (Text_Entry (4, "123"));
      Check (R.Network.NID_MN = 16#123FFF#,
             "network list: the driver selects 123 (3.18.4.3.6.2)");
      Stand;
      Send (Text_Entry (4, ""));
      Check (Networks_Are ("262", "123"),
             "network list: the default and the stored network "
             & "(3.18.4.3.6.2, e5/registration-2)");
      --  4.8.3 / 4.8.4: the Radio Network transition order (packet 45)
      Check (EVC_Acceptance.Accepted
               (EVC_Acceptance.Network_Order,
                (Mode => EVC_Modes.M_SH, Level_Valid => True,
                 Level => EVC_Modes.L0, others => <>))
             and then EVC_Acceptance.Accepted
               (EVC_Acceptance.Network_Order,
                (Mode => EVC_Modes.M_SB, Cab_Active => True, others => <>))
             and then not EVC_Acceptance.Accepted
               (EVC_Acceptance.Network_Order,
                (Mode => EVC_Modes.M_SB, others => <>)),
             "packet 45: accepted in every level (4.8.3) and in SH (4.8.4), "
             & "in SB only with a cab active (4.8.4 [2])");
      EVC_Config.Set_Radio_For_Test (EVC_Config.Default_Radio);
   end Scenario_Network_List;

   procedure Scenario_Network_S4_Timeout is
      use type EVC_Core.Time_Ms_T;
      Start : EVC_Core.Time_Ms_T;
      Shown : Boolean := False;
   begin
      Auto_Register := False;
      EVC_Config.Set_Radio_For_Test
        ((Sessions => 1, Engine_Id => 76_000, Default_MN => 16#262FFF#,
          others => <>));
      EVC_Test_Modes.Start_E4;
      Start := EVC_Core.Time_Ms;
      To_A31_By_D7;
      Check (Waiting = 1,
             "S4: no mobile registered, the start of mission waits for the "
             & "registration (5.4.3.2 S4)");
      while EVC_Core.Time_Ms - Start < 39_000 loop
         Stand;
      end loop;
      Check (Waiting = 1
             and then not Status_Shown
                            (EVC_DMI_Port.SS_GSMR_Registration_Failed, 0),
             "S4: still waiting before the time of A.3.1 (5.4.3.2 S4)");
      for I in 1 .. 100 loop
         Stand;
         Shown := Status_Shown (EVC_DMI_Port.SS_GSMR_Registration_Failed, 0);
         exit when Shown;
      end loop;
      Check (Shown and then Waiting = 0
             and then EVC_Core.Time_Ms - Start in 39_000 .. 40_000,
             "S4 E7 -> A42: 40 s after the order of the power-up (A.3.1) "
             & "the registration failed, entry 34, the wait ended "
             & "(D9 -> S10)");
      --  3.18.4.3.6.1 b): the attempt aborted; the driver's network
      --  ordered and awaited (radio_wait 2)
      Send (Text_Entry (4, "262"));
      Stand;
      Check (DMI_Byte (EVC_DMI_Port.MSG_ONBOARD, 15) = 2
             and then not EVC_Sessions.Registration_Timed_Out,
             "A43: the driver's network orders the registration again "
             & "(5.4.3.2 S3 / S4, 3.18.4.3.6.2)");
      Give_Radio_Event (1, Registered);
      Stand;
      Send (RBC_Entry);
      Check (Waiting = 2,
             "S4 E6 -> A31: registered, the RBC data validated (S3 E5): "
             & "the session is opened at once");
      Auto_Register := True;
      EVC_Config.Set_Radio_For_Test (EVC_Config.Default_Radio);
   end Scenario_Network_S4_Timeout;

   procedure Scenario_Network_FRMCS is
      use type EVC_Core.Time_Ms_T;
      Start : EVC_Core.Time_Ms_T;
      Shown, GSMR_Shown : Boolean := False;

      --  stand until entry 33 is shown or 3 s have passed
      procedure Await_FRMCS_Failure is
      begin
         Shown := False;
         GSMR_Shown := False;
         for I in 1 .. 30 loop
            Stand;
            Shown := Status_Shown (EVC_DMI_Port.SS_FRMCS_Registration_Failed,
                                   0);
            GSMR_Shown := GSMR_Shown
              or else Status_Shown
                        (EVC_DMI_Port.SS_GSMR_Registration_Failed, 0);
            exit when Shown;
         end loop;
      end Await_FRMCS_Failure;
   begin
      --  FRMCS the only radio system, the type FRMCS (5.4.3.2 S4 1st)
      EVC_Config.Set_Radio_For_Test
        ((Sessions => 1, Engine_Id => 76_000, Systems => EVC_Config.FRMCS_Only,
          Default_Type => EVC_Config.FRMCS, others => <>));
      EVC_Test_Modes.Start_E4;
      Give_Radio_Event (1, FRMCS_Not_Registered);
      Start := EVC_Core.Time_Ms;
      To_A31_By_D7;
      Check (Waiting = 1 and then not EVC_Sessions.Network_Ready,
             "FRMCS alone: reported connected, not registered: the start "
             & "of mission waits at S4 (5.4.3.2 S4, 3.5.6.7 a))");
      while EVC_Core.Time_Ms - Start < 38_000 loop
         Stand;
      end loop;
      Check (Waiting = 1
             and then not Status_Shown
                            (EVC_DMI_Port.SS_FRMCS_Registration_Failed, 0),
             "FRMCS alone: still waiting before the time of A.3.1");
      Await_FRMCS_Failure;
      Check (Shown and then not GSMR_Shown and then Waiting = 0
             and then EVC_Core.Time_Ms - Start in 39_000 .. 41_000,
             "S4 E71 -> A42: 40 s after the FRMCS on-board was detected "
             & "connected (A.3.1), FRMCS network registration failed, "
             & "entry 33, not the GSM-R one; the wait ended");
      Give_Radio_Event (2, FRMCS_Registered);
      Stand;
      Check (EVC_Sessions.Network_Ready
             and then not EVC_Sessions.Registration_Timed_Out
             and then EVC_Sessions.Radio_Bits / 16 mod 2 = 1,
             "FRMCS alone: event 7 on any session byte, registered: the "
             & "set-up allowed (3.5.6.7 a)), MSG_ONBOARD radio bit 4");
      --  both systems, the type FRMCS+GSM-R (5.4.3.2 S4 2nd): the GSM-R
      --  mobile registered (Auto_Register), FRMCS not
      EVC_Config.Set_Radio_For_Test
        ((Sessions => 1, Engine_Id => 76_000,
          Systems => EVC_Config.Both_Systems,
          Default_Type => EVC_Config.FRMCS_GSMR,
          Default_MN => 16#262FFF#, Phones => <>));
      EVC_Test_Modes.Start_E4;
      Give_Radio_Event (1, FRMCS_Not_Registered);
      Start := EVC_Core.Time_Ms;
      To_A31_By_D7;
      while EVC_Core.Time_Ms - Start < 38_000 loop
         Stand;
      end loop;
      Check (Waiting = 1 and then not EVC_Sessions.Network_Ready
             and then EVC_Sessions.Radio_Bits / 32 mod 2 = 1,
             "both systems: the GSM-R mobile registered, FRMCS not: S4 "
             & "still waits for both (E62), 3.5.6.7 b) holds the set-up");
      Await_FRMCS_Failure;
      Check (Shown and then not GSMR_Shown and then Waiting = 0,
             "S4 E72 -> A42: 40 s after the GSM-R order, the failed "
             & "registration is FRMCS's alone, entry 33");
      Give_Radio_Event (1, FRMCS_Registered);
      Stand;
      Check (EVC_Sessions.Network_Ready,
             "both systems: both registered, the set-up allowed "
             & "(3.5.6.7 b))");
      --  FRMCS alone and no report from it since the power-up: the time
      --  of A.3.1 counts from the power-up (S4 E71 -> A42), not never
      EVC_Config.Set_Radio_For_Test
        ((Sessions => 1, Engine_Id => 76_000, Systems => EVC_Config.FRMCS_Only,
          Default_Type => EVC_Config.FRMCS, others => <>));
      EVC_Test_Modes.Start_E4;
      Start := EVC_Core.Time_Ms;
      To_A31_By_D7;
      Check (Waiting = 1 and then not EVC_Sessions.Network_Ready,
             "FRMCS alone, no report since the power-up: S4 waits");
      while EVC_Core.Time_Ms - Start < 38_000 loop
         Stand;
      end loop;
      Await_FRMCS_Failure;
      Check (Shown and then not GSMR_Shown and then Waiting = 0
             and then EVC_Core.Time_Ms - Start in 39_000 .. 41_000,
             "S4 E71 -> A42 with no FRMCS report: 40 s after the power-up "
             & "(A.3.1), entry 33, the wait ended");
      --  both systems, FRMCS registered and no GSM-R mobile: E72 -> A42
      --  for GSM-R alone, D9 -> S5 told to the DMI by the radio bits
      --  (FRMCS registered, GSM-R not), S5 E8: the mission with one radio
      --  system lets the FRMCS registration alone allow the set-up
      Auto_Register := False;
      EVC_Config.Set_Radio_For_Test
        ((Sessions => 1, Engine_Id => 76_000,
          Systems => EVC_Config.Both_Systems,
          Default_Type => EVC_Config.FRMCS_GSMR,
          Default_MN => 16#262FFF#, Phones => <>));
      EVC_Test_Modes.Start_E4;
      Give_Radio_Event (1, FRMCS_Registered);
      Start := EVC_Core.Time_Ms;
      To_A31_By_D7;
      Check (Waiting = 1 and then not EVC_Sessions.Network_Ready,
             "both systems, FRMCS registered, no GSM-R mobile: S4 waits "
             & "(E62)");
      while EVC_Core.Time_Ms - Start < 45_000
        and then not GSMR_Shown
      loop
         Stand;
         GSMR_Shown := Status_Shown
                         (EVC_DMI_Port.SS_GSMR_Registration_Failed, 0);
      end loop;
      Check (GSMR_Shown and then Waiting = 0
             and then not Status_Shown
                            (EVC_DMI_Port.SS_FRMCS_Registration_Failed, 0)
             and then EVC_Sessions.Radio_Bits / 16 mod 4 = 1,
             "S4 E72 -> A42: GSM-R network registration failed alone, "
             & "entry 34; D9: the radio bits tell FRMCS registered, GSM-R "
             & "not (the DMI's S5)" & EVC_Sessions.Radio_Bits'Image);
      Send (Frame (EVC_DMI_Port.MSG_DRIVER_DATA, (7, 1)));
      Check (EVC_Sessions.Network_Ready,
             "S5 E8: the mission with one radio system elected, the FRMCS "
             & "registration alone allows the set-up (3.5.6.7 c))");
      Auto_Register := True;
      --  GSM-R alone: the FRMCS reports are not judged
      EVC_Config.Set_Radio_For_Test
        ((Sessions => 1, Engine_Id => 76_000,
          Systems => EVC_Config.GSMR_Only,
          Default_Type => EVC_Config.FRMCS_GSMR,
          Default_MN => 16#262FFF#, Phones => <>));
      EVC_Test_Modes.Start_E4;
      Give_Radio_Event (1, FRMCS_Registered);
      Stand;
      Check (EVC_Sessions.Radio_Bits / 16 mod 2 = 0,
             "GSM-R alone: an FRMCS report does not count (3.5.6.7 d))");
      EVC_Config.Set_Radio_For_Test (EVC_Config.Default_Radio);
   end Scenario_Network_FRMCS;

   procedure Scenario_Network_S4_Without_Contact is
      use type EVC_Core.Time_Ms_T;
      Start : EVC_Core.Time_Ms_T;
      Waited : EVC_Core.Time_Ms_T;
      FRMCS_Shown, GSMR_Shown : Boolean;

      --  the start of mission to S4 by D7 as 3050600_06 reaches it: a
      --  level transition to level 2 by balise in SB, the RBC contact
      --  unknown, the Driver ID entered; Start is the power-up (the
      --  GSM-R order and the FRMCS detection)
      procedure To_S4 (Systems : EVC_Config.Radio_Systems_T;
                       T       : EVC_Config.Network_Type_T) is
      begin
         EVC_Config.Set_Radio_For_Test
           ((Sessions => 1, Engine_Id => 76_000, Systems => Systems,
             Default_Type => T, Default_MN => 16#262FFF#, Phones => <>));
         EVC_Test_Modes.Start_E4;
         if EVC_Config."/=" (Systems, EVC_Config.GSMR_Only) then
            Give_Radio_Event (1, FRMCS_Not_Registered);
         end if;
         Start := EVC_Core.Time_Ms;
         Add_Group (Group (10, 20));
         Run_X (5_000, 100);
         Stand;
         Send (Action (11, 5));
         Send (Text_Entry (0, "1234"));
      end To_S4;

      --  stand until a registration failure is shown or 45 s from Start
      procedure Await_Failure is
      begin
         FRMCS_Shown := False;
         GSMR_Shown := False;
         while EVC_Core.Time_Ms - Start < 45_000 loop
            Stand;
            FRMCS_Shown := FRMCS_Shown
              or else Status_Shown
                        (EVC_DMI_Port.SS_FRMCS_Registration_Failed, 0);
            GSMR_Shown := GSMR_Shown
              or else Status_Shown
                        (EVC_DMI_Port.SS_GSMR_Registration_Failed, 0);
            exit when FRMCS_Shown or else GSMR_Shown;
         end loop;
         Waited := EVC_Core.Time_Ms - Start;
      end Await_Failure;
   begin
      --  both systems, FRMCS+GSM-R: the GSM-R mobile registered
      --  (Auto_Register), FRMCS reported not registered
      To_S4 (EVC_Config.Both_Systems, EVC_Config.FRMCS_GSMR);
      Check (not R.Contact.Known and then EVC_Sessions.SoM_Awaiting_Registration
             and then Waiting = 1,
             "S4 by D7 without a contact, both systems: the registration "
             & "awaited (5.4.3.2 D7 -> S4), got waiting" & Waiting'Image);
      Await_Failure;
      Check (FRMCS_Shown and then not GSMR_Shown and then Waiting = 0
             and then EVC_Sessions.Registration_Timed_Out
             and then Waited in 39_000 .. 41_000,
             "S4 by D7 without a contact, both systems: E72 -> A42 40 s "
             & "after the GSM-R order of the power-up (A.3.1), FRMCS "
             & "network registration failed, entry 33, the wait ended; at"
             & Waited'Image & " ms " & FRMCS_Shown'Image
             & GSMR_Shown'Image);
      --  FRMCS the only system, the type FRMCS
      To_S4 (EVC_Config.FRMCS_Only, EVC_Config.FRMCS);
      Check (EVC_Sessions.SoM_Awaiting_Registration and then Waiting = 1,
             "S4 by D7 without a contact, FRMCS alone: the registration "
             & "awaited (5.4.3.2 D7 -> S4)");
      Await_Failure;
      Check (FRMCS_Shown and then not GSMR_Shown and then Waiting = 0
             and then Waited in 39_000 .. 41_000,
             "S4 by D7 without a contact, FRMCS alone: E71 -> A42 40 s "
             & "after the FRMCS on-board was detected connected (A.3.1), "
             & "entry 33; at" & Waited'Image & " ms");
      --  GSM-R the only system, no mobile registered
      Auto_Register := False;
      To_S4 (EVC_Config.GSMR_Only, EVC_Config.GSMR);
      Check (EVC_Sessions.SoM_Awaiting_Registration and then Waiting = 1,
             "S4 by D7 without a contact, GSM-R alone: the registration "
             & "awaited (5.4.3.2 D7 -> S4)");
      Await_Failure;
      Check (GSMR_Shown and then not FRMCS_Shown and then Waiting = 0
             and then Waited in 39_000 .. 41_000,
             "S4 by D7 without a contact, GSM-R alone: E7 -> A42 40 s "
             & "after the order of the power-up (A.3.1), GSM-R network "
             & "registration failed, entry 34; at" & Waited'Image & " ms");
      Auto_Register := True;
      EVC_Config.Set_Radio_For_Test (EVC_Config.Default_Radio);
   end Scenario_Network_S4_Without_Contact;

   procedure Scenario_Network_One_Radio_Desk_Closed is
      use type EVC_Core.Time_Ms_T;
      Start      : EVC_Core.Time_Ms_T;
      Shown      : Boolean := False;
      Hour_Glass : Boolean := False;
      Cab        : constant Byte := Byte (TIU_Signal_T'Pos (Cab_A_Active) + 1);
   begin
      --  as 3050600_06: S4 by D7 without a contact, both systems, FRMCS
      --  not registered, E72 -> A42 (entry 33) -> S5
      EVC_Config.Set_Radio_For_Test
        ((Sessions => 1, Engine_Id => 76_000,
          Systems => EVC_Config.Both_Systems,
          Default_Type => EVC_Config.FRMCS_GSMR, Default_MN => 16#262FFF#, Phones => <>));
      EVC_Test_Modes.Start_E4;
      Give_Radio_Event (1, FRMCS_Not_Registered);
      Start := EVC_Core.Time_Ms;
      Add_Group (Group (10, 20));
      Run_X (5_000, 100);
      Stand;
      Send (Action (11, 5));
      Send (Text_Entry (0, "1234"));
      while not Shown and then EVC_Core.Time_Ms - Start < 45_000 loop
         Stand;
         Shown := Status_Shown (EVC_DMI_Port.SS_FRMCS_Registration_Failed, 0);
      end loop;
      --  S5: 'Yes' (DMI 11.3.16, the choice byte 1)
      Send (Frame (EVC_DMI_Port.MSG_DRIVER_DATA, (7, 1)));
      Check (Shown and then EVC_Sessions.Radio_Bits >= 64,
             "one radio, desk closed: entry 33 at S4's end, then the "
             & "mission with one radio system elected (5.4.3.2 S5) "
             & Shown'Image & EVC_Sessions.Radio_Bits'Image);
      Input (TIU, (Cab, 0));
      Stand;
      Check (EVC_Modes."=" (EVC_Core.Mode, EVC_Modes.M_SB)
             and then EVC_Sessions.Radio_Bits < 64,
             "one radio, desk closed: the choice deleted at the desk "
             & "closure during the start of mission (A.3.4.1.2 k), A.3.4 "
             & "column k: D)" & EVC_Sessions.Radio_Bits'Image);
      Input (TIU, (Cab, 1));
      Stand;
      Send (Text_Entry (0, "1234"));
      Shown := False;
      for I in 1 .. 20 loop
         Hour_Glass := Hour_Glass or else Waiting = 1;
         Shown := Shown
           or else Status_Shown (EVC_DMI_Port.SS_FRMCS_Registration_Failed, 0);
         Stand;
      end loop;
      Check (Hour_Glass and then Shown and then Waiting = 0
             and then EVC_Sessions.Registration_Timed_Out
             and then EVC_Sessions.Radio_Bits < 64,
             "one radio, desk closed: the reopened start of mission at S4 "
             & "again (the hour glass), E72 at once (the latest GSM-R "
             & "order 40 s ago), A42 entry 33 again, the choice not "
             & "restored (S5 offered with no value) " & Hour_Glass'Image
             & Shown'Image & Waiting'Image & EVC_Sessions.Radio_Bits'Image);
      EVC_Config.Set_Radio_For_Test (EVC_Config.Default_Radio);
   end Scenario_Network_One_Radio_Desk_Closed;

   procedure Scenario_Network_Type_At_S3 is
      use type EVC_Core.Time_Ms_T;
      Start  : EVC_Core.Time_Ms_T;
      Shown  : Boolean := False;
      Early  : Boolean := False;
      Waited : EVC_Core.Time_Ms_T;

      --  the driver's Radio Network type (DMI Table 43b: 1 FRMCS,
      --  2 FRMCS+GSM-R, 3 GSM-R), kind 6 of MSG_DRIVER_DATA
      function Type_Entry (T : Natural) return Byte_Array is
        (Frame (EVC_DMI_Port.MSG_DRIVER_DATA, (6, Byte (T))));

      --  both systems, the stored type FRMCS+GSM-R, the GSM-R mobile
      --  registered (Auto_Register), FRMCS reported not registered at
      --  Start; the Driver ID, then level 2: S3 (the contact unknown)
      procedure To_S3 is
      begin
         EVC_Config.Set_Radio_For_Test
           ((Sessions => 1, Engine_Id => 76_000,
             Systems => EVC_Config.Both_Systems,
             Default_Type => EVC_Config.FRMCS_GSMR,
             Default_MN => 16#262FFF#, Phones => <>));
         EVC_Test_Modes.Start_E4;
         Give_Radio_Event (1, FRMCS_Not_Registered);
         Start := EVC_Core.Time_Ms;
         Send (Text_Entry (0, "1234"));
         Send (Action (11, 5));
      end To_S3;
   begin
      To_S3;
      Check (Waiting = 0 and then not EVC_Sessions.SoM_Awaiting_Registration,
             "S3 reached, the contact unknown: no wait yet");
      Send (Type_Entry (2));
      Check (Waiting = 6 and then EVC_Sessions.SoM_Awaiting_Registration
             and then not Status_Shown
                            (EVC_DMI_Port.SS_FRMCS_Registration_Failed, 0),
             "S3 E4: FRMCS+GSM-R entered, FRMCS installed and not "
             & "registered: the registration awaited (hour glass), not yet "
             & "considered failed (5.4.3.2 S3, A.3.1), got waiting"
             & Waiting'Image);
      while EVC_Core.Time_Ms - Start < 45_000 loop
         Stand;
         Shown := Status_Shown
                    (EVC_DMI_Port.SS_FRMCS_Registration_Failed, 0);
         Early := Early or else (Shown and then Waiting = 6);
         exit when Shown;
      end loop;
      Waited := EVC_Core.Time_Ms - Start;
      Check (Shown and then not Early and then Waiting = 0
             and then not EVC_Sessions.SoM_Awaiting_Registration
             and then Waited in 39_000 .. 41_000,
             "S3 E4 -> A41: 40 s after the FRMCS detection (A.3.1), FRMCS "
             & "network registration failed, entry 33; D8 -> S3, the wait "
             & "ended; at" & Waited'Image & " ms");
      Send (Type_Entry (2));
      Check (Status_Shown (EVC_DMI_Port.SS_FRMCS_Registration_Failed, 0)
             and then Waiting = 0,
             "S3 E4 again after the time of A.3.1: A41 at once, no wait");
      Send (Type_Entry (3));
      Check (Waiting = 0 and then not EVC_Sessions.SoM_Awaiting_Registration
             and then not Status_Shown
                            (EVC_DMI_Port.SS_FRMCS_Registration_Failed, 0),
             "S3: GSM-R entered, no E4");
      --  the registration achieved during the wait: back to S3, silent
      To_S3;
      Send (Type_Entry (1));
      Check (Waiting = 6, "S3 E4: FRMCS entered, the wait");
      Give_Radio_Event (1, FRMCS_Registered);
      Stand;
      Check (Waiting = 0 and then not EVC_Sessions.SoM_Awaiting_Registration
             and then not Status_Shown
                            (EVC_DMI_Port.SS_FRMCS_Registration_Failed, 0),
             "S3 E4: the FRMCS registration achieved within the time: the "
             & "wait ends, no A41");
      --  FRMCS installed and no report from it since the power-up, the
      --  type entered 10 s after the power-up: the time of A.3.1 counts
      --  from the power-up, A41 at 40 s from it, not never
      EVC_Config.Set_Radio_For_Test
        ((Sessions => 1, Engine_Id => 76_000,
          Systems => EVC_Config.Both_Systems,
          Default_Type => EVC_Config.FRMCS_GSMR,
          Default_MN => 16#262FFF#, Phones => <>));
      EVC_Test_Modes.Start_E4;
      Start := EVC_Core.Time_Ms;
      Send (Text_Entry (0, "1234"));
      Send (Action (11, 5));
      while EVC_Core.Time_Ms - Start < 10_000 loop
         Stand;
      end loop;
      Send (Type_Entry (1));
      Check (Waiting = 6 and then EVC_Sessions.SoM_Awaiting_Registration,
             "S3 E4, no FRMCS report since the power-up: FRMCS entered, "
             & "the registration awaited (hour glass)");
      Shown := False;
      Early := False;
      while EVC_Core.Time_Ms - Start < 45_000 loop
         Stand;
         Shown := Status_Shown
                    (EVC_DMI_Port.SS_FRMCS_Registration_Failed, 0);
         Early := Early or else (Shown and then Waiting = 6);
         exit when Shown;
      end loop;
      Waited := EVC_Core.Time_Ms - Start;
      Check (Shown and then not Early and then Waiting = 0
             and then not EVC_Sessions.SoM_Awaiting_Registration
             and then Waited in 39_000 .. 41_000,
             "S3 E4 -> A41 with no FRMCS report: 40 s after the power-up "
             & "(A.3.1), entry 33, D8, the wait ended; at" & Waited'Image
             & " ms");
      EVC_Config.Set_Radio_For_Test (EVC_Config.Default_Radio);
   end Scenario_Network_Type_At_S3;

   --  Message 24, or K, (T_TRAIN now) with packet 45: GSM-R, network MN
   function M24_With_45
     (MN : ETCS_Variables.NID_MN_T;
      K  : ETCS_Message_Catalogue.Known_Message_T :=
        ETCS_Message_Catalogue.Track_M24) return Byte_Array
   is
      W  : Writer_T;
      V  : ETCS_Message.Value_Array := (others => 0);
      P  : ETCS_Track_Packets.P45.Packet_T;
      OK : Boolean;
   begin
      V (3) := Unsigned_64 (EVC_Radio.T_Train_At
                              (Unsigned_64 (EVC_Core.Time_Ms)));
      Start_Message (W, K, V);
      P.Q_DIR := 2;
      P.Q_NETWORKTYPE := 2;
      P.Has_NID_MN := True;
      P.NID_MN := MN;
      ETCS_Track_Packets.P45.Encode (P, W, OK);
      Check (OK, "radio order: packet 45 encoded");
      return Message_Bytes (W);
   end M24_With_45;

   procedure Scenario_Network_Radio_Order is
      package RA renames EVC_Radio_Acceptance;
      use type RA.Verdict_T;
      function V (M : EVC_Modes.Mode_T; Cab, Exit_TR : Boolean := False;
                  L : EVC_Modes.Level_T := EVC_Modes.L1) return Boolean
      is (RA.Verdict (RA.Network_Order,
                      (Mode => M, Cab_Active => Cab, Level_Valid => True,
                       Level => L, Trip_Exit_Known => Exit_TR,
                       others => <>)) = RA.Accepted);
   begin
      --  4.8.3 (from RBC: A in every level), 4.8.4 the row of the Radio
      --  Network transition order
      Check (V (EVC_Modes.M_SH) and then V (EVC_Modes.M_SM)
             and then V (EVC_Modes.M_FS, L => EVC_Modes.L0)
             and then V (EVC_Modes.M_RV) and then V (EVC_Modes.M_SN)
             and then not V (EVC_Modes.M_NP, True)
             and then not V (EVC_Modes.M_SF, True)
             and then not V (EVC_Modes.M_IS, True),
             "radio order: packet 45 by radio accepted in every level and "
             & "mode but NP, SF, IS (4.8.3, 4.8.4)");
      Check (V (EVC_Modes.M_SB, True) and then not V (EVC_Modes.M_SB)
             and then V (EVC_Modes.M_PT, Exit_TR => True, L => EVC_Modes.L2)
             and then not V (EVC_Modes.M_PT, L => EVC_Modes.L2)
             and then not V (EVC_Modes.M_PT, Exit_TR => True),
             "radio order: in SB only with a cab active (4.8.4 [2]), in PT "
             & "only after the recognition of the exit from TR in level 2, "
             & "not in level 1 ([1])");
      --  through the ports: SB, a cab active, the session of the
      --  supervising RBC established
      SoM_To_S3;
      EVC_Test_Authority.Establish_Session;
      Give_Radio_Message (1, M24_With_45 (16#456FFF#));
      Stand;
      Check (R.Network.NID_MN = 16#456FFF#,
             "radio order: message 24 with packet 45 in SB, a cab active: "
             & "the network ordered (3.5.6.1 c, 4.8.4 [2])");
      --  4.8.4 [13]: packet 45 of an SM authorisation (message 4)
      --  rejected with it; this on-board takes no message 4 (5.21, SM
      --  mode not implemented): its packet 45 is never taken
      Give_Radio_Message
        (1, M24_With_45 (16#789FFF#, ETCS_Message_Catalogue.Track_M4));
      Stand;
      Check (R.Network.NID_MN = 16#456FFF#,
             "radio order: message 4 (SM authorisation) not taken, nor a "
             & "packet 45 in it (4.8.4 [13])");
      EVC_Config.Set_Radio_For_Test (EVC_Config.Default_Radio);
   end Scenario_Network_Radio_Order;

   procedure Scenario_Network_Level_1 is
      use type EVC_Modes.Mode_T, EVC_Modes.Level_T;
      use type EVC_Bytes.Byte_Array;
      Train : constant Byte_Array :=
        Frame (EVC_DMI_Port.MSG_DRIVER_DATA,
               Byte_Array'(1 => 2) & U16 (200) & U16 (135) & U16 (160)
               & Byte_Array'(1 => 2) & U16 (4) & Byte_Array'(0, 0, 1));
   begin
      EVC_Config.Set_Radio_For_Test
        ((Sessions => 1, Engine_Id => 76_000, Default_MN => 16#262FFF#,
          others => <>));
      EVC_Test_Modes.Start_E4;
      Send (Text_Entry (0, "1234"));
      Send (Action (11, 4));
      Check (EVC_Modes."=" (EVC_Core.Mode, EVC_Modes.M_SB)
             and then EVC_Core.Level = EVC_Modes.L1
             and then not R.Contact.Known
             and then R.Info (1).State = R.Idle,
             "network level 1: S10 in level 1, no RBC contact, no session");

      --  S10: the RBC contact entered is not taken, no session opened
      Send (RBC_Entry);
      Stand;
      Check (not R.Contact.Known and then R.Info (1).State = R.Idle,
             "network level 1: at S10 the RBC data are not taken in level "
             & "1, no session (5.4.5.3 j) 2nd bullet)");
      --  the Radio Network is
      Send (Text_Entry (4, "123"));
      Check (R.Network.NID_MN = 16#123FFF#,
             "network level 1: at S10 the driver's Radio Network taken "
             & "(5.4.5.3 j) 2nd bullet, 3.18.4.3.6)");

      --  S20 alike
      Send (Train);
      Send (Text_Entry (1, "5678"));
      Send (RBC_Entry);
      Send (Text_Entry (4, "456"));
      Check (EVC_Modes."=" (EVC_Core.Mode, EVC_Modes.M_SB)
             and then EVC_Train_Data.Valid
             and then not R.Contact.Known and then R.Info (1).State = R.Idle
             and then R.Network.NID_MN = 16#456FFF#,
             "network level 1: at S20 the Radio Network taken, the RBC "
             & "data not (5.4.5.3 j) 2nd bullet)");
      EVC_Config.Set_Radio_For_Test (EVC_Config.Default_Radio);
   end Scenario_Network_Level_1;

   procedure Scenario_Network_A43_One_Radio is
      use type EVC_Core.Time_Ms_T;
      Start  : EVC_Core.Time_Ms_T;
      Shown  : Boolean := False;
      GSMR   : Boolean := False;
      Again  : Boolean := False;

      --  the driver's Radio Network type FRMCS+GSM-R (DMI Table 43b,
      --  kind 6 of MSG_DRIVER_DATA)
      Type_Both : constant Byte_Array :=
        Frame (EVC_DMI_Port.MSG_DRIVER_DATA, (6, 2));
      --  'Yes' to the mission with only one radio system (DMI 11.3.16,
      --  kind 7 of MSG_DRIVER_DATA, the choice byte 1)
      One_Radio : constant Byte_Array :=
        Frame (EVC_DMI_Port.MSG_DRIVER_DATA, (7, 1));

      --  both systems, the stored type FRMCS+GSM-R, the GSM-R mobile
      --  registered (Auto_Register), FRMCS reported not registered at
      --  Start; the Driver ID, then level 2: S3 (the contact unknown)
      procedure To_S3 is
      begin
         EVC_Config.Set_Radio_For_Test
           ((Sessions => 1, Engine_Id => 76_000,
             Systems => EVC_Config.Both_Systems,
             Default_Type => EVC_Config.FRMCS_GSMR,
             Default_MN => 16#262FFF#, Phones => <>));
         EVC_Test_Modes.Start_E4;
         Give_Radio_Event (1, FRMCS_Not_Registered);
         Start := EVC_Core.Time_Ms;
         Send (Text_Entry (0, "1234"));
         Send (Action (11, 5));
      end To_S3;
   begin
      To_S3;
      Input (DMI, One_Radio);
      Stand;
      Shown := Status_Shown (EVC_DMI_Port.SS_FRMCS_Registration_Failed, 0);
      GSMR := Status_Shown (EVC_DMI_Port.SS_GSMR_Registration_Failed, 0);
      for I in 1 .. 5 loop
         Stand;
         Again := Again
           or else Status_Shown
                     (EVC_DMI_Port.SS_FRMCS_Registration_Failed, 0);
      end loop;
      Check (Shown and then not GSMR and then not Again
             and then EVC_Sessions.Radio_Bits >= 64,
             "5.4.3.2 S3 E17 -> A43: the mission with one radio system "
             & "elected, FRMCS not registered and no A41 at this S3: FRMCS "
             & "network registration failed (entry 33) once, not the GSM-R "
             & "one " & Shown'Image & GSMR'Image & Again'Image
             & EVC_Sessions.Radio_Bits'Image);

      --  A41 first (S3 E4, the time of A.3.1 elapsed), D8 -> S3, then E17
      To_S3;
      Send (Type_Both);
      Shown := False;
      while EVC_Core.Time_Ms - Start < 45_000 loop
         Stand;
         Shown := Status_Shown
                    (EVC_DMI_Port.SS_FRMCS_Registration_Failed, 0);
         exit when Shown;
      end loop;
      Input (DMI, One_Radio);
      Stand;
      Again := Status_Shown (EVC_DMI_Port.SS_FRMCS_Registration_Failed, 0)
        or else Status_Shown (EVC_DMI_Port.SS_GSMR_Registration_Failed, 0);
      Check (Shown and then not Again
             and then EVC_Sessions.Radio_Bits >= 64,
             "5.4.3.2 A43: entry 33 already displayed through A41 at this "
             & "start of mission: the choice of one radio system taken, "
             & "the entry not shown again " & Shown'Image & Again'Image);
      EVC_Config.Set_Radio_For_Test (EVC_Config.Default_Radio);
   end Scenario_Network_A43_One_Radio;

   procedure Scenario_Network_S3_Opening is
      use type EVC_Core.Time_Ms_T;
      Start : EVC_Core.Time_Ms_T;
      Asked : Boolean := False;
   begin
      --  one GSM-R system, no mobile registered: the level 2 entered at
      --  S2, the RBC data validated at S3 although not offered
      Auto_Register := False;
      SoM_To_S3;
      for O in 1 .. Radio_Outputs loop
         Asked := Asked
           or else (Radio_Output (O).Request
                    and then Radio_Output (O).Kind = 1);
      end loop;
      Check (not EVC_Sessions.SoM_Opening and then not R.Contact.Known
             and then R.Info (1).State = R.Idle and then not Asked
             and then Waiting = 0,
             "S3 opening: no mobile registered, the options for the RBC "
             & "contact not offered (5.4.3.2 S3 'only if'; DMI 11.2.5.6 "
             & "rows 1-3): the RBC data not taken, no A31, the process at "
             & "S3, waiting 0; got" & Waiting'Image);
      Give_Radio_Event (1, Registered);
      Stand;
      Send (RBC_Entry);
      Check (EVC_Sessions.SoM_Opening and then Waiting = 2,
             "S3 opening: registered, the RBC data validated at S3 (E5) "
             & "go to A31, the opening awaited (waiting 2)");

      --  S4 by D7 (the level 2 by balise in SB, no RBC contact), its time
      --  out (E7 -> A42, D9 -> S10), then the Radio data re-entered at
      --  S10 (5.4.5.3 j): S3) and the RBC data validated, still not
      --  registered
      EVC_Config.Set_Radio_For_Test
        ((Sessions => 1, Engine_Id => 76_000,
          Systems => EVC_Config.GSMR_Only, Default_Type => EVC_Config.GSMR,
          Default_MN => 16#262FFF#, Phones => <>));
      EVC_Test_Modes.Start_E4;
      Start := EVC_Core.Time_Ms;
      Add_Group (Group (10, 20));
      Run_X (5_000, 100);
      Stand;
      Send (Action (11, 5));
      Send (Text_Entry (0, "1234"));
      Check (EVC_Sessions.SoM_Awaiting_Registration and then Waiting = 1,
             "S3 opening after S4: S4 by D7, waiting 1 (5.4.3.2 D7 -> S4)");
      while EVC_Core.Time_Ms - Start < 45_000 loop
         Stand;
      end loop;
      Check (Waiting = 0 and then EVC_Sessions.Registration_Timed_Out,
             "S3 opening after S4: E7 -> A42, D9 -> S10, the wait ended");
      Send (RBC_Entry);
      Check (not EVC_Sessions.SoM_Opening and then Waiting = 0
             and then R.Info (1).State = R.Idle,
             "S3 opening after S4: the RBC data at S3 (5.4.5.3 j)) while "
             & "not registered not taken (5.4.3.2 S3 'only if'): no A31, "
             & "waiting 0 with S3's options; got" & Waiting'Image);
      Auto_Register := True;
      EVC_Config.Set_Radio_For_Test (EVC_Config.Default_Radio);
   end Scenario_Network_S3_Opening;

   procedure Scenario_Network_S3_Registration_Lost is
      --  a request to set up the safe radio connection in the last cycle
      function Set_Up_Asked return Boolean is
        (for some O in 1 .. Radio_Outputs =>
           Radio_Output (O).Request
           and then Radio_Output (O).Kind
                    = EVC_Ports.RTM_Request_T'Pos
                        (EVC_Ports.Request_Set_Up) + 1);
      Asked : Natural := 0;
   begin
      --  one GSM-R system, its mobile registered at S3: the RBC data
      --  validated (E5) go to A31, the set-up requested
      Auto_Register := False;
      SoM_To_S3;
      Give_Radio_Event (1, Registered);
      Stand;
      Send (RBC_Entry);
      Check (EVC_Sessions.SoM_Opening and then Waiting = 2
             and then R.Info (1).State = R.Connecting,
             "S3 registration lost: registered, S3 E5 -> A31, the set-up "
             & "of the safe radio connection requested (3.5.3.7 a)), "
             & "waiting 2");
      --  the mobile's registration lost before the connection is set up
      Give_Radio_Event (1, Registration_Failed);
      Stand;
      Check (EVC_Sessions.SoM_Opening and then Waiting = 2
             and then not EVC_Sessions.Network_Ready,
             "S3 registration lost: A31 begun from S3 goes on (S4 is "
             & "reached from D7 only, 5.4.3.2 D7), waiting 2; got"
             & Waiting'Image);
      for I in 1 .. 2 loop
         Give_Radio_Event (1, Set_Up_Failed);
         Stand;
         if Set_Up_Asked then
            Asked := Asked + 1;
         end if;
      end loop;
      Check (Asked = 2 and then EVC_Sessions.SoM_Opening
             and then Waiting = 2,
             "S3 registration lost: the request of the start of mission "
             & "repeated immediately after each failure EURORADIO indicates "
             & "(3.5.3.7 a)), not held back (3.5.6.7: an order received "
             & "from trackside); repeated" & Asked'Image);
      Give_Radio_Event (1, Set_Up_Failed);
      Stand;
      Check (not EVC_Sessions.SoM_Opening and then not Set_Up_Asked
             and then R.Info (1).State = R.Idle and then Waiting = 0
             and then EVC_Mission.SoM_Engaged
             and then EVC_Sessions."=" (EVC_Sessions.Indication,
                                        EVC_Sessions.Connection_Lost),
             "S3 registration lost: the third attempt failed (A.3.1, "
             & "3 times): D31 -> A32, the driver informed (3.5.7.5, "
             & "Table 2 [1]), S10 in the start of mission, waiting 0");

      --  A31 by D7 (the contact known) while registered, the registration
      --  lost: S4's handling, as before (waiting 1, the request held)
      EVC_Config.Set_Radio_For_Test
        ((Sessions => 1, Engine_Id => 76_000, Default_MN => 16#262FFF#,
          others => <>));
      EVC_Test_Modes.Start_E4;
      Give_Radio_Event (1, Registered);
      Stand;
      To_A31_By_D7;
      Check (EVC_Sessions.SoM_Opening and then Waiting = 2
             and then R.Info (1).State = R.Connecting,
             "D7 registration lost: registered, D7 -> A31, waiting 2");
      Give_Radio_Event (1, Registration_Failed);
      Stand;
      Give_Radio_Event (1, Set_Up_Failed);
      Stand;
      Check (EVC_Sessions.SoM_Opening and then Waiting = 1
             and then not Set_Up_Asked,
             "D7 registration lost: the opening by D7 awaits the "
             & "registration (5.4.3.2 S4), waiting 1, the request held; got"
             & Waiting'Image);
      Auto_Register := True;
      EVC_Config.Set_Radio_For_Test (EVC_Config.Default_Radio);
   end Scenario_Network_S3_Registration_Lost;

   procedure Scenario_Network_S3_One_Radio is
      --  a request to set up the safe radio connection in the last cycle
      function Set_Up_Asked return Boolean is
        (for some O in 1 .. Radio_Outputs =>
           Radio_Output (O).Request
           and then Radio_Output (O).Kind
                    = EVC_Ports.RTM_Request_T'Pos
                        (EVC_Ports.Request_Set_Up) + 1);
      --  'Yes' to the mission with only one radio system (DMI 11.3.16,
      --  kind 7 of MSG_DRIVER_DATA, the choice byte 1)
      One_Radio : constant Byte_Array :=
        Frame (EVC_DMI_Port.MSG_DRIVER_DATA, (7, 1));
      Asked     : Natural := 0;
   begin
      --  both systems, the stored type FRMCS+GSM-R, the GSM-R mobile
      --  registered, FRMCS not: the Driver ID, level 2 (S3), the mission
      --  with one radio system elected (E17 -> A43)
      Auto_Register := False;
      EVC_Config.Set_Radio_For_Test
        ((Sessions => 1, Engine_Id => 76_000,
          Systems => EVC_Config.Both_Systems,
          Default_Type => EVC_Config.FRMCS_GSMR,
          Default_MN => 16#262FFF#, Phones => <>));
      EVC_Test_Modes.Start_E4;
      Give_Radio_Event (1, FRMCS_Not_Registered);
      Stand;
      Give_Radio_Event (1, Registered);
      Stand;
      Send (Text_Entry (0, "1234"));
      Send (Action (11, 5));
      Send (One_Radio);
      --  the GSM-R mobile's registration lost: neither system registered
      Give_Radio_Event (1, Registration_Failed);
      Stand;
      Check (not EVC_Sessions.Network_Ready
             and then EVC_Sessions.Radio_Bits >= 64
             and then not EVC_Sessions.SoM_Opening,
             "S3 one radio: the mission with one radio system elected, "
             & "neither system registered, no A31 yet"
             & EVC_Sessions.Radio_Bits'Image);
      Send (RBC_Entry);
      Check (EVC_Sessions.SoM_Opening and then Waiting = 2
             and then R.Info (1).State = R.Connecting,
             "S3 one radio: the RBC data validated at S3 (E5) taken whatever "
             & "the registration (5.4.3.2 S3, the third sub-condition): "
             & "A31, the set-up requested (3.5.3.7 a)), waiting 2; got"
             & Waiting'Image & " " & R.Info (1).State'Image);
      for I in 1 .. 2 loop
         Give_Radio_Event (1, Set_Up_Failed);
         Stand;
         if Set_Up_Asked then
            Asked := Asked + 1;
         end if;
      end loop;
      Check (Asked = 2 and then EVC_Sessions.SoM_Opening
             and then Waiting = 2,
             "S3 one radio: the request repeated immediately after each "
             & "failure EURORADIO indicates (3.5.3.7 a)); repeated"
             & Asked'Image);
      Give_Radio_Event (1, Set_Up_Failed);
      Stand;
      Check (not EVC_Sessions.SoM_Opening and then not Set_Up_Asked
             and then R.Info (1).State = R.Idle and then Waiting = 0
             and then EVC_Mission.SoM_Engaged
             and then EVC_Sessions."=" (EVC_Sessions.Indication,
                                        EVC_Sessions.Connection_Lost),
             "S3 one radio: the third attempt failed (A.3.1, 3 times): "
             & "D31 -> A32, the driver informed (3.5.7.5), S10 in the "
             & "start of mission, waiting 0");
      Auto_Register := True;
      EVC_Config.Set_Radio_For_Test (EVC_Config.Default_Radio);
   end Scenario_Network_S3_One_Radio;

   procedure Scenario_Network_S3_Short_Number is
      --  'Use short number' (MSG_DRIVER_DATA kind 5, choice 2)
      function Short_Entry return Byte_Array is
         Res : Byte_Array (1 .. 23) := (others => 0);
      begin
         Res (1 .. 2) := (5, 2);
         return Frame (EVC_DMI_Port.MSG_DRIVER_DATA, Res);
      end Short_Entry;
      One_Radio : constant Byte_Array :=
        Frame (EVC_DMI_Port.MSG_DRIVER_DATA, (7, 1));
      --  both systems installed, the stored type T; FRMCS registered or
      --  not, the GSM-R mobile registered or not; the Driver ID, level 2
      --  (S3); the mission with one radio system elected when One, the
      --  mobile's registration then lost when Lose
      procedure To_S3 (T          : EVC_Config.Network_Type_T;
                       FRMCS, One : Boolean;
                       Lose       : Boolean := False) is
      begin
         Auto_Register := False;
         EVC_Config.Set_Radio_For_Test
           ((Sessions => 1, Engine_Id => 76_000,
             Systems => EVC_Config.Both_Systems, Default_Type => T,
             Default_MN => 16#262FFF#, Phones => <>));
         EVC_Test_Modes.Start_E4;
         Give_Radio_Event
           (1, (if FRMCS then FRMCS_Registered else FRMCS_Not_Registered));
         Stand;
         if One then
            Give_Radio_Event (1, Registered);
            Stand;
         end if;
         Send (Text_Entry (0, "1234"));
         Send (Action (11, 5));
         if One then
            Send (One_Radio);
         end if;
         if Lose then
            Give_Radio_Event (1, Registration_Failed);
            Stand;
         end if;
      end To_S3;
   begin
      To_S3 (EVC_Config.FRMCS, FRMCS => True, One => False);
      Send (Short_Entry);
      Check (not EVC_Sessions.SoM_Opening and then Waiting = 0,
             "S3 short number: the type FRMCS, FRMCS alone registered: "
             & "the short number not taken (5.4.3.2 S3: only with the type "
             & "GSM-R or FRMCS+GSM-R and a GSM-R mobile registered)");
      Send (RBC_Entry);
      Check (EVC_Sessions.SoM_Opening,
             "S3 short number: the RBC data entered at the same S3 taken "
             & "(the other options keep S3's gate)");
      To_S3 (EVC_Config.FRMCS_GSMR, FRMCS => False, One => True,
             Lose => True);
      Send (Short_Entry);
      Check (not EVC_Sessions.SoM_Opening,
             "S3 short number: one radio system elected, no mobile "
             & "registered: the short number not taken (5.4.3.2 S3)");
      To_S3 (EVC_Config.FRMCS_GSMR, FRMCS => False, One => True);
      Send (Short_Entry);
      Check (EVC_Sessions.SoM_Opening
             and then ETCS_Variables."=" (R.Info (1).Radio,
                                          ETCS_Variables.NID_RADIO_T'Last),
             "S3 short number: one radio system elected, the GSM-R mobile "
             & "registered: the short number taken, A31 on it");
      Auto_Register := True;
      EVC_Config.Set_Radio_For_Test (EVC_Config.Default_Radio);
   end Scenario_Network_S3_Short_Number;

end EVC_Test_Network;
