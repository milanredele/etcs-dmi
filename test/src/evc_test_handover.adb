--  ETCS on-board (EVC)
--  Phase E5 (e5/handover): the RBC/RBC handover (see the specification).

with ETCS_Message;
with ETCS_Message_Catalogue;
with ETCS_Track_Packets.P42;
with ETCS_Track_Packets.P64;
with ETCS_Track_Packets.P131;
with ETCS_Track_Packets.P15;
with ETCS_Track_Packets.P21;
with ETCS_Track_Packets.P27;
with ETCS_Track_Packets.P74;
with ETCS_Track_Packets.P88;
with ETCS_Track_Packets.P180;
with ETCS_Train_Packets.P0;
with ETCS_Variables;
with EVC_Config;
with EVC_Core;
with EVC_Distances;
with EVC_LS_Display;
with EVC_Modes;
with EVC_Movement_Authority;
with EVC_Position;
with EVC_Ports;           use EVC_Ports;
with EVC_Radio;
with EVC_Radio_Authority;
with EVC_Radio_Info;
with EVC_Sessions;
with EVC_Text_Messages;
with EVC_Track_Description;
with EVC_Train_Data;
with EVC_Stored_Information;
with EVC_Test_Support;    use EVC_Test_Support;
with Sim_Telegrams;
with Interfaces;          use Interfaces;

package body EVC_Test_Handover is

   package MCat renames ETCS_Message_Catalogue;
   package R renames EVC_Radio;
   use type R.Session_State_T;
   use type R.Session_Ref_T;
   use type ETCS_Variables.NID_RBC_T;
   use type MCat.Message_Kind_T;
   use type EVC_Distances.Length_T;

   function Now_T return Unsigned_64 is
     ((Unsigned_64 (EVC_Core.Time_Ms) / 10) mod 2**32);

   function P131 (D_M : Natural; NID_RBC : Natural)
     return ETCS_Track_Packets.P131.Packet_T
   is ((NID_PACKET     => 131,
        Q_DIR          => 2,
        L_PACKET       => 0,
        Q_SCALE        => 1,
        D_RBCTR        => ETCS_Variables.D_RBCTR_T (D_M),
        NID_C          => 5,
        NID_RBC        => ETCS_Variables.NID_RBC_T (NID_RBC),
        NID_RADIO      => 16#0077#,
        Q_SLEEPSESSION => 0));

   function P42 (Q_RBC, NID_RBC : Natural)
     return ETCS_Track_Packets.P42.Packet_T
   is ((NID_PACKET     => 42,
        Q_DIR          => 2,
        L_PACKET       => 0,
        Q_RBC          => ETCS_Variables.Q_RBC_T (Q_RBC),
        NID_C          => 5,
        NID_RBC        => ETCS_Variables.NID_RBC_T (NID_RBC),
        NID_RADIO      => 16#0077#,
        Q_SLEEPSESSION => 0));

   --  Message 24 referred to the group NID_BG (country 123) with packet
   --  131 (D_M metres, NID_RBC) or packet 42 (Q_RBC, NID_RBC)
   function M24 (NID_BG : Natural; Transition : Boolean;
                 N1, N2 : Natural) return Byte_Array
   is
      W  : Writer_T;
      V  : ETCS_Message.Value_Array := (others => 0);
      OK : Boolean;
   begin
      V (3) := Now_T;
      V (5) := 123;
      V (6) := Unsigned_64 (NID_BG);
      Start_Message (W, MCat.Track_M24, V);
      if Transition then
         ETCS_Track_Packets.P131.Encode (P131 (N1, N2), W, OK);
      else
         ETCS_Track_Packets.P42.Encode (P42 (N1, N2), W, OK);
      end if;
      Check (OK, "handover: packet encoded");
      return Message_Bytes (W);
   end M24;

   --  The messages NID sent on session S
   function Sent (NID : Natural; S : Natural) return Natural is
      N : Natural := 0;
   begin
      for I in 1 .. Radio_Outputs loop
         if not Radio_Output (I).Request
           and then Radio_Output (I).Session = S
           and then Radio_Output (I).Kind = NID
         then
            N := N + 1;
         end if;
      end loop;
      return N;
   end Sent;

   --  3.5.3.7 b to e for session S: set up, message 32, 38; the first
   --  session (the Handing Over RBC) acknowledges the Train Data sent
   --  after its message 32 (message 8), as an RBC does before it orders
   --  a handover (4.8.3 [3] rejects the order before); Ack_38 false: the
   --  session established report (159) left unacknowledged
   procedure Establish (S : Natural; Ack_38 : Boolean := True) is
      Values : ETCS_Message.Value_Array := (others => 0);
      M      : ETCS_Message.Message_T;
      St     : ETCS_Message.Status_T;
   begin
      Give_Radio_Event (S, Connection_Set_Up);
      Stand;
      Values (3) := Now_T;
      Values (7) := 48;
      Give_Radio_Message (S, Message_Of (MCat.Track_M32, Values));
      Stand;
      for N in 1 .. Radio_Outputs loop
         Decode_Radio_Message (N, M, St);
         if S = 1 and then ETCS_Message."=" (St, ETCS_Message.Accepted)
           and then M.Kind = MCat.Train_M129
           and then Radio_Output (N).Session = 1
         then
            Values (3) := Now_T;
            Values (7) := M.Values (3);
            Give_Radio_Message (S, Message_Of (MCat.Track_M8, Values));
            Stand;
            exit;
         end if;
      end loop;
      if Ack_38 then
         Values := (others => 0);
         Values (3) := Now_T;
         Values (7) := 0;
         Give_Radio_Message (S, Message_Of (MCat.Track_M38, Values));
         Stand;
      end if;
   end Establish;

   --  A group NID at At_M metres with packet 42 Q_RBC 1 for RBC 300
   procedure Order_Group (NID : Natural; At_M : Integer_64) is
      W  : Writer_T;
      OK : Boolean;
   begin
      Add_Group (Group (NID, At_M));
      ETCS_Track_Packets.P42.Encode (P42 (1, 300), W, OK);
      Finish_Carry (Track_N, 0, W, OK);
   end Order_Group;

   procedure Scenario_Handover_Radio is
      R1, R2 : Natural;
   begin
      Start_X;
      Order_Group (10, 100);
      Add_Group (Group (20, 300));
      EVC_Core.Set_Mode_For_Test (EVC_Modes.M_SR, EVC_Modes.L2);
      Stand;
      Run_X (15_000);
      Establish (1);
      Check (R.Supervising = 1 and then R.Info (1).State = R.Established,
             "handover: the session with the Handing Over RBC 300");

      --  3.15.1.3.1 a), 3.5.3.5.2.1: the order by radio (border 200 m
      --  after the group 10, at 300 m) opens the second session, the
      --  first one kept
      Give_Radio_Message (1, M24 (10, True, 200, 400));
      Stand;
      Check (R.Info (2).State = R.Connecting
             and then R.Info (2).RBC.NID_RBC = 400
             and then R.Info (1).State = R.Established,
             "handover: the order, the session with the Accepting RBC 400 "
             & "set up beside the other (3.15.1.3.1 a, 3.5.3.5.2.1)");
      R1 := EVC_Sessions.Train_Data_Sent;
      Establish (2);
      Check (R.Accepting = 2 and then R.Supervising = 1,
             "handover: the roles, 400 accepting (3.15.1.1.6)");
      Check (EVC_Sessions.Train_Data_Sent = R1 + 1,
             "handover: the Train Data to the Accepting RBC once its "
             & "session is established (3.15.1.3.3)");

      --  3.15.1.3.6, 4.8.2.1 c), 4.8.5.2: kept until the switch
      Give_Radio_Message (2, M24 (10, False, 1, 400));
      Stand;
      Check (EVC_Radio_Authority.Buffered = 1
             and then R.Info (1).State = R.Established,
             "handover: a message of the Accepting RBC stored, its "
             & "session management order kept no effect on the other "
             & "(4.8.5.2, 4.8.3 [14])");

      --  3.15.1.3.4: reports to both while both are connected
      R1 := EVC_Sessions.Position_Reports_Sent;
      Run_X (25_000);
      Stand;
      R2 := EVC_Sessions.Position_Reports_Sent;
      Check (R2 - R1 >= 2 and then (R2 - R1) mod 2 = 0,
             "handover: each report (standstill left and reached, the LRBG "
             & "passed) to both RBCs (3.15.1.3.4), got" & Img (R2 - R1));

      --  3.15.1.3.1 b), 3.15.1.3.5, 3.15.1.3.7, 5.15.1.4: the border
      R2 := EVC_Sessions.Position_Reports_Sent;
      Run_X (32_000);
      Stand;
      Check (EVC_Sessions.Position_Reports_Sent > R2,
             "handover: the border passed by the max safe front end "
             & "reported (3.15.1.3.1 b)");
      Check (R.Supervising = 2 and then R.Accepting = R.No_Session
             and then R.Contact.RBC.NID_RBC = 400
             and then R.Info (1).State = R.Established,
             "handover: 400 supervises, its contact substituted, the "
             & "session with 300 retained (3.15.1.3.5, .7, .8)");
      Check (EVC_Radio_Authority.Buffered = 0,
             "handover: the transition buffer released at the switch "
             & "(4.8.5.2)");

      --  3.15.1.3.5: from 300 only the order to terminate
      Give_Radio_Message (1, M24 (20, False, 0, 300));
      Stand;
      Check (Sent (156, 1) = 1 and then Sent (156, 2) = 0
             and then R.Info (2).State = R.Established,
             "handover: 300 terminates its session, the one with 400 "
             & "goes on (3.15.1.3.5, 3.5.5.1 a)");

      --  3.15.1.3.2.2, 3.15.1.3.2.3: a new order replaces the stored one
      Give_Radio_Message (2, M24 (20, True, 900, 500));
      Stand;
      Give_Radio_Message (2, M24 (20, True, 900, 600));
      Stand;
      Check (R.Info (1).RBC.NID_RBC /= 500
             or else R.Info (1).State /= R.Connecting,
             "handover: the order to 500 replaced by the one to 600 "
             & "(3.15.1.3.2.2)");
   end Scenario_Handover_Radio;

   procedure Scenario_Handover_Balise is
      W  : Writer_T;
      OK : Boolean;
   begin
      EVC_Config.Set_Radio_For_Test ((Sessions => 1, others => <>));
      Start_X;
      Order_Group (10, 100);
      --  Se3765f9b: packet 131 at once and packet 42 for the Accepting
      --  RBC in one group
      Add_Group (Group (20, 300));
      ETCS_Track_Packets.P131.Encode (P131 (0, 400), W, OK);
      ETCS_Track_Packets.P42.Encode (P42 (1, 400), W, OK);
      Finish_Carry (Track_N, 0, W, OK);
      EVC_Core.Set_Mode_For_Test (EVC_Modes.M_SR, EVC_Modes.L2);
      Stand;
      Run_X (15_000);
      Establish (1);
      Run_X (32_000);
      Stand;
      Check (Sent (156, 1) = 0 and then R.Info (1).State = R.Established
             and then R.Info (1).RBC.NID_RBC = 300,
             "handover: 131 and 42 for the Accepting RBC in one group do "
             & "not terminate the session (4.8.3 [14], Se3765f9b)");
      Check (R.Contact.RBC.NID_RBC = 400,
             "handover: an order at once substitutes the contact "
             & "(3.15.1.3.7)");
      --  3.15.1.3.2: one session: the Accepting RBC's after the other
      Give_Radio_Message (1, M24 (20, False, 0, 300));
      Stand;
      Give_Radio_Message (1, Message_Of (MCat.Track_M39,
                                         (3 => Now_T, others => 0)));
      Stand;
      Stand;
      Check (R.Info (1).RBC.NID_RBC = 400
             and then R.Info (1).State /= R.Idle,
             "handover: one session, the one with 400 once the one with "
             & "300 is over (3.15.1.3.2)");
      EVC_Config.Set_Radio_For_Test (EVC_Config.Default_Radio);
      EVC_Core.Initialise;
   end Scenario_Handover_Balise;

   --  Message 24 referred to the group NID_BG with packet 74: a fixed
   --  text from the group on 1000 m, no other condition
   function M24_Text (NID_BG : Natural) return Byte_Array is
      W  : Writer_T;
      V  : ETCS_Message.Value_Array := (others => 0);
      OK : Boolean;
   begin
      V (3) := Now_T;
      V (5) := 123;
      V (6) := Unsigned_64 (NID_BG);
      Start_Message (W, MCat.Track_M24, V);
      ETCS_Track_Packets.P74.Encode
        ((Q_DIR => 2, Q_SCALE => 1, L_TEXTDISPLAY => 1000,
          T_TEXTDISPLAY => 1023,
          M_MODETEXTDISPLAY => 15, M_LEVELTEXTDISPLAY => 4,
          M_MODETEXTDISPLAY_2 => 15, M_LEVELTEXTDISPLAY_2 => 4,
          others => <>), W, OK);
      Check (OK, "handover: packet 74 encoded");
      return Message_Bytes (W);
   end M24_Text;

   --  Message 24 referred to the group NID_BG with packet 180: the LSSMA
   --  display toggle on at once
   function M24_LSSMA (NID_BG : Natural) return Byte_Array is
      W  : Writer_T;
      V  : ETCS_Message.Value_Array := (others => 0);
      OK : Boolean;
   begin
      V (3) := Now_T;
      V (5) := 123;
      V (6) := Unsigned_64 (NID_BG);
      Start_Message (W, MCat.Track_M24, V);
      ETCS_Track_Packets.P180.Encode
        ((Q_DIR => 2, Q_LSSMA => 1, Has_T_LSSMA => True, T_LSSMA => 0,
          others => <>), W, OK);
      Check (OK, "handover: packet 180 encoded");
      return Message_Bytes (W);
   end M24_LSSMA;

   procedure Scenario_Handover_LSSMA is
   begin
      EVC_LS_Display.Clear;
      Start_X;
      Order_Group (10, 100);
      EVC_Core.Set_Mode_For_Test (EVC_Modes.M_SR, EVC_Modes.L2);
      Stand;
      Run_X (15_000);
      Establish (1);
      Give_Radio_Message (1, M24 (10, True, 200, 400));
      Stand;
      Establish (2);
      Give_Radio_Message (2, M24_LSSMA (10));
      Stand;
      Check (EVC_Radio_Authority.Buffered = 1
             and then not EVC_LS_Display.Toggled_On,
             "handover LSSMA: the toggle order of the Accepting RBC held "
             & "(4.8.2.1 c)");
      Run_X (32_000);
      Stand;
      Check (R.Supervising = 2 and then EVC_Radio_Authority.Buffered = 0
             and then not EVC_LS_Display.Toggled_On
             and then not EVC_LS_Display.Order_Pending,
             "handover LSSMA: released at the switch and rejected "
             & "(4.8.2.1 c exception 2)");
      --  the same order from the supervising RBC is taken, in LS (in
      --  SR it needs the LS area of a mode profile of the same message,
      --  4.8.4.2 [9], B093)
      --  (the train leaves LS in the same cycle: no LS area, 4.10
      --  deletes the order again; taken means not filtered)
      SI_Seen := (others => (others => 0));
      EVC_Core.Set_Mode_For_Test (EVC_Modes.M_LS, EVC_Modes.L2);
      Give_Radio_Message (2, M24_LSSMA (10));
      Stand;
      Check (SI_Seen (EVC_Stored_Information.Info_Group,
                      EVC_Stored_Information.Change_Filtered) = 0,
             "handover LSSMA: taken from the supervising RBC");
   end Scenario_Handover_LSSMA;

   --  S776cef6c: a text message of the Accepting RBC before the switch
   procedure Scenario_Handover_Text is
   begin
      Start_X;
      Order_Group (10, 100);
      EVC_Core.Set_Mode_For_Test (EVC_Modes.M_SR, EVC_Modes.L2);
      Stand;
      Run_X (15_000);
      Establish (1);
      Give_Radio_Message (1, M24 (10, True, 200, 400));
      Stand;
      Establish (2);
      Check (R.Accepting = 2, "handover text: 400 accepting");

      --  4.8.2.1 c), 3.15.1.3.6: stored until the switch, not shown
      Give_Radio_Message (2, M24_Text (10));
      Stand;
      Check (EVC_Radio_Authority.Buffered = 1
             and then EVC_Text_Messages.Displayed = 0,
             "handover text: the fixed text of the Accepting RBC stored, "
             & "not shown before the switch (4.8.2.1 c, 3.15.1.3.6)");

      --  3.15.1.3.5, 4.8.5.2, 3.12.3: released at the switch and shown
      Run_X (32_000);
      Stand;
      Check (R.Supervising = 2 and then EVC_Radio_Authority.Buffered = 0
             and then EVC_Text_Messages.Displayed = 1,
             "handover text: released at the switch, the text of 400 "
             & "shown (4.8.5.2, 3.12.3)");
   end Scenario_Handover_Text;

   procedure Scenario_Handover_Deletion is
   begin
      Start_X;
      Order_Group (10, 100);
      Add_Group (Group (20, 300));
      EVC_Core.Set_Mode_For_Test (EVC_Modes.M_SR, EVC_Modes.L2);
      Stand;
      Run_X (15_000);
      Establish (1);
      Give_Radio_Message (1, M24 (10, True, 200, 400));
      Stand;
      Establish (2);
      Run_X (32_000);
      Stand;
      Check (R.Supervising = 2 and then R.Info (1).State = R.Established
             and then EVC_Sessions.Handing_Over_Retained,
             "handover deletion: switched, the contact of 300 retained "
             & "(3.15.1.3.8)");

      --  3.5.3.4 f), 3.15.1.3.8.1: the session with 300 lost and not set
      --  up again in time: a new one with the retained contact, beside
      --  the one with the supervising 400
      Give_Radio_Event (1, Connection_Lost);
      Stand_X (301_000);
      Check (R.Info (1).RBC.NID_RBC = 300
             and then R.Info (1).State /= R.Idle
             and then R.Supervising = 2
             and then R.Info (2).State = R.Established,
             "handover deletion: the Handing Over session set up again with "
             & "the retained contact, the supervising one kept (3.5.3.4 f)");

      --  4.10: entering OS keeps the order (U), entering SR deletes it,
      --  with it the retained contact (3.15.1.3.8 b)
      EVC_Sessions.Mode_Changed (EVC_Modes.M_SR, EVC_Modes.M_OS);
      Check (EVC_Sessions.Handing_Over_Retained,
             "handover deletion: kept when entering OS (4.10)");
      EVC_Sessions.Mode_Changed (EVC_Modes.M_OS, EVC_Modes.M_SR);
      Check (not EVC_Sessions.Handing_Over_Retained
             and then R.Supervising = 2,
             "handover deletion: the retained contact deleted with the "
             & "order when entering SR (4.10, 3.15.1.3.8 b)");
   end Scenario_Handover_Deletion;

   procedure Scenario_Handover_EoM is
   begin
      Start_X;
      Order_Group (10, 100);
      Add_Group (Group (20, 300));
      EVC_Core.Set_Mode_For_Test (EVC_Modes.M_SR, EVC_Modes.L2);
      Stand;
      Run_X (15_000);
      Establish (1);
      Give_Radio_Message (1, M24 (10, True, 200, 400));
      Stand;
      Establish (2);
      Check (R.Supervising = 1 and then R.Accepting = 2,
             "handover EoM: both sessions established");
      --  3.15.1.3.4.1, 5.5.3.1.3: the End of Mission (SR to SB) with
      --  both RBCs; 4.10: the order deleted
      EVC_Sessions.Mode_Changed (EVC_Modes.M_SR, EVC_Modes.M_SB);
      Stand;
      Check (Sent (150, 1) = 1 and then Sent (150, 2) = 1,
             "handover EoM: message 150 to both RBCs (3.15.1.3.4.1), got"
             & Img (Sent (150, 1)) & Img (Sent (150, 2)));
      Check (R.Accepting = R.No_Session,
             "handover EoM: the order deleted when entering SB (4.10)");
   end Scenario_Handover_EoM;

   --  3.5.7.5, 3.5.7.6, 3.5.7.6.1: the indication of the safe radio
   --  connection during a handover whose Accepting RBC is not set up yet
   --  (3150100_02, _07): a status per session, the Handing Over one shown
   --  until the Accepting one is established or the Handing Over one is
   --  over
   procedure Scenario_Handover_Indication is
      use type EVC_Sessions.Indication_T;
      Values : ETCS_Message.Value_Array := (others => 0);
   begin
      Start_X;
      Order_Group (10, 100);
      Add_Group (Group (20, 300));
      EVC_Core.Set_Mode_For_Test (EVC_Modes.M_SR, EVC_Modes.L2);
      Stand;
      Run_X (15_000);
      Establish (1);
      Give_Radio_Message (1, M24 (10, True, 200, 400));
      Stand;
      Run_X (25_000);
      Run_X (32_000);
      Stand;
      Check (R.Info (2).State = R.Connecting and then R.Supervising = 2
             and then EVC_Sessions.Indication = EVC_Sessions.Connection_Up,
             "indication: the border passed, the Accepting RBC not set up: "
             & "the Handing Over RBC's ""Connection Up"" (3.5.7.6 a)");

      --  S6514d681: lost, set up again; 45 s later "Connection Lost"
      Give_Radio_Event (1, Connection_Lost);
      Stand;
      Check (EVC_Sessions.Indication = EVC_Sessions.Connection_Up,
             "indication: the Handing Over RBC's connection lost, set up "
             & "again: ""Connection Up"" while its timer runs (3.5.7.3 b)");
      Sample (0);
      EVC_Core.Tick (45_000);
      Take;
      Check (EVC_Sessions.Indication = EVC_Sessions.Connection_Lost,
             "indication: its timer expires: ""Connection Lost/Set-Up "
             & "failed"" (Table 2 [2], 3.5.7.6.1)");
      Give_Radio_Event (1, Connection_Set_Up);
      Stand;
      Check (EVC_Sessions.Indication = EVC_Sessions.Connection_Up,
             "indication: set up again: ""Connection Up"" (Table 2 [4])");

      --  Se0240012: terminated, released: the Accepting RBC's status
      Give_Radio_Message (1, M24 (20, False, 0, 300));
      Stand;
      Values (3) := Now_T;
      Give_Radio_Message (1, Message_Of (MCat.Track_M39, Values));
      Stand;
      Check (R.Info (1).State = R.Idle
             and then EVC_Sessions.Indication = EVC_Sessions.Connection_Lost,
             "indication: the Handing Over RBC's connection released: the "
             & "Accepting RBC's status, its timer expired, no more "
             & """Connection Up"" (Table 2 [5], 3.5.7.6 b)");
      Establish (2);
      Check (EVC_Sessions.Indication = EVC_Sessions.Connection_Up,
             "indication: the Accepting RBC set up: ""Connection Up"" "
             & "(Table 2 [4])");
   end Scenario_Handover_Indication;

   --  3150100_02: the order to execute at once names the RBC in session
   procedure Scenario_Handover_Same_RBC is
      Values : ETCS_Message.Value_Array := (others => 0);
   begin
      Start_X;
      Order_Group (10, 100);
      Add_Group (Group (20, 300));
      EVC_Core.Set_Mode_For_Test (EVC_Modes.M_SR, EVC_Modes.L2);
      Stand;
      Run_X (15_000);
      Establish (1);
      Give_Radio_Message (1, M24 (10, True, 0, 300));
      Stand;
      Check (R.Info (2).State = R.Idle and then R.Supervising = 1
             and then R.Info (1).State = R.Established
             and then R.Contact.RBC.NID_RBC = 300,
             "same RBC: no second session with the RBC in session "
             & "(3.5.3.4.1), it goes on supervising (3.15.1.3.7)");
      Give_Radio_Message (1, M24 (10, False, 0, 300));
      Stand;
      Check (Sent (156, 1) = 1, "same RBC: terminated by order (3.5.5.1)");
      Values (3) := Now_T;
      Give_Radio_Message (1, Message_Of (MCat.Track_M39, Values));
      Stand;
      Stand;
      Check ((for some S in R.Session_T =>
                R.Info (S).State = R.Connecting
                and then R.Info (S).RBC.NID_RBC = 300),
             "same RBC: terminated and released, the session set up again "
             & "with it (3.5.3.4.2 b)");
   end Scenario_Handover_Same_RBC;

   procedure Scenario_Handover_Ack_Missing is
      Values : ETCS_Message.Value_Array := (others => 0);
   begin
      Start_X;
      Order_Group (10, 100);
      Add_Group (Group (20, 300));
      EVC_Core.Set_Mode_For_Test (EVC_Modes.M_SR, EVC_Modes.L2);
      Stand;
      Run_X (15_000);
      Establish (1);
      Give_Radio_Message (1, M24 (10, True, 200, 400));
      Stand;
      Give_Radio_Event (2, Connection_Set_Up);
      Stand;
      Values (3) := Now_T;
      Values (7) := 48;
      Give_Radio_Message (2, Message_Of (MCat.Track_M32, Values));
      Stand;
      Check (R.Info (2).State = R.Established,
             "ack missing: the Accepting RBC's session, 38 awaited");
      for I in 1 .. 40 loop
         Sample (0);
         EVC_Core.Tick (3_000);
         Take;
      end loop;
      Check (R.Info (1).State = R.Established and then R.Supervising = 1
             and then (for some S in R.Session_T =>
                         R.Info (S).State = R.Connecting
                         and then R.Info (S).RBC.NID_RBC = 400),
             "ack missing: no 38, the Accepting RBC's session set up again "
             & "(3.5.3.7.4.1) beside the supervising one (3.15.1.3.1 a)");
   end Scenario_Handover_Ack_Missing;

   procedure Scenario_Handover_Rear_Repeat is
      N : Natural;
   begin
      Start_X;
      Order_Group (10, 100);
      Add_Group (Group (20, 300));
      EVC_Core.Set_Mode_For_Test (EVC_Modes.M_SR, EVC_Modes.L2);
      Stand;
      Run_X (15_000);
      Establish (1);
      Give_Radio_Message (1, M24 (10, True, 200, 400));
      Stand;
      Establish (2);
      Run_X (32_000);
      Run_X (60_000);
      Stand;
      Check (R.Supervising = 2 and then R.Info (1).State = R.Established,
             "rear repeat: the min safe rear end past the border, the "
             & "Handing Over session kept (3.15.1.3.1 c)");
      N := EVC_Sessions.Position_Reports_Sent;
      for I in 1 .. 70 loop
         Sample (0);
         EVC_Core.Tick (1_000);
         Take;
      end loop;
      Check (EVC_Sessions.Position_Reports_Sent >= N + 3
             and then R.Info (1).State in R.Terminating | R.Idle
             and then R.Info (2).State = R.Established,
             "rear repeat: no order to terminate: the report every 15 s, "
             & "3 times, then the Handing Over session terminated "
             & "(3.15.1.3.9, A.3.1); got" & Img (EVC_Sessions.Position_Reports_Sent - N) & " "
             & R.Session_State_T'Image (R.Info (1).State));
   end Scenario_Handover_Rear_Repeat;

   --  Message 9 (a request to shorten the MA to the group NID_BG) or 18
   --  (the revocation of the emergency stop 3), from country 123
   function M9_Or_18 (Kind : MCat.Known_Message_T; NID_BG : Natural)
     return Byte_Array
   is
      W  : Writer_T;
      V  : ETCS_Message.Value_Array := (others => 0);
      OK : Boolean := True;
   begin
      V (3) := Now_T;
      V (5) := 123;
      V (6) := Unsigned_64 (NID_BG);
      if Kind = MCat.Track_M18 then
         V (7) := 3;
      end if;
      Start_Message (W, Kind, V);
      if Kind = MCat.Track_M9 then
         ETCS_Track_Packets.P15.Encode
           ((Q_DIR => 2, L_ENDSECTION => 50, others => <>), W, OK);
      end if;
      Check (OK, "handover: message 9 encoded");
      return Message_Bytes (W);
   end M9_Or_18;

   procedure Scenario_Handover_Exception_2 is
      R0 : Natural;
   begin
      Start_X;
      Order_Group (10, 100);
      EVC_Core.Set_Mode_For_Test (EVC_Modes.M_SR, EVC_Modes.L2);
      Stand;
      Run_X (15_000);
      Establish (1);
      Give_Radio_Message (1, M24 (10, True, 200, 400));
      Stand;
      Establish (2);
      R0 := EVC_Radio_Authority.Messages_Rejected;
      Give_Radio_Message (2, M9_Or_18 (MCat.Track_M9, 10));
      Stand;
      Check (EVC_Radio_Authority.Buffered = 0
             and then EVC_Radio_Authority.Messages_Rejected = R0 + 1
             and then Sent (138, 2) = 0,
             "handover exception 2: the Accepting RBC's request to shorten "
             & "the MA rejected, not answered (4.8.2.1 c; 3.8.6.1 c): the "
             & "decision of b) only, B011)");
      Give_Radio_Message (2, M9_Or_18 (MCat.Track_M18, 10));
      Stand;
      Check (EVC_Radio_Authority.Buffered = 0
             and then EVC_Radio_Authority.Messages_Rejected = R0 + 2,
             "handover exception 2: the Accepting RBC's revocation of an "
             & "emergency stop rejected (4.8.2.1 c)");
      Run_X (32_000);
      Stand;
      Check (R.Supervising = 2 and then EVC_Radio_Authority.Buffered = 0
             and then EVC_Radio_Authority.Messages_Rejected = R0 + 2
             and then EVC_Radio_Authority.Shortenings_Granted = 0,
             "handover exception 2: nothing of them taken at the switch "
             & "(4.8.2.1 c)");
   end Scenario_Handover_Exception_2;

   --  A message 24 without packets from the RBC of session S
   procedure Give_Plain (S : Natural) is
      V : ETCS_Message.Value_Array := (others => 0);
   begin
      V (3) := Now_T;
      Give_Radio_Message (S, Message_Of (MCat.Track_M24, V));
      Stand;
   end Give_Plain;

   --  Ms of time at standstill
   procedure Wait (Ms : Integer) is
   begin
      Sample (0);
      EVC_Core.Tick (Ms);
      Take;
   end Wait;

   --  In level 2 with T_NVCONTACT 10 s and the reaction train trip, the
   --  session with the Handing Over RBC 300 established, the order to
   --  hand over to 400 at 300 m taken, the session with 400 established
   --  when Accepting
   procedure Setup_Contact (Accepting : Boolean) is
      NV : Sim_Telegrams.T3.Packet_T := Sim_Telegrams.National_Values (123);
   begin
      NV.T_NVCONTACT := 10;
      NV.M_NVCONTACT := 0;
      Start_X;
      Order_Group (10, 100);
      Carry (Track_N, 1, NV);
      Add_Group (Group (20, 300));
      --  4.5.2 Figure 1: the supervision of level 2 in FS (not SR)
      EVC_Core.Set_Mode_For_Test (EVC_Modes.M_FS, EVC_Modes.L2);
      Stand;
      Run_X (15_000);
      Establish (1);
      Give_Radio_Message (1, M24 (10, True, 200, 400));
      Stand;
      if Accepting then
         Establish (2);
      end if;
   end Setup_Contact;

   procedure Scenario_Handover_Contact is
   begin
      --  before the switch: the Handing Over RBC's latest message
      Setup_Contact (Accepting => True);
      Give_Plain (1);
      Wait (6_000);
      Give_Plain (2);
      Check (R.Supervising = 1 and then R.Accepting = 2
             and then not EVC_Sessions.T_NVCONTACT_Trip,
             "handover contact: 6 s after a message of 300, 400 accepting");
      Wait (5_000);
      Check (EVC_Sessions.T_NVCONTACT_Trip,
             "handover contact: 11 s after the Handing Over RBC's latest "
             & "message T_NVCONTACT has passed, the Accepting RBC's of 5 s "
             & "ago does not count (3.16.3.4.1.2)");

      --  after the switch: the Accepting RBC's latest message
      Setup_Contact (Accepting => True);
      Give_Plain (1);
      Give_Plain (2);
      Run_X (32_000);
      Give_Plain (2);
      Check (R.Supervising = 2 and then not EVC_Sessions.T_NVCONTACT_Trip,
             "handover contact: the border passed, 400 supervises");
      Wait (6_000);
      Give_Plain (1);
      Check (not EVC_Sessions.T_NVCONTACT_Trip,
             "handover contact: 6 s after the message of 400");
      Wait (5_000);
      Check (EVC_Sessions.T_NVCONTACT_Trip,
             "handover contact: after the switch the Accepting RBC's "
             & "latest message is compared, 11 s old (3.16.3.4.1.2)");
   end Scenario_Handover_Contact;

   procedure Scenario_Handover_Rear_Border is
      N : Natural;
   begin
      Setup_Contact (Accepting => False);
      Give_Radio_Event (2, Connection_Set_Up);
      Stand;
      Check (R.Being_Established (2) and then R.Info (2).RBC.NID_RBC = 400,
             "handover rear: the session with 400 being established");
      Run_X (32_000);
      Check (R.Being_Established (2),
             "handover rear: the border passed by the front, the session "
             & "with 400 still being established");
      N := EVC_Sessions.Position_Reports_Sent;
      Run_X (60_000);
      Stand;
      Check (R.Supervising = 2 and then R.Being_Established (2)
             and then EVC_Sessions.Position_Reports_Sent > N,
             "handover rear: the min safe rear end past the border, "
             & "reported to 300 (3.15.1.3.1 c): the "
             & "session with 400 being established, supervising since the "
             & "switch, kept (3.5.3.8 f, decision: not the sessions with "
             & "the supervising or accepting role)");
   end Scenario_Handover_Rear_Border;

   --  SUBSET-076 3050300_05: the group 10 at 100 m orders a session with
   --  RBC 300 (packet 42), which never answers; the group 20 at 200 m
   --  orders the transition to RBC 400 at 500 m (packet 131). 3.15.1.1.6:
   --  the order defines the Accepting RBC, a supervising session or not;
   --  3.15.1.3.1 a) the session with 400 set up at once; at the border
   --  the contact is 400's (3.15.1.3.7); 3.5.3.8 f) at the min safe rear
   --  end past the border aborts the set-up with 300, whose area is
   --  left, and keeps the one with 400
   procedure Scenario_Handover_Unanswered_Rear is
      W  : Writer_T;
      OK : Boolean;
   begin
      Start_X;
      Order_Group (10, 100);
      Add_Group (Group (20, 200));
      ETCS_Track_Packets.P131.Encode (P131 (300, 400), W, OK);
      Finish_Carry (Track_N, 0, W, OK);
      EVC_Core.Set_Mode_For_Test (EVC_Modes.M_SR, EVC_Modes.L2);
      Stand;
      Run_X (25_000);
      Stand;
      Check (R.Info (1).RBC.NID_RBC = 300 and then R.Being_Established (1)
             and then R.Info (2).RBC.NID_RBC = 400
             and then R.Being_Established (2) and then R.Accepting = 2,
             "handover unanswered: the set-up with 300 unanswered, the "
             & "session with 400 set up at once and Accepting (3.15.1.1.6, "
             & "3.15.1.3.1 a))");
      Run_X (90_000);
      Stand;
      Check (R.Contact.RBC.NID_RBC = 400 and then R.Info (1).State = R.Idle
             and then R.Being_Established (2) and then R.Supervising = 2,
             "handover unanswered: the min safe rear end past the border, "
             & "the set-up with 300 aborted, the one with 400 kept "
             & "(3.5.3.8 f), 3.15.1.3.7)");
   end Scenario_Handover_Unanswered_Rear;

   --  The min safe rear end of the reported position, cm from the LRBG:
   --  packet 0's D_LRBG less L_DOUBTOVER, less the train length
   function Reported_Rear return Integer_64 is
      P : constant ETCS_Train_Packets.P0.Packet_T :=
        EVC_Position.Position_Report (EVC_Core.Mode, EVC_Modes.L2);
      S : constant Integer_64 :=
        (case Natural (P.Q_SCALE) is
            when 0 => 10, when 1 => 100, when others => 1000);
   begin
      return (Integer_64 (P.D_LRBG) - Integer_64 (P.L_DOUBTOVER)) * S
        - Integer_64 (EVC_Position.Length_Of_Train);
   end Reported_Rear;

   procedure Scenario_Handover_Rear_Report is
      Passed     : Boolean := False;
      Lag, Doubt : Integer_64;
   begin
      Start_X;
      Order_Group (10, 100);
      Add_Group (Group (20, 300));
      EVC_Core.Set_Mode_For_Test (EVC_Modes.M_SR, EVC_Modes.L2);
      Stand;
      Run_X (15_000);
      Establish (1);
      Give_Radio_Message (1, M24 (10, True, 200, 400));
      Stand;
      Establish (2);
      Run_X (32_000);
      Check (R.Supervising = 2 and then R.Info (1).State = R.Established
             and then EVC_Position.Train_Length_Known,
             "rear report: the front past the border at 300 m, 400 "
             & "supervises, the session with 300 kept");

      --  5 m a cycle until the min safe rear end passes the border
      while not Passed and then Train_Cm < 100_000 loop
         Seen := EVC_Position.No_Triggers;
         Run_X (Train_Cm + 500);
         Passed := Seen.Border_Rear;
      end loop;
      Check (Passed and then Sent (136, 1) >= 1 and then Sent (136, 2) >= 1,
             "rear report: in the cycle the min safe rear end passes the "
             & "border, a report to the Handing Over RBC 300 (3.6.5.1.4 e, "
             & "3.15.1.3.1 c) and to 400 (3.15.1.3.4), at"
             & Integer_64'Image (Train_Cm));
      --  the true rear end past the border by at least the confidence
      --  interval; a cycle (5 m) earlier not by that interval plus the
      --  odometer's 2 % of the 200 m between group 10, the border's
      --  reference, and group 20, the LRBG ("min" location item of Table
      --  2a relocated by 3.6.4.2.5 c)
      Lag := Train_Cm - Integer_64 (EVC_Position.Length_Of_Train) - 30_000;
      Doubt := Integer_64 (EVC_Position.Doubt_Over);
      Check (Lag >= Doubt and then Lag - 500 < Doubt + 400
             and then Reported_Rear >= 0,
             "rear report: the min safe rear end past the border at the "
             & "report, the report's own (D_LRBG less L_DOUBTOVER less the "
             & "length from group 20) too; true rear end past by"
             & Integer_64'Image (Lag) & ", the interval"
             & Integer_64'Image (Doubt));
   end Scenario_Handover_Rear_Report;

   --  A.3.5.1 6th bullet with Scenario_Handover_Rear_Report's track (the
   --  border at 300 m, 200 m from group 10, RBC 400 accepting): the max
   --  safe front end passes the border (3.6.5.1.4 k), 3.15.1.3.1 b): the
   --  report to both RBCs, the switch to 400 (3.15.1.3.5)); a roll back
   --  1.5 m in rear of the border (under D_NVROLL) and 5 m forward: no
   --  second crossing, 400 still supervising, the session with 300 kept;
   --  then the min safe rear end passes it (3.6.5.1.4 e), 3.15.1.3.1 c));
   --  a roll back 1.5 m and forward: no second crossing; RBC 300's order
   --  to terminate (3.15.1.3.8 a)): 156 once; a roll back and forward: no
   --  second 156, the session with 300 not established again
   procedure Scenario_Handover_Roll_Back is
      Saved  : constant Unsigned_16 := Speed_Cms;
      Front  : Natural := 0;
      Rear   : Natural := 0;
      Ends   : Natural := 0;
      Opened : Natural := 0;
      X      : Integer_64;

      --  one cycle of Step cm, counting the crossings, the 156 and the
      --  requests to set up a connection to session 1
      procedure Go (Step : Integer_64) is
      begin
         Seen := EVC_Position.No_Triggers;
         Step_X (Step);
         if Seen.Border_Front then
            Front := Front + 1;
         end if;
         if Seen.Border_Rear then
            Rear := Rear + 1;
         end if;
         Ends := Ends + Sent (156, 1);
         for I in 1 .. Radio_Outputs loop
            if Radio_Output (I).Request and then Radio_Output (I).Session = 1
            then
               Opened := Opened + 1;
            end if;
         end loop;
      end Go;

      --  back 1.5 m from X and forward to 5 m past it
      procedure Roll is
      begin
         while Train_Cm > X - 150 loop
            Go (-50);
         end loop;
         while Train_Cm < X + 500 loop
            Go (50);
         end loop;
      end Roll;

      function Image return String is
        (" front" & Front'Image & " rear" & Rear'Image & " 156" & Ends'Image
         & " opened" & Opened'Image & " supervising"
         & R.Session_Ref_T'Image (R.Supervising) & " 300 "
         & R.Session_State_T'Image (R.Info (1).State) & " at"
         & Integer_64'Image (Train_Cm));
   begin
      Speed_Cms := 500;
      Start_X;
      Order_Group (10, 100);
      Add_Group (Group (20, 300));
      EVC_Core.Set_Mode_For_Test (EVC_Modes.M_SR, EVC_Modes.L2);
      Stand;
      Run_X (15_000);
      Establish (1);
      Give_Radio_Message (1, M24 (10, True, 200, 400));
      Stand;
      Establish (2);
      Run_X (25_000);
      while Front = 0 and then Train_Cm < 40_000 loop
         Go (50);
      end loop;
      X := Train_Cm;
      Go (50);
      Check (Front = 1 and then R.Supervising = 2
             and then R.Info (1).State = R.Established
             and then R.Info (2).State = R.Established,
             "handover roll back: the front past the border, 400 "
             & "supervises, the session with 300 kept" & Image);
      Roll;
      Check (Front = 1 and then Rear = 0 and then R.Supervising = 2
             and then R.Info (1).State = R.Established
             and then R.Info (2).State = R.Established,
             "handover roll back: 1.5 m in rear of the border and forward "
             & "again, the crossing neither reverted nor taken twice "
             & "(A.3.5.1 6th bullet)" & Image);
      while Rear = 0 and then Train_Cm < 100_000 loop
         Go (50);
      end loop;
      X := Train_Cm;
      Check (Rear = 1 and then Ends = 0
             and then R.Info (1).State = R.Established,
             "handover roll back: the rear past the border, the session "
             & "with 300 kept until its order" & Image);
      Roll;
      Check (Rear = 1 and then Ends = 0 and then R.Supervising = 2
             and then R.Info (1).State = R.Established,
             "handover roll back: the rear 1.5 m in rear of the border and "
             & "forward again, no second crossing (A.3.5.1 6th bullet)"
             & Image);
      Give_Radio_Message (1, M24 (20, False, 0, 300));
      Go (50);
      Go (50);
      X := Train_Cm;
      Check (Ends = 1 and then R.Info (1).State /= R.Established,
             "handover roll back: RBC 300's order to terminate, 156 "
             & "(3.15.1.3.8 a)" & Image);
      Roll;
      Check (Ends = 1 and then Opened = 0
             and then R.Info (1).State not in R.Established
             and then R.Supervising = 2
             and then R.Info (2).State = R.Established,
             "handover roll back: after the termination a roll back and "
             & "forward, no second 156, the session with 300 not opened "
             & "again (A.3.5.1 6th bullet)" & Image);
      Speed_Cms := Saved;
   end Scenario_Handover_Roll_Back;

   procedure Scenario_Handover_Train_Data_Once is
      use type ETCS_Message.Status_T;
      M      : ETCS_Message.Message_T;
      St     : ETCS_Message.Status_T;
      V      : ETCS_Message.Value_Array := (others => 0);
      Acked  : Boolean := False;
      To_Old : Natural := 0;
      To_New : Natural := 0;
   begin
      Start_X;
      Order_Group (10, 100);
      Add_Group (Group (20, 300));
      EVC_Core.Set_Mode_For_Test (EVC_Modes.M_SR, EVC_Modes.L2);
      Stand;
      Run_X (15_000);
      --  3.5.3.7 b to e for session 1, the Train Data sent after its
      --  message 32 and acknowledged (message 8)
      Give_Radio_Event (1, Connection_Set_Up);
      Stand;
      V (3) := Now_T;
      V (7) := 48;
      Give_Radio_Message (1, Message_Of (MCat.Track_M32, V));
      Stand;
      for C in 1 .. 5 loop
         for N in 1 .. Radio_Outputs loop
            Decode_Radio_Message (N, M, St);
            if St = ETCS_Message.Accepted
              and then M.Kind = MCat.Train_M129
              and then Radio_Output (N).Session = 1
            then
               V (3) := Now_T;
               V (7) := M.Values (3);
               Acked := True;
            end if;
         end loop;
         exit when Acked;
         Stand;
      end loop;
      if Acked then
         Give_Radio_Message (1, Message_Of (MCat.Track_M8, V));
         Stand;
      end if;
      V := (others => 0);
      V (3) := Now_T;
      Give_Radio_Message (1, Message_Of (MCat.Track_M38, V));
      Stand;
      Acked := Acked and then not EVC_Sessions.Train_Data_Awaited;
      Give_Radio_Message (1, M24 (10, True, 200, 400));
      Stand;
      To_New := EVC_Sessions.Train_Data_Sent;
      Establish (2);
      Check (Acked and then R.Accepting = 2 and then R.Supervising = 1
             and then EVC_Sessions.Train_Data_Sent = To_New + 1,
             "handover, Train Data: the 129 to the Accepting RBC once its "
             & "session is established (3.15.1.3.3), none awaited from the "
             & "Handing Over RBC before " & Acked'Image);
      --  no acknowledgement from the Accepting RBC: 45 s, then its
      --  session lost, 30 s more
      To_New := 0;
      for C in 1 .. 750 loop
         if C = 450 then
            Give_Radio_Event (2, Connection_Lost);
         end if;
         Stand;
         To_Old := To_Old + Sent (129, 1);
         To_New := To_New + Sent (129, 2);
      end loop;
      Check (To_Old = 0 and then R.Supervising = 1,
             "handover, Train Data: the Accepting RBC's set not sent to "
             & "the Handing Over RBC, which acknowledged its own "
             & "(3.15.1.3.3, 3.18.3.4), before and after the Accepting "
             & "session's end; 129 to session 1:" & To_Old'Image
             & ", to session 2:" & To_New'Image);
   end Scenario_Handover_Train_Data_Once;

   procedure Scenario_Handover_Order_Again is
      W       : Writer_T;
      OK      : Boolean;
      Passed  : Boolean := False;
      To_Old  : Natural;
      At_Rear : Boolean := False;
   begin
      Start_X;
      Order_Group (10, 100);
      Add_Group (Group (20, 300));
      --  the group past the border: packet 131 D_RBCTR 0 for 400
      Add_Group (Group (25, 310));
      ETCS_Track_Packets.P131.Encode (P131 (0, 400), W, OK);
      Finish_Carry (Track_N, 0, W, OK);
      EVC_Core.Set_Mode_For_Test (EVC_Modes.M_SR, EVC_Modes.L2);
      Stand;
      Run_X (15_000);
      Establish (1);
      Give_Radio_Message (1, M24 (10, True, 200, 400));
      Stand;
      Establish (2);
      Run_X (30_500);
      Check (R.Supervising = 2 and then R.Info (1).State = R.Established,
             "order again: the front past the border at 300 m, 400 "
             & "supervises, the session with 300 kept");
      --  the reports of each 5 m step counted (a step's outputs only)
      To_Old := 0;
      while Train_Cm < 32_000 loop
         Run_X (Train_Cm + 500);
         To_Old := To_Old + Sent (136, 1);
      end loop;
      Check (R.Supervising = 2 and then R.Info (1).State = R.Established
             and then To_Old > 0,
             "order again: group 25 read with the order at once for 400, "
             & "which supervises: the Handing Over session 1 still "
             & "reported to (3.15.1.3.4)");
      --  5 m a cycle until the min safe rear end passes the border
      while not Passed and then Train_Cm < 100_000 loop
         Seen := EVC_Position.No_Triggers;
         Run_X (Train_Cm + 500);
         Passed := Seen.Border_Rear;
         At_Rear := Passed and then Sent (136, 1) > 0;
      end loop;
      Check (Passed and then At_Rear and then R.Info (1).State = R.Established,
             "order again: the min safe rear end past the border, the "
             & "report to the Handing Over RBC 300 (3.15.1.3.1 c), at"
             & Integer_64'Image (Train_Cm) & " " & Passed'Image);
   end Scenario_Handover_Order_Again;

   --  Message 24 referred to the LRBG "unknown" with a fixed text of
   --  no location sub-condition, valid for the directions Q_DIR
   function M24_Text_No_LRBG (Q_DIR : Natural) return Byte_Array is
      W  : Writer_T;
      V  : ETCS_Message.Value_Array := (others => 0);
      OK : Boolean;
   begin
      V (3) := Now_T;
      V (5) := 1023;
      V (6) := 16383;
      Start_Message (W, MCat.Track_M24, V);
      ETCS_Track_Packets.P74.Encode
        ((Q_DIR => ETCS_Variables.Q_DIR_T (Q_DIR), Q_SCALE => 1,
          D_TEXTDISPLAY => 32767, L_TEXTDISPLAY => 32767,
          T_TEXTDISPLAY => 1023,
          M_MODETEXTDISPLAY => 15, M_LEVELTEXTDISPLAY => 4,
          M_MODETEXTDISPLAY_2 => 15, M_LEVELTEXTDISPLAY_2 => 4,
          others => <>), W, OK);
      Check (OK, "handover: packet 74 encoded");
      return Message_Bytes (W);
   end M24_Text_No_LRBG;

   procedure Scenario_Handover_Text_No_LRBG is
   begin
      Start_X;
      Order_Group (10, 100);
      EVC_Core.Set_Mode_For_Test (EVC_Modes.M_SR, EVC_Modes.L2);
      Stand;
      Run_X (15_000);
      Establish (1);
      Give_Radio_Message (1, M24 (10, True, 200, 400));
      Stand;
      Establish (2);
      Give_Radio_Message (2, M24_Text_No_LRBG (1));
      Stand;
      Give_Radio_Message (2, M24_Text_No_LRBG (2));
      Stand;
      Check (R.Accepting = 2 and then EVC_Radio_Authority.Buffered = 2
             and then EVC_Text_Messages.Displayed = 0,
             "handover text, LRBG unknown: the two texts of the Accepting "
             & "RBC stored, not shown before the switch (3.15.1.3.6)");
      Run_X (32_000);
      Stand;
      Check (R.Supervising = 2 and then EVC_Radio_Authority.Buffered = 0
             and then EVC_Text_Messages.Displayed = 1,
             "handover text, LRBG unknown: at the switch the text valid "
             & "for both directions shown, no location needed "
             & "(3.12.3.4.3.1.3), the nominal one rejected (3.6.3.1.4);"
             & EVC_Text_Messages.Displayed'Image);
   end Scenario_Handover_Text_No_LRBG;

   procedure Scenario_Train_Data_Repeats is
      V      : ETCS_Message.Value_Array := (others => 0);
      N      : Natural := 0;
      At_Ms  : array (1 .. 8) of Integer := (others => -1);
      T0     : Integer := 0;
      N0     : Natural;
   begin
      Start_X;
      Order_Group (10, 100);
      EVC_Core.Set_Mode_For_Test (EVC_Modes.M_SR, EVC_Modes.L2);
      Stand;
      Run_X (15_000);
      Give_Radio_Event (1, Connection_Set_Up);
      Stand;
      V (3) := Now_T;
      V (7) := 48;
      N0 := EVC_Sessions.Train_Data_Sent;
      Give_Radio_Message (1, Message_Of (MCat.Track_M32, V));
      T0 := Integer (EVC_Core.Time_Ms);
      --  no message 8: 75 s of 100 ms cycles, the 129s counted with their
      --  time from the message 32
      for C in 1 .. 750 loop
         Stand;
         if C = 2 then
            V := (others => 0);
            V (3) := Now_T;
            Give_Radio_Message (1, Message_Of (MCat.Track_M38, V));
         end if;
         while N < EVC_Sessions.Train_Data_Sent - N0 loop
            N := N + 1;
            if N <= At_Ms'Last then
               At_Ms (N) := Integer (EVC_Core.Time_Ms) - T0;
            end if;
         end loop;
      end loop;
      Check (N = 4 and then R.Info (1).State = R.Established
             and then At_Ms (4) - At_Ms (1) in 44_000 .. 46_000,
             "Train Data unacknowledged: the 129 sent once and repeated "
             & "three times 15 s apart, none after the fourth (A.3.1); "
             & "sendings" & N'Image & " at" & At_Ms (1)'Image
             & At_Ms (2)'Image & At_Ms (3)'Image & At_Ms (4)'Image
             & At_Ms (5)'Image & " "
             & R.Session_State_T'Image (R.Info (1).State));
   end Scenario_Train_Data_Repeats;

   procedure Scenario_Handover_Session_Report is
      V        : ETCS_Message.Value_Array := (others => 0);
      M        : ETCS_Message.Message_T;
      St       : ETCS_Message.Status_T;
      To_1     : Natural := 0;
      To_2     : Natural := 0;
      TD_First : Boolean := False;
      TD_Seen  : Boolean := False;
   begin
      Start_X;
      Order_Group (10, 100);
      Add_Group (Group (20, 300));
      EVC_Core.Set_Mode_For_Test (EVC_Modes.M_SR, EVC_Modes.L2);
      Stand;
      Run_X (15_000);
      Establish (1);
      Give_Radio_Message (1, M24 (10, True, 200, 400));
      Stand;
      Give_Radio_Event (2, Connection_Set_Up);
      Stand;
      V (3) := Now_T;
      V (7) := 48;
      Give_Radio_Message (2, Message_Of (MCat.Track_M32, V));
      --  the cycles of the establishment, the train at standstill
      for C in 1 .. 3 loop
         Stand;
         for N in 1 .. Radio_Outputs loop
            Decode_Radio_Message (N, M, St);
            if ETCS_Message."=" (St, ETCS_Message.Accepted)
              and then Radio_Output (N).Session = 2
            then
               if M.Kind = MCat.Train_M129 then
                  TD_Seen := True;
               elsif M.Kind = MCat.Train_M136 and then To_2 = 0 then
                  TD_First := TD_Seen;
               end if;
            end if;
         end loop;
         To_1 := To_1 + Sent (136, 1);
         To_2 := To_2 + Sent (136, 2);
      end loop;
      Check (R.Accepting = 2 and then R.Info (2).State = R.Established
             and then To_2 = 1 and then To_1 = 1 and then TD_First,
             "session report: the Accepting RBC's session established, "
             & "the position report sent to both RBCs once, after the "
             & "Train Data (3.6.5.1.4 h), 3.15.1.3.3, 3.15.1.3.4); to "
             & "300" & To_1'Image & ", to 400" & To_2'Image
             & ", after the 129 " & TD_First'Image);
   end Scenario_Handover_Session_Report;

   --  The error reports (136 with packet 4) of the last step on session S
   function Errors_To (S : Natural) return Natural is
      M  : ETCS_Message.Message_T;
      St : ETCS_Message.Status_T;
      N4 : Natural := 0;
   begin
      for N in 1 .. Radio_Outputs loop
         Decode_Radio_Message (N, M, St);
         if ETCS_Message."=" (St, ETCS_Message.Accepted)
           and then M.Kind = MCat.Train_M136
           and then Radio_Output (N).Session = S
         then
            for I in 1 .. M.Count loop
               if Natural (M.Index (I).NID) = 4 then
                  N4 := N4 + 1;
               end if;
            end loop;
         end if;
      end loop;
      return N4;
   end Errors_To;

   procedure Scenario_Handover_Error_Report is
      To_1, To_2 : Natural := 0;
   begin
      Start_X;
      Order_Group (10, 100);
      --  group 15 at 200 m, before the border at 300 m: a telegram
      --  missing, unlinked (3.16.2.5.1, M_ERROR 2)
      Add_Group (Group (15, 200));
      Track (Track_N).Skip := 1;
      Track (Track_N).Linked := False;
      Add_Group (Group (20, 300));
      EVC_Core.Set_Mode_For_Test (EVC_Modes.M_SR, EVC_Modes.L2);
      Stand;
      Run_X (15_000);
      Establish (1);
      Give_Radio_Message (1, M24 (10, True, 200, 400));
      Stand;
      Establish (2);
      Check (R.Accepting = 2 and then R.Info (2).State = R.Established,
             "error report to both: connected to both RBCs");
      while Train_Cm < 25_000 loop
         Step_X (500);
         To_1 := To_1 + Errors_To (1);
         To_2 := To_2 + Errors_To (2);
      end loop;
      Check (To_1 = 1 and then To_2 = 1,
             "error report to both: the balise group error reported to "
             & "both RBCs while connected to both (3.6.5.1.4 l), 3.16.4.1, "
             & "3.15.1.3.4); to 300" & To_1'Image & ", to 400" & To_2'Image);
   end Scenario_Handover_Error_Report;

   procedure Scenario_Handover_Message_Error is
      Good : constant Byte_Array := M24 (10, True, 200, 400);
      --  one byte more than its L_MESSAGE says: inconsistent (8.4.4.2.1,
      --  3.16.3.1.1 c), M_ERROR 3
      Bad  : Byte_Array (1 .. Good'Length + 1) := (others => 0);
      To_1, To_2 : Natural;

      procedure Count (From : Natural) is
      begin
         To_1 := 0;
         To_2 := 0;
         Give_Radio_Message (From, Bad);
         for C in 1 .. 4 loop
            Step_X (500);
            To_1 := To_1 + Errors_To (1);
            To_2 := To_2 + Errors_To (2);
         end loop;
      end Count;
   begin
      Bad (1 .. Good'Length) := Good;
      Start_X;
      Order_Group (10, 100);
      Add_Group (Group (20, 300));
      EVC_Core.Set_Mode_For_Test (EVC_Modes.M_SR, EVC_Modes.L2);
      Stand;
      Run_X (15_000);
      Establish (1);
      Give_Radio_Message (1, Good);
      Stand;
      Establish (2);
      Check (R.Accepting = 2 and then R.Info (2).State = R.Established,
             "message error to both: connected to both RBCs");
      Count (2);
      Check (To_1 = 1 and then To_2 = 1,
             "message error to both: the Accepting RBC's inconsistent "
             & "message reported to both RBCs (3.16.3.1.1.2, 3.15.1.3.4); "
             & "to 300" & To_1'Image & ", to 400" & To_2'Image);
      Count (1);
      Check (To_1 = 1 and then To_2 = 1,
             "message error to both: the Handing Over RBC's inconsistent "
             & "message reported to both RBCs (3.16.3.1.1.2, 3.15.1.3.4); "
             & "to 300" & To_1'Image & ", to 400" & To_2'Image);
   end Scenario_Handover_Message_Error;

   --  Message 24 referring to the group NID_BG (country 123) with a
   --  protected level crossing NID_LX (packet 88, A [3] [17] in level 2)
   --  D_LX metres from it
   function M24_LX (NID_BG, NID_LX, D_LX : Natural) return Byte_Array is
      W  : Writer_T;
      V  : ETCS_Message.Value_Array := (others => 0);
      LX : ETCS_Track_Packets.P88.Packet_T;
      OK : Boolean;
   begin
      V (3) := Now_T;
      V (5) := 123;
      V (6) := Unsigned_64 (NID_BG);
      Start_Message (W, MCat.Track_M24, V);
      LX.Q_DIR := 1;
      LX.Q_SCALE := 1;
      LX.NID_LX := ETCS_Variables.NID_LX_T (NID_LX);
      LX.D_LX := ETCS_Variables.D_LX_T (D_LX);
      LX.L_LX := 20;
      LX.Q_LXSTATUS := 0;
      LX.Has_V_LX := False;
      ETCS_Track_Packets.P88.Encode (LX, W, OK);
      Check (OK, "handover: packet 88 encoded");
      return Message_Bytes (W);
   end M24_LX;

   --  The level crossing NID_LX is stored
   function LX_Of (NID_LX : Natural) return Boolean is
     (for some I in 1 .. EVC_Track_Description.Max_LX =>
        EVC_Track_Description.LX_Item (I).Used
        and then Natural (EVC_Track_Description.LX_Item (I).Id) = NID_LX);

   --  The driver enters Train Data at standstill (MSG_DRIVER_DATA kind 2,
   --  DMI Table 40: 200 m, 135 %, 160 km/h, NC_CDTRAIN 130 mm, a passenger
   --  train, not airtight, loading gauge G1) with the axle load category
   --  Axle (M_AXLELOADCAT)
   procedure Enter_Axle_Load (Axle : Byte) is
   begin
      EVC_Core.Handle_Input
        (DMI, Frame (16#41#, (2, 200, 0, 135, 0, 160, 0, 2, 4, 0, Axle, 0,
                              1)));
   end Enter_Axle_Load;

   --  The time stamp of a Train Data message (129) the on-board sent on
   --  session S in the last cycle, as field 7 of the message 8
   --  acknowledging it (Found: one was sent)
   procedure Find_129 (S     : Natural;
                       V     : in out ETCS_Message.Value_Array;
                       Found : out Boolean)
   is
      M  : ETCS_Message.Message_T;
      St : ETCS_Message.Status_T;
   begin
      Found := False;
      for N in 1 .. Radio_Outputs loop
         Decode_Radio_Message (N, M, St);
         if ETCS_Message."=" (St, ETCS_Message.Accepted)
           and then M.Kind = MCat.Train_M129
           and then Radio_Output (N).Session = S
         then
            V (7) := M.Values (3);
            Found := True;
         end if;
      end loop;
   end Find_129;

   procedure Scenario_Handover_TD_Per_Session is
      M     : ETCS_Message.Message_T;
      St    : ETCS_Message.Status_T;
      V     : ETCS_Message.Value_Array := (others => 0);
      Acked : Boolean := False;
   begin
      Start_X;
      Order_Group (10, 100);
      Add_Group (Group (20, 300));
      EVC_Core.Set_Mode_For_Test (EVC_Modes.M_SR, EVC_Modes.L2);
      Stand;
      Run_X (15_000);
      Establish (1);
      Give_Radio_Message (1, M24 (10, True, 200, 400));
      Stand;
      Establish (2);
      Check (R.Accepting = 2 and then EVC_Sessions.Train_Data_Awaited
             and then R.Info (1).TD_Acked and then not R.Info (2).TD_Acked,
             "Train Data per session: the 129 sent to the Accepting RBC "
             & "awaits its 8, the Handing Over RBC acknowledged its own");
      --  the Handing Over RBC's level crossing: taken
      Give_Radio_Message (1, M24_LX (10, 7, 600));
      Stand;
      Check (LX_Of (7),
             "Train Data per session: the Handing Over RBC's level crossing "
             & "taken, its own acknowledgement received (4.8.3 [3])");
      --  the Accepting RBC's, before its message 8: stored until the
      --  switch, rejected there
      Give_Radio_Message (2, M24_LX (10, 8, 600));
      Stand;
      Run_X (32_000);
      Stand;
      Check (R.Supervising = 2 and then not LX_Of (8),
             "Train Data per session: the Accepting RBC's level crossing "
             & "before its message 8 rejected at the switch (4.8.3 [3] "
             & "first bullet, in the ongoing communication session)");
      Give_Radio_Message (2, M24_LX (10, 9, 600));
      Stand;
      Check (not LX_Of (9),
             "Train Data per session: the supervising RBC's level crossing "
             & "before its message 8 rejected (4.8.3 [3])");
      --  its RBC transition order (packet 131), before its message 8:
      --  rejected (4.8.3 [3], the row RBC Transition Order)
      Give_Radio_Message (2, M24 (10, True, 2_000, 500));
      Stand;
      Check (not EVC_Sessions.RBC_Order_Stored,
             "Train Data per session: the supervising RBC's transition "
             & "order before its message 8 rejected (4.8.3 [3])");
      --  the driver changes the axle load category at standstill: its
      --  129 sent again with values other than those the Handing Over RBC
      --  acknowledged (3.18.3.4), then acknowledged
      Enter_Axle_Load (1);
      for C in 1 .. 400 loop
         Stand;
         for N in 1 .. Radio_Outputs loop
            Decode_Radio_Message (N, M, St);
            if ETCS_Message."=" (St, ETCS_Message.Accepted)
              and then M.Kind = MCat.Train_M129
              and then Radio_Output (N).Session = 2
            then
               V (3) := Now_T - 1;
               V (7) := M.Values (3);
               Acked := True;
            end if;
         end loop;
         exit when Acked;
      end loop;
      --  its message 8 and, in the same cycle after it, its transition
      --  order: judged by the acknowledgement just received (the session
      --  of the message, at its reception)
      Give_Radio_Message (2, Message_Of (MCat.Track_M8, V));
      Give_Radio_Message (2, M24 (10, True, 2_000, 500));
      Stand;
      Check (EVC_Sessions.RBC_Order_Stored
             and then Natural (EVC_Train_Data.Categories.Axle_Load) = 1,
             "Train Data per session: the transition order received after "
             & "the message 8 of its session in the same cycle taken, the "
             & "axle load category changed and acknowledged by that 8 "
             & "(4.8.3 [3] second bullet)");
      Give_Radio_Message (2, M24_LX (10, 10, 600));
      Stand;
      Check (Acked and then R.Info (2).TD_Acked and then LX_Of (10),
             "Train Data per session: after the Accepting RBC's message 8 "
             & "its level crossing taken (4.8.3 [3]); acknowledged "
             & Acked'Image);
   end Scenario_Handover_TD_Per_Session;

   procedure Scenario_Handover_TD_Values_Per_RBC is
      V1, V2, V3 : ETCS_Message.Value_Array := (others => 0);
      F1, F2, F3 : Boolean := False;
   begin
      Start_X;
      Order_Group (10, 100);
      Add_Group (Group (20, 300));
      EVC_Core.Set_Mode_For_Test (EVC_Modes.M_SR, EVC_Modes.L2);
      Stand;
      Run_X (15_000);
      --  RBC 300 (session 1) acknowledges the Train Data after its 32,
      --  orders the handover to RBC 400 (session 2), which is sent the
      --  same Train Data after its 32 (3.15.1.3.3) and acknowledges
      --  them (3.5.3.7 b to e for session 2 as Establish, the 8 added)
      Establish (1);
      Give_Radio_Message (1, M24 (10, True, 200, 400));
      Stand;
      Give_Radio_Event (2, Connection_Set_Up);
      Stand;
      V2 (3) := Now_T;
      V2 (7) := 48;
      Give_Radio_Message (2, Message_Of (MCat.Track_M32, V2));
      Stand;
      Find_129 (2, V2, F2);
      V2 (3) := Now_T;
      Give_Radio_Message (2, Message_Of (MCat.Track_M8, V2));
      Stand;
      V2 := (others => 0);
      V2 (3) := Now_T;
      Give_Radio_Message (2, Message_Of (MCat.Track_M38, V2));
      Stand;
      Check (F2 and then R.Supervising = 1 and then R.Accepting = 2
             and then R.Info (1).TD_Acked and then R.Info (2).TD_Acked
             and then not EVC_Sessions.Train_Data_Awaited,
             "Train Data per RBC: both RBCs acknowledged the Train Data "
             & "(3.18.3.4.1, 3.15.1.3.3)");
      --  the axle load category changed at standstill: the changed set
      --  sent to the supervising RBC (3.18.3.4), not acknowledged yet
      Enter_Axle_Load (1);
      Stand;
      Find_129 (1, V1, F1);
      Find_129 (2, V3, F3);
      --  RBC 300's level crossing in the cycle after its 129: rejected
      --  (the set awaited judged at the reception)
      Give_Radio_Message (1, M24_LX (10, 14, 600));
      Stand;
      Check (not LX_Of (14),
             "Train Data per RBC: RBC 300's level crossing received in the "
             & "cycle after the changed set was sent rejected (4.8.3 [3])");
      Check (F1 and then EVC_Sessions.Train_Data_Awaited
             and then Natural (EVC_Train_Data.Categories.Axle_Load) = 1,
             "Train Data per RBC: the changed set sent to RBC 300, its "
             & "acknowledgement awaited");
      --  3.18.3.4 with 3.15.1.3.3: the session with the Accepting RBC is
      --  established too, so it is sent the changed set as well
      Check (F3 and then R.Info (2).TD_Awaited,
             "Train Data per RBC: the changed set sent to RBC 400 too, "
             & "each established session (3.18.3.4), its acknowledgement "
             & "awaited");
      Give_Radio_Message (1, M24_LX (10, 11, 600));
      Stand;
      Check (not LX_Of (11),
             "Train Data per RBC: RBC 300's level crossing rejected, the "
             & "changed values it was sent not acknowledged (4.8.3 [3] "
             & "second bullet)");
      --  each set acknowledged by its own 8: RBC 400's first
      V3 (3) := Now_T;
      Give_Radio_Message (2, Message_Of (MCat.Track_M8, V3));
      Stand;
      Check (not R.Info (2).TD_Awaited and then R.Info (1).TD_Awaited,
             "Train Data per RBC: RBC 400's 8 acknowledges the set it was "
             & "sent, RBC 300's still awaited (3.18.3.4.1 per session)");
      --  RBC 400's level crossing, stored for the switch (the transition
      --  buffer), taken there: it acknowledged the values it was sent
      Give_Radio_Message (2, M24_LX (10, 12, 600));
      Stand;
      V1 (3) := Now_T;
      Give_Radio_Message (1, Message_Of (MCat.Track_M8, V1));
      Stand;
      Check (not R.Info (1).TD_Awaited
             and then not EVC_Sessions.Train_Data_Awaited,
             "Train Data per RBC: RBC 300's 8 acknowledges its set, none "
             & "awaited");
      Run_X (32_000);
      Stand;
      Check (R.Supervising = 2 and then LX_Of (12)
             and then not R.Info (2).TD_Awaited,
             "Train Data per RBC: RBC 400's level crossing taken at the "
             & "switch: RBC 400 acknowledged the changed values it was "
             & "sent (4.8.3 [3] per RBC)");
   end Scenario_Handover_TD_Values_Per_RBC;

   --  A.3.5.1 6th bullet over a relocation (3.6.4.2.5 a)): the group 10
   --  at 100 m (RBC 300's order, packet 42) links the group 20 at 300 m
   --  (Q_LOCACC 12 m), RBC 300 orders the handover to RBC 400 with the
   --  border 320 m from the group 10; from 150 m the odometer over-reads
   --  by 2 % without a confidence interval of its own, so the max safe
   --  front end passes the border (3.6.5.1.4 k), 3.15.1.3.1 b)) before
   --  the group 20 is read 6 m late, whose reading puts it back in rear of
   --  the border; forward over the border again: the crossing neither
   --  reverted nor taken twice, 400 still supervising, both sessions kept
   procedure Scenario_Handover_Relocated is
      Saved : constant Unsigned_16 := Speed_Cms;
      Front : Natural := 0;
      W     : Writer_T;
      OK    : Boolean;

      function SOLR_Group return Natural is
        (Natural (EVC_Position.SOLR.Id.NID_BG));

      --  the max safe front end in cm from the group 10 as the position
      --  report gives it (D_LRBG + L_DOUBTOVER), the group 20 counted at
      --  its linked 300 m
      function Max_Front_From_10 return Integer_64 is
         P : constant ETCS_Train_Packets.P0.Packet_T :=
           EVC_Position.Position_Report (EVC_Core.Mode, EVC_Modes.L2);
         S : constant Integer_64 :=
           (case Natural (P.Q_SCALE) is
               when 0 => 10, when 1 => 100, when others => 1000);
      begin
         return (Integer_64 (P.D_LRBG) + Integer_64 (P.L_DOUBTOVER)) * S
           + (if SOLR_Group = 20 then 30_000 else 0);
      end Max_Front_From_10;

      --  one cycle of 50 cm, counting the crossings by the front
      procedure Go is
      begin
         Seen := EVC_Position.No_Triggers;
         Step_X (50);
         if Seen.Border_Front then
            Front := Front + 1;
         end if;
      end Go;

      function Image return String is
        (" front" & Front'Image & " group" & SOLR_Group'Image
         & " max front" & Integer_64'Image (Max_Front_From_10)
         & " cm, supervising" & R.Session_Ref_T'Image (R.Supervising)
         & " 300 " & R.Session_State_T'Image (R.Info (1).State)
         & " 400 " & R.Session_State_T'Image (R.Info (2).State));
   begin
      Speed_Cms := 500;
      Start_X;
      Add_Group (With_Links (Group (10, 100),
                             Link_To ((1 => 300), (1 => 20), Locacc => 12)));
      ETCS_Track_Packets.P42.Encode (P42 (1, 300), W, OK);
      Finish_Carry (Track_N, 0, W, OK);
      Add_Group (Group (20, 400));
      EVC_Core.Set_Mode_For_Test (EVC_Modes.M_SR, EVC_Modes.L2);
      Stand;
      Run_X (15_000);
      Establish (1);
      Give_Radio_Message (1, M24 (10, True, 320, 400));
      Stand;
      Establish (2);
      Error_Per_Mille := 20;
      Bound_Per_Mille := 0;
      while Front = 0 and then SOLR_Group /= 20 and then Train_Cm < 41_000
      loop
         Go;
      end loop;
      Check (Front = 1 and then SOLR_Group = 10
             and then Max_Front_From_10 >= 32_000,
             "handover relocated: the max safe front end past the border "
             & "before the group 20 is read" & Image);
      while SOLR_Group /= 20 and then Train_Cm < 41_000 loop
         Go;
      end loop;
      Check (SOLR_Group = 20 and then Max_Front_From_10 < 32_000
             and then Front = 1 and then R.Supervising = 2
             and then R.Info (1).State = R.Established
             and then R.Info (2).State = R.Established,
             "handover relocated: the relocation on the group 20 puts the "
             & "max safe front end in rear of the border (3.6.4.2.5 a)), "
             & "the switch to 400 (3.15.1.3.5) not reverted, the session "
             & "with 300 kept (A.3.5.1 6th bullet)" & Image);
      while Train_Cm < 43_000 loop
         Go;
      end loop;
      Check (Max_Front_From_10 > 32_000 and then Front = 1
             and then R.Supervising = 2
             and then R.Info (1).State = R.Established
             and then R.Info (2).State = R.Established,
             "handover relocated: forward over the border again, no second "
             & "crossing (A.3.5.1 6th bullet)" & Image);
      Error_Per_Mille := 0;
      Bound_Per_Mille := 20;
      Speed_Cms := Saved;
   end Scenario_Handover_Relocated;

   procedure Scenario_Handover_Deleted_Border is
      Rear : Boolean := False;
   begin
      Setup_Contact (Accepting => False);
      Give_Radio_Event (2, Connection_Set_Up);
      Stand;
      Check (R.Being_Established (2) and then R.Info (2).RBC.NID_RBC = 400
             and then R.Accepting = 2
             and then EVC_Position.Report_Location_To_Go (True)
                        < EVC_Distances.Max_Cm,
             "handover deleted border: the order to 400 at 300 m taken, its "
             & "session being established (3.15.1.3.1 a)");
      --  4.10: entering SR deletes the order, with it its border
      EVC_Sessions.Mode_Changed (EVC_Modes.M_FS, EVC_Modes.M_SR);
      Stand;
      Check (R.Accepting = R.No_Session
             and then EVC_Position.Report_Location_To_Go (True)
                        = EVC_Distances.Max_Cm
             and then EVC_Position.Report_Location_To_Go (False)
                        = EVC_Distances.Max_Cm,
             "handover deleted border: the order deleted (4.10), no border "
             & "left to report (3.15.1.3.1 b, c)");
      --  5 m a cycle to 1000 m, well past the old border with the rear end
      while Train_Cm < 100_000 loop
         Seen := EVC_Position.No_Triggers;
         Run_X (Train_Cm + 500);
         Rear := Rear or else Seen.Border_Rear or else Seen.Border_Front;
      end loop;
      Check (not Rear,
             "handover deleted border: past the old border location no "
             & "border passed (3.15.1.3.1 b, c)");
      Check (R.Being_Established (2) and then R.Info (2).RBC.NID_RBC = 400,
             "handover deleted border: the session being established not "
             & "aborted at the old border location (3.5.3.8 f)");
   end Scenario_Handover_Deleted_Border;

   procedure Scenario_Handover_TD_Late_Ack is
      V1, V2, V3 : ETCS_Message.Value_Array := (others => 0);
      F1, F2, F3 : Boolean := False;
   begin
      Start_X;
      Order_Group (10, 100);
      Add_Group (Group (20, 300));
      EVC_Core.Set_Mode_For_Test (EVC_Modes.M_SR, EVC_Modes.L2);
      Stand;
      Run_X (15_000);
      Establish (1);
      Give_Radio_Message (1, M24 (10, True, 200, 400));
      Stand;
      Give_Radio_Event (2, Connection_Set_Up);
      Stand;
      V2 (3) := Now_T;
      V2 (7) := 48;
      Give_Radio_Message (2, Message_Of (MCat.Track_M32, V2));
      Stand;
      Find_129 (2, V2, F2);
      V2 (3) := Now_T;
      Give_Radio_Message (2, Message_Of (MCat.Track_M8, V2));
      Stand;
      V2 := (others => 0);
      V2 (3) := Now_T;
      Give_Radio_Message (2, Message_Of (MCat.Track_M38, V2));
      Stand;
      --  the changed set sent to both RBCs (3.18.3.4), acknowledged by
      --  RBC 400 only before the switch
      Enter_Axle_Load (1);
      Stand;
      Find_129 (1, V1, F1);
      Find_129 (2, V3, F3);
      V3 (3) := Now_T;
      Give_Radio_Message (2, Message_Of (MCat.Track_M8, V3));
      Stand;
      Check (F1 and then F3 and then R.Info (1).TD_Awaited
             and then not R.Info (2).TD_Awaited,
             "TD late ack: the changed set acknowledged by RBC 400, RBC "
             & "300's acknowledgement awaited (3.18.3.4.1)");
      Run_X (32_000);
      Stand;
      Check (R.Supervising = 2 and then R.Info (1).State = R.Established,
             "TD late ack: RBC 400 supervises, the session with RBC 300 "
             & "retained (3.15.1.3.5, 3.15.1.3.8)");
      --  RBC 300's 8 after the switch, then its level crossing
      V1 (3) := Now_T;
      Give_Radio_Message (1, Message_Of (MCat.Track_M8, V1));
      Stand;
      Give_Radio_Message (1, M24_LX (20, 15, 600));
      Stand;
      Check (not LX_Of (15),
             "TD late ack: RBC 300's level crossing after the switch "
             & "rejected, only a disconnection order accepted from the "
             & "Handing Over RBC (3.15.1.3.5)");
      Give_Radio_Message (2, M24_LX (20, 16, 600));
      Stand;
      Check (LX_Of (16),
             "TD late ack: RBC 400's level crossing taken, it acknowledged "
             & "the set it was sent (4.8.3 [3])");
      Give_Radio_Message (1, M24 (20, False, 0, 300));
      Stand;
      Check (Sent (156, 1) = 1 and then R.Info (2).State = R.Established,
             "TD late ack: RBC 300's order to terminate taken (3.15.1.3.5, "
             & "3.5.5.1 a))");
   end Scenario_Handover_TD_Late_Ack;

   procedure Scenario_Handover_Deleted_Border_TSR is
      W  : Writer_T;
      V  : ETCS_Message.Value_Array := (others => 0);
      P  : ETCS_Track_Packets.P64.Packet_T;
      OK : Boolean;
   begin
      Setup_Contact (Accepting => False);
      Give_Radio_Event (2, Connection_Set_Up);
      Stand;
      --  RBC 300's message 24 with packet 64 (3.11.5.12)
      V (3) := Now_T;
      V (5) := 123;
      V (6) := 10;
      Start_Message (W, MCat.Track_M24, V);
      P.Q_DIR := 1;
      ETCS_Track_Packets.P64.Encode (P, W, OK);
      Give_Radio_Message (1, Message_Bytes (W));
      Stand;
      Check (OK and then EVC_Radio_Info.TSR_Inhibited
             and then R.Accepting = 2,
             "deleted border TSR: the inhibition of revocable TSRs from "
             & "RBC 300 stored (3.11.5.12), the order to 400 at 300 m "
             & "taken (3.15.1.3.1 a)");
      --  10 m a cycle, then 1 m, up to less than a cycle's run before
      --  the border
      while EVC_Position.Report_Location_To_Go (True) > 1_100
        and then Train_Cm < 40_000
      loop
         Run_X (Train_Cm + 1_000);
      end loop;
      while EVC_Position.Report_Location_To_Go (True) > 100
        and then Train_Cm < 40_000
      loop
         Run_X (Train_Cm + 100);
      end loop;
      --  4.10: entering TR deletes the order, not the inhibition; the
      --  max safe front end passes the old border in the next cycle
      EVC_Sessions.Mode_Changed (EVC_Modes.M_FS, EVC_Modes.M_TR);
      Seen := EVC_Position.No_Triggers;
      Run_X (Train_Cm + 100);
      Check (R.Accepting = R.No_Session
             and then EVC_Radio_Info.TSR_Inhibited,
             "deleted border TSR: the max safe front end past the border "
             & "of the deleted order in the next cycle, the inhibition "
             & "kept (3.11.5.14: no RBC/RBC handover any more)");
   end Scenario_Handover_Deleted_Border_TSR;

   --  SR level 2, the session with RBC 300 set up at 150 m, its session
   --  established report (159) never acknowledged; an order to switch to
   --  RBC 400 at 300 m (message 24); 159 repeated, then the session with
   --  300 terminated by 3.5.3.7.4.1; the train run past the border with
   --  its min safe rear end while 156 is repeated
   procedure Scenario_Handover_Pending_Rear is
      Opened : Boolean := False;
   begin
      Start_X;
      Order_Group (10, 100);
      Add_Group (Group (20, 300));
      EVC_Core.Set_Mode_For_Test (EVC_Modes.M_SR, EVC_Modes.L2);
      Stand;
      Run_X (15_000);
      Establish (1, Ack_38 => False);
      Give_Radio_Message (1, M24 (10, True, 200, 400));
      Stand;
      Check (R.Info (1).State = R.Established
             and then (for some S in R.Session_T =>
                         R.Info (S).RBC.NID_RBC = 400
                         and then R.Being_Established (S)),
             "pending rear: 159 to 300 unacknowledged, the session with "
             & "the Accepting RBC 400 being established (3.15.1.3.1 a)");
      for I in 1 .. 2 loop
         Sample (0);
         EVC_Core.Tick (15_000);
         Take;
      end loop;
      Check (R.Info (1).State = R.Terminating,
             "pending rear: 159 repeated and still unacknowledged: the "
             & "session with 300 terminated (3.5.3.7.4.1)");
      Run_X (60_000);
      Check (R.Info (1).State = R.Terminating,
             "pending rear: the min safe rear end past the RBC/RBC border, "
             & "156 to 300 still repeated (3.5.5.3.1)");
      for I in 1 .. 8 loop
         Sample (0);
         EVC_Core.Tick (15_000);
         Take;
         Opened := Opened or else
           (for some S in R.Session_T =>
              R.Info (S).RBC.NID_RBC = 300
              and then R.Being_Established (S));
      end loop;
      Check (not Opened,
             "pending rear: after the termination no session with 300 "
             & "set up again (3.5.3.8 f), 3.5.3.7.4.1)");
   end Scenario_Handover_Pending_Rear;

   --  SR level 2, the session with RBC 300 set up at 150 m, its session
   --  established report (159) never acknowledged, then terminated by
   --  3.5.3.7.4.1; while 156 is repeated, a group at 160 m orders the
   --  switch to RBC 400 at 500 m (packet 131)
   procedure Scenario_Handover_Pending_Accepting is
      W         : Writer_T;
      OK        : Boolean;
      Again     : Boolean := False;
      Ended_400 : Boolean := False;
   begin
      Start_X;
      Order_Group (10, 100);
      Add_Group (Group (20, 160));
      ETCS_Track_Packets.P131.Encode (P131 (500, 400), W, OK);
      Finish_Carry (Track_N, 0, W, OK);
      EVC_Core.Set_Mode_For_Test (EVC_Modes.M_SR, EVC_Modes.L2);
      Stand;
      Run_X (15_000);
      Establish (1, Ack_38 => False);
      for I in 1 .. 2 loop
         Sample (0);
         EVC_Core.Tick (15_000);
         Take;
      end loop;
      Check (R.Info (1).State = R.Terminating,
             "pending accepting: 159 repeated and still unacknowledged: "
             & "the session with 300 terminated (3.5.3.7.4.1)");
      Run_X (17_000);
      Check (R.Info (1).State = R.Terminating
             and then (for some S in R.Session_T =>
                         R.Info (S).RBC.NID_RBC = 400
                         and then R.Being_Established (S)),
             "pending accepting: the order to switch to RBC 400 taken, its "
             & "session being established (3.15.1.3.1 a)), 156 to 300 still "
             & "repeated");
      for I in 1 .. 8 loop
         Sample (0);
         EVC_Core.Tick (15_000);
         Take;
         Again := Again or else
           (for some S in R.Session_T =>
              R.Info (S).RBC.NID_RBC = 300
              and then R.Being_Established (S));
         Ended_400 := Ended_400 or else
           not (for some S in R.Session_T =>
                  R.Info (S).RBC.NID_RBC = 400
                  and then R.Being_Established (S));
      end loop;
      Check (Again and then not Ended_400,
             "pending accepting: after the termination the session with "
             & "300 set up again (3.5.3.7.4.1) beside the Accepting RBC's, "
             & "an order to an Accepting RBC aborting nothing (3.5.3.8 e))");
   end Scenario_Handover_Pending_Accepting;

   --  Message 3 of RBC 300 (LRBG 10): an MA of one section of Length_M
   --  metres, with Transition packet 131 to RBC 400 at Border_M metres
   function M3_Order (Length_M, Border_M : Natural; Transition : Boolean)
     return Byte_Array
   is
      W      : Writer_T;
      V      : ETCS_Message.Value_Array := (others => 0);
      OK     : Boolean;
      All_OK : Boolean;
   begin
      V (3) := Now_T;
      V (5) := 123;
      V (6) := 10;
      Start_Message (W, MCat.Track_M3, V);
      ETCS_Track_Packets.P15.Encode
        ((Q_DIR => 1, Q_SCALE => 1,
          L_ENDSECTION => ETCS_Variables.L_ENDSECTION_T (Length_M),
          others => <>), W, OK);
      All_OK := OK;
      ETCS_Track_Packets.P21.Encode (Grad ((1 => (0, 0))), W, OK);
      All_OK := All_OK and then OK;
      ETCS_Track_Packets.P27.Encode (SSP ((1 => (0, 100, False))), W, OK);
      All_OK := All_OK and then OK;
      if Transition then
         ETCS_Track_Packets.P131.Encode (P131 (Border_M, 400), W, OK);
         All_OK := All_OK and then OK;
      end if;
      Check (All_OK, "handover shortened: message 3 encoded");
      return Message_Bytes (W);
   end M3_Order;

   procedure Scenario_Handover_Shortened_Repeat is
      function Order_Kept return Boolean is
        (R.Accepting = 2 and then R.Info (2).RBC.NID_RBC = 400
         and then EVC_Position.Report_Location_To_Go (True)
                    < EVC_Distances.Max_Cm);
      --  The EOA of the stored MA (cm from the start), -1 without one
      function EOA return Integer_64 is
        (if EVC_Movement_Authority.MA.Present
            and then EVC_Movement_Authority.MA.Count > 0
         then Est (EVC_Movement_Authority.MA.Sections
                     (EVC_Movement_Authority.MA.Count).Finish)
         else -1);
   begin
      Start_X;
      Order_Group (10, 100);
      Add_Group (Group (20, 300));
      EVC_Core.Set_Mode_For_Test (EVC_Modes.M_FS, EVC_Modes.L2);
      Stand;
      Run_X (15_000);
      Establish (1);
      Give_Radio_Message (1, M3_Order (1_500, 1_200, True));
      Stand;
      Establish (2);
      Check (Order_Kept,
             "handover shortened: the MA to 1600 m and the order to 400 at "
             & "1300 m taken, the session with 400 accepting (3.15.1.3.1 a)");
      --  the MA shortened to 700 m, in rear of the border, the order
      --  repeated: A.3.4 [1] deletes the order stored before the message,
      --  not the message's own (3.8.5.1.5)
      Give_Radio_Message (1, M3_Order (600, 1_200, True));
      Stand;
      Check (EOA = 70_000,
             "handover shortened: the MA shortened to 700 m, got"
             & EOA'Image);
      Check (Order_Kept,
             "handover shortened: the message's own order kept, its border "
             & "and the Accepting RBC (A.3.4 [1], 3.8.5.1.5), got"
             & R.Accepting'Image
             & EVC_Position.Report_Location_To_Go (True)'Image);
      Give_Radio_Message (1, M3_Order (1_500, 0, False));
      Stand;
      while Train_Cm < 150_000 loop
         Run_X (Train_Cm + 1_000);
      end loop;
      Stand;
      Check (R.Supervising = 2 and then R.Contact.RBC.NID_RBC = 400,
             "handover shortened: the handover performed at the border of "
             & "the kept order (3.15.1.3.1 b), 3.15.1.3.5)");
   end Scenario_Handover_Shortened_Repeat;

end EVC_Test_Handover;
