--  ETCS on-board (EVC)
--  Phase E5, the session and link half (see the specification).

with ETCS_Message;
with EVC_System_Version;
with ETCS_Message_Catalogue;
with ETCS_Track_Packets.P2;
with ETCS_Track_Packets.P15;
with ETCS_Track_Packets.P42;
with ETCS_Track_Packets.P45;
with ETCS_Track_Packets.P80;
with ETCS_Track_Packets.P180;
with ETCS_Track_Packets.P58;
with ETCS_Track_Packets.P74;
with ETCS_Track_Packets.P131;
with ETCS_Track_Packets.P133;
with ETCS_Track_Packets.P140;
with ETCS_Track_Packets.P143;
with EVC_Acceptance;
with ETCS_Train_Packets.P5;
with ETCS_Train_Packets.P11;
with ETCS_Bits;
with ETCS_Variables;
with DMI_Protocol;
with EVC_Config;
with EVC_DMI_Port;
with EVC_Core;
with EVC_Levels;
with EVC_Mission;
with EVC_National_Values;
with EVC_LS_Display;
with EVC_Modes;
with EVC_Position;
with EVC_Train_Data;
with EVC_Distances;
with EVC_Procedures;
with EVC_Ports;           use EVC_Ports;
with EVC_Radio;
with EVC_Radio_Authority;
with EVC_Sessions;
with EVC_SDM;
with EVC_Movement_Authority;
with EVC_Text_Messages;
with EVC_Track_Conditions;
with EVC_Odometry;
with EVC_VBC;
with EVC_Test_Modes;
with EVC_Test_Levels;
with EVC_Test_Authority;
with EVC_Test_Support;    use EVC_Test_Support;
with Interfaces;          use Interfaces;
with Sim_Telegrams;
with ETCS_Catalogue;
with ETCS_Language_Random;
with ETCS_Track_Packets.P72_V2_0;
with EVC_Received;
with EVC_Level_Sessions;

package body EVC_Test_Sessions is

   use type EVC_Bytes.Byte_Array;

   package MCat renames ETCS_Message_Catalogue;
   package R renames EVC_Radio;
   package TP42 renames ETCS_Track_Packets.P42;
   use type ETCS_Message.Status_T;
   use type ETCS_Message_Catalogue.Message_Kind_T;
   use type EVC_Modes.Mode_T;
   use type EVC_SDM.Status_T;
   use type EVC_Position.Status_T;
   use type R.Session_State_T;
   use type R.Session_Ref_T;
   use type R.Session_Info_T;
   use type R.RBC_Id_T;
   use type ETCS_Variables.NID_RBC_T;
   use type ETCS_Variables.NID_RADIO_T;
   use type ETCS_Variables.M_VERSION_T;
   use type ETCS_Variables.NID_PACKET_T;

   function Now_T (D : Unsigned_64 := 0) return Unsigned_64
     renames Radio_Now;
   function Msg (Kind : MCat.Known_Message_T;
                 T    : Unsigned_64;
                 Ack  : Unsigned_64 := 0;
                 I    : Positive := 5;
                 V    : Unsigned_64 := 0) return Byte_Array
     renames Radio_Msg;
   function Is_Message (N : Positive; NID : Natural; S : Natural := 1)
     return Boolean renames Is_Radio_Message;
   procedure Order_Group (NID : Natural; At_M : Integer_64;
                          Q_RBC : Natural; NID_RBC : Natural)
     renames Order_Session_Group;
   procedure Establish (S        : Natural;
                        V        : Unsigned_64 := 48;
                        Identity : Boolean := False;
                        NID_C    : Natural := 0;
                        NID_RBC  : Natural := 0)
     renames Establish_Session;
   procedure Error_Reports (From  : Natural;
                            Count : out Natural;
                            Error : out Natural)
     renames Balise_Error_Reports;

   --  The N-th RTM output is the request Code (1 set-up, 2 release)
   function Is_Request (N : Positive; Code : Natural; S : Natural := 1)
     return Boolean
   is (N <= Radio_Outputs
       and then Radio_Output (N).Request
       and then Radio_Output (N).Session = S
       and then Radio_Output (N).Kind = Code);

   --  The RBC acknowledges (message 8, 8.7.4) the Train Data of the
   --  N-th RTM output (129 or 157) on S: its second T_TRAIN is theirs
   procedure Ack_Train_Data (N : Positive; S : Natural := 1) is
      M  : ETCS_Message.Message_T;
      St : ETCS_Message.Status_T;
   begin
      Decode_Radio_Message (N, M, St);
      --  8.7.4 field 6, the catalogue's seventh value (NID_LRBG is
      --  NID_C and NID_BG)
      Give_Radio_Message (S, Msg (MCat.Track_M8, Now_T, 0, 7, M.Values (3)));
      Stand;
   end Ack_Train_Data;

   --  The radio byte of the MSG_STATUS of the last cycle (3.5.7.1: 0 no
   --  connection, 1 up, 2 lost / set-up failed), 16#FF# when none
   function Radio_Byte return Natural is
     (if Find_DMI (EVC_DMI_Port.MSG_STATUS) = 0 then 16#FF#
      else Byte_At (Find_DMI (EVC_DMI_Port.MSG_STATUS), 7));

   --  A MSG_SYSTEM_STATUS of catalogue entry E, event Ev (0 start, 1
   --  end) in the last cycle
   function Status_Shown (E, Ev : Natural) return Boolean is
     (for some I in 1 .. Rec_Count =>
        Recs (I).Port = DMI and then Rec_Length (I) = 7
        and then Byte_At (I, 1) = 16#0C#
        and then Byte_At (I, 6) = E and then Byte_At (I, 7) = Ev);

   --  The catalogue entries the session half reports repeat
   --  DMI_Protocol (static: the comparison is known at compile time)
   pragma Warnings (Off, "condition is always*");
   procedure Check_Catalogue is
   begin
      Check (EVC_DMI_Port.SS_Trackside_Not_Compatible
               = DMI_Protocol.SS_Trackside_Not_Compatible
             and then EVC_DMI_Port.SS_Communication_Error_Trip
                        = DMI_Protocol.SS_Communication_Error_Trip
             and then EVC_DMI_Port.SS_Communication_Error_Brake
                        = DMI_Protocol.SS_Communication_Error_Brake,
             "session: the catalogue entries 4, 5, 15 as dmi_protocol.ads");
   end Check_Catalogue;
   pragma Warnings (On, "condition is always*");

   procedure Scenario_Session_Establish is
      M      : ETCS_Message.Message_T;
      St     : ETCS_Message.Status_T;
      Taken  : Natural;
   begin
      Start_X;
      Order_Group (10, 100, Q_RBC => 1, NID_RBC => 300);
      Order_Group (20, 300, Q_RBC => 0, NID_RBC => 300);
      Run_X (15_000);
      Check (R.Info (1).State = R.Connecting
             and then R.Info (1).RBC = (NID_C => 5, NID_RBC => 300)
             and then R.Info (1).Radio = 16#0077#
             and then R.Info (2).State = R.Idle
             and then R.Contact.Known and then R.Contact.Valid
             and then R.Contact.RBC.NID_RBC = 300,
             "session: a balise group orders a session (3.5.3.4 b), the "
             & "safe radio connection requested (3.5.3.7 a), the RBC "
             & "contact stored (4.10.1.4.2 b)");

      Give_Radio_Event (1, Set_Up_Failed);
      Stand;
      Check (Radio_Outputs = 1 and then Is_Request (1, 1)
             and then Request_Byte (1, 3) = 300 mod 256,
             "session: the set-up failed, requested again at once "
             & "(3.5.3.7 a)");

      Give_Radio_Event (1, Connection_Set_Up);
      Stand;
      Check (Radio_Outputs = 1 and then Is_Message (1, 155)
             and then R.Info (1).State = R.Initiating,
             "session: connection set up, message 155 (3.5.3.7 b)");

      Give_Radio_Message (1, Msg (MCat.Track_M32, Now_T, 0, 7, 48));
      Stand;
      Decode_Radio_Message (1, M, St);
      Check (Radio_Outputs = 3 and then Is_Message (1, 159)
             and then St = ETCS_Message.Accepted and then M.Count = 1
             and then R.Info (1).State = R.Established
             and then R.Info (1).Version = 48
             and then R.Supervising = 1 and then R.In_Communication,
             "session: the system version 3.0, established, message 159 "
             & "with packet 2 (3.5.3.7 d), the supervising RBC");
      Decode_Radio_Message (2, M, St);
      Check (Is_Message (2, 129) and then St = ETCS_Message.Accepted
             and then M.Count = 2
             and then not R.Train_Data_Acknowledged,
             "session: the session established with valid Train Data: "
             & "message 129 with packets 0 and 11 (3.18.3.4)");
      Decode_Radio_Message (3, M, St);
      Check (Is_Message (3, 136) and then St = ETCS_Message.Accepted
             and then M.Count = 1,
             "session: the session established, a position report "
             & "(3.6.5.1.4 h)");
      Ack_Train_Data (2);
      Check (R.Train_Data_Acknowledged and then Radio_Outputs = 0,
             "session: the Train Data acknowledged by message 8 "
             & "(3.18.3.4.1)");

      --  3.5.3.7.4: no acknowledgement within 15 s: 159 once again
      Sample (0);
      EVC_Core.Tick (15_000);
      Take;
      Check (Radio_Outputs = 1 and then Is_Message (1, 159),
             "session: 159 repeated after 15 s without 38 (3.5.3.7.4)");
      Give_Radio_Message (1, Msg (MCat.Track_M38, Now_T));
      Stand;
      Sample (0);
      EVC_Core.Tick (15_000);
      Take;
      Check (Radio_Outputs = 0 and then R.Info (1).State = R.Established,
             "session: acknowledged by 38, nothing more (3.5.3.7 e)");

      --  3.16.3.3.3: time stamps; 3.16.3.5: the acknowledgement 146
      Taken := EVC_Radio_Authority.Messages_Taken;
      Give_Radio_Message (1, Msg (MCat.Track_M24, Now_T (5), Ack => 1));
      Give_Radio_Message (1, Msg (MCat.Track_M24, Now_T (5), Ack => 1));
      Give_Radio_Message (1, Msg (MCat.Track_M24, Now_T (4), Ack => 1));
      Stand;
      Decode_Radio_Message (1, M, St);
      Check (EVC_Radio_Authority.Messages_Taken = Taken + 1
             and then Radio_Outputs = 2 and then Is_Message (1, 146)
             and then Is_Message (2, 136)
             and then St = ETCS_Message.Accepted
             and then M.Values (5) = Now_T (5) - 10,
             "session: a message not newer than the last is ignored "
             & "(3.16.3.3.3), the one taken acknowledged by 146 with its "
             & "time stamp (3.16.3.5), the rejection reported by 136 "
             & "(3.16.3.1.1.2)");

      --  3.5.5: terminated by order of a balise group
      Run_X (35_000);
      Check (R.Info (1).State = R.Terminating,
             "session: a balise group orders the termination, 156 sent "
             & "(3.5.5.1 a, 3.5.5.2 a)");
      Sample (0);
      EVC_Core.Tick (15_000);
      Take;
      Check (Radio_Outputs = 1 and then Is_Message (1, 156),
             "session: 156 repeated after 15 s (3.5.5.3.1)");
      Taken := EVC_Radio_Authority.Messages_Taken;
      Give_Radio_Message (1, Msg (MCat.Track_M24, Now_T (1)));
      Give_Radio_Message (1, Msg (MCat.Track_M39, Now_T (2)));
      Stand;
      Check (EVC_Radio_Authority.Messages_Taken = Taken
             and then Radio_Outputs = 1 and then Is_Request (1, 2)
             and then R.Info (1) = R.No_Info
             and then R.Supervising = R.No_Session,
             "session: after 156 only 39 is taken (3.5.5.6); terminated, "
             & "the connection released (3.5.5.2 c)");
   end Scenario_Session_Establish;

   procedure Scenario_Session_Lost_Version is
   begin
      EVC_Config.Set_Radio_For_Test ((Sessions => 1, others => <>));
      Start_X;
      Order_Group (10, 100, Q_RBC => 1, NID_RBC => 300);
      Order_Group (20, 300, Q_RBC => 1, NID_RBC => 301);
      Run_X (15_000);
      Establish (1);
      Check (R.Sessions = 1 and then R.Info (1).State = R.Established,
             "session: one session by configuration, established");

      --  3.5.4: lost, set up again at once, kept 5 minutes
      Give_Radio_Event (1, Connection_Lost);
      Stand;
      Check (R.Info (1).State = R.Connection_Lost
             and then R.Established (1)
             and then Radio_Outputs = 1 and then Is_Request (1, 1),
             "session: the connection lost, the session kept, set-up "
             & "requested (3.5.4.1, 3.5.4.2)");
      Give_Radio_Event (1, Connection_Set_Up);
      Stand;
      Check (R.Info (1).State = R.Established and then Radio_Outputs = 1
             and then Is_Message (1, 129),
             "session: set up again within the session (3.5.4.3), the "
             & "Train Data not acknowledged sent again (3.18.3.4.2)");
      Give_Radio_Event (1, Connection_Lost);
      Stand;
      Sample (0);
      EVC_Core.Tick (300_000);
      Take;
      Check (R.Info (1).State = R.Connecting
             and then Radio_Outputs = 2 and then Is_Request (1, 2)
             and then Is_Request (2, 1),
             "session: not set up within 5 minutes: terminated "
             & "(3.5.4.2.1) and a new one established (3.5.3.4 f)");

      --  3.5.3.7 d): no compatible version (X = 4, above the envelope
      --  1 .. 3 of 6.4.2, EVC_System_Version)
      Establish (1, V => 64);
      Check (Radio_Outputs = 2 and then Is_Message (1, 154)
             and then Is_Message (2, 156)
             and then R.Info (1).State = R.Terminating,
             "session: version 4.0 not compatible: 154, then terminated "
             & "(156) (3.5.3.7 d)");
      Check (Status_Shown (EVC_DMI_Port.SS_Trackside_Not_Compatible, 0),
             "session: the driver informed: ""Trackside not compatible"" "
             & "(3.5.3.7 d) second bullet, DMI entry 15)");
      --  SUBSET-027 4.2.4.23: the message shown is recorded in the same
      --  cycle, SYSTEM_STATUS_MESSAGE Bit09 (the view's event 123)
      Check (JRU_Field (123, 0, 31) = 2 ** 8,
             "session: Trackside not compatible recorded, message 23 "
             & "SYSTEM_STATUS_MESSAGE Bit09 (SUBSET-027 4.2.4.23)");
      Give_Radio_Message (1, Msg (MCat.Track_M39, Now_T (1)));
      Stand;
      Check (R.Info (1).State = R.Idle and then Is_Request (1, 2),
             "session: terminated, released (3.5.5.2 c)");

      --  3.5.3.5.2, 3.5.3.5.2.1: with one session, an order for another
      --  RBC terminates the session first
      Run_X (35_000);
      Check (R.Info (1).State = R.Connecting
             and then R.Info (1).RBC.NID_RBC = 301,
             "session: ordered with RBC 301");
      Establish (1);
      Order_Group (30, 400, Q_RBC => 1, NID_RBC => 302);
      Run_X (45_000);
      Check (R.Info (1).State = R.Terminating
             and then R.Info (1).RBC.NID_RBC = 301
             and then R.Info (2).State = R.Idle,
             "session: one session: the order for RBC 302 terminates the "
             & "one with 301 first (3.5.3.5.2)");
      Give_Radio_Message (1, Msg (MCat.Track_M39, Now_T (1)));
      Stand;
      Check (R.Info (1).State = R.Connecting
             and then R.Info (1).RBC.NID_RBC = 302
             and then Is_Request (1, 2) and then Is_Request (2, 1),
             "session: then the one with 302 (3.5.3.5.2.1)");
      EVC_Config.Set_Radio_For_Test (EVC_Config.Default_Radio);
      EVC_Core.Initialise;
   end Scenario_Session_Lost_Version;

   procedure Scenario_Session_NVCONTACT is
      NV : Sim_Telegrams.T3.Packet_T := Sim_Telegrams.National_Values (123);
   begin
      Start_X;
      NV.T_NVCONTACT := 10;   -- s
      NV.M_NVCONTACT := 0;    -- train trip
      Order_Group (10, 100, Q_RBC => 1, NID_RBC => 300);
      Carry (Track_N, 1, NV);
      Run_X (15_000);
      Establish (1);
      --  4.5.2 Figure 1: the supervision of level 2
      EVC_Core.Set_Mode_For_Test (EVC_Modes.M_FS, EVC_Modes.L2);
      Stand;
      Check (R.In_Communication and then not EVC_Sessions.T_NVCONTACT_Trip
             and then EVC_Core.Mode = EVC_Modes.M_FS,
             "link: in communication, T_NVCONTACT 10 s not passed");
      Sample (0);
      EVC_Core.Tick (11_000);
      Take;
      Check (EVC_Sessions.T_NVCONTACT_Trip
             and then EVC_Core.Mode = EVC_Modes.M_TR,
             "link: no message for more than T_NVCONTACT, reaction train "
             & "trip: TR (3.16.3.4.1, 4.6.3 [41])");
      Collect;
      Check (JRU_Last (13, 2) = 5,
             "link: the reaction recorded, JRU record 13 with M_ERROR 5, "
             & "safe radio connection error (SUBSET-027 4.2.4.13)");
      Check (EVC_Procedures."=" (EVC_Procedures.Trip_Reason,
                                 EVC_Procedures.Communication_Lost)
             and then Status_Shown (EVC_DMI_Port.SS_Communication_Error_Trip,
                                    0),
             "link: the driver informed: ""Communication error"", the "
             & "reason of the trip (3.16.3.4.4, 4.4.13.1.3, DMI entry 5)");
      Sample (0);
      EVC_Core.Tick (60_000);
      Take;
      --  in TR the function is inactive (4.5.2 Figure 1, 4.5.2.1), its
      --  3.16.3.4.3 with it ("for all reactions": B7227)
      Check (R.Info (1).State = R.Established,
             "link: 60 s later in TR the connection not released, the "
             & "supervision inactive there (4.5.2 Figure 1); state "
             & R.Info (1).State'Image);
      Give_Radio_Event (1, Connection_Set_Up);
      Give_Radio_Message (1, Msg (MCat.Track_M24, Now_T (1)));
      Stand;
      Check (R.Info (1).State = R.Established
             and then not EVC_Sessions.T_NVCONTACT_Trip,
             "link: set up again, a new message: supervised again");
   end Scenario_Session_NVCONTACT;

   --  3.16.3.4.2 b): the reaction "apply service brake", its indication
   --  (3.16.3.4.4) and its release (3.14.1.7, 3.16.3.4.5 a)
   procedure Scenario_Session_NVCONTACT_Brake is
      NV     : Sim_Telegrams.T3.Packet_T :=
        Sim_Telegrams.National_Values (123);
      Starts : constant Natural :=
        SS_Seen (EVC_DMI_Port.SS_Communication_Error_Brake);
      Ended  : Boolean := False;
   begin
      Start_X;
      NV.T_NVCONTACT := 5;    -- s
      NV.M_NVCONTACT := 1;    -- service brake
      Order_Group (10, 100, Q_RBC => 1, NID_RBC => 300);
      Carry (Track_N, 1, NV);
      Run_X (15_000);
      Establish (1);
      --  4.5.2 Figure 1: the supervision of level 2
      EVC_Core.Set_Mode_For_Test (EVC_Modes.M_FS, EVC_Modes.L2);
      Run_X (30_000, 200);    -- 7.5 s at 72 km/h
      Check (EVC_Sessions.Service_Brake
             and then not EVC_Sessions.T_NVCONTACT_Trip
             and then Last_Brake = Natural (EVC_DMI_Port.Brake_Applied)
             and then SS_Seen (EVC_DMI_Port.SS_Communication_Error_Brake)
                        = Starts + 1,
             "link: T_NVCONTACT passed while running, reaction service "
             & "brake (3.16.3.4.2 b), the driver informed (3.16.3.4.4, "
             & "DMI entry 4)");
      --  3.16.3.4.2 b), 3.13.10.2.3: the cycle's TIU command carries it,
      --  as the service brake or, without its interface, the emergency
      --  brake
      Check ((if EVC_Config.Service_Brake_Interface
              then Last_TIU mod 4 = Integer (TIU_SBC)
              else Last_TIU mod 2 = Integer (TIU_EBC)),
             "link: the T_NVCONTACT service brake on the TIU command, TIU"
             & Integer'Image (Last_TIU));
      --  4.12.1.2 Table, "Check safe radio connection (T_NVCONTACT)"
      EVC_Sessions.Revoke_Contact_Brake (EVC_Modes.M_FS);
      Check (EVC_Sessions.Service_Brake,
             "4.12.1.2 b): the T_NVCONTACT brake maintained entering FS");
      EVC_Sessions.Revoke_Contact_Brake (EVC_Modes.M_UN);
      Check (not EVC_Sessions.Service_Brake,
             "4.12.1.2 a): the T_NVCONTACT brake revoked entering UN");
      Give_Radio_Message (1, Msg (MCat.Track_M24, Now_T (1)));
      Stand;
      Check (not EVC_Sessions.Service_Brake
             and then Status_Shown
                        (EVC_DMI_Port.SS_Communication_Error_Brake, 1),
             "link: a new message releases the service brake (3.14.1.7), "
             & "its indication ends");
      Run_X (45_000, 200);
      Check (EVC_Sessions.Service_Brake,
             "link: T_NVCONTACT passed again: the service brake");
      for K in 1 .. 30 loop
         Stand;
         Ended := Ended
           or else Status_Shown (EVC_DMI_Port.SS_Communication_Error_Brake,
                                 1);
         exit when not EVC_Sessions.Service_Brake;
      end loop;
      Check (not EVC_Sessions.Service_Brake and then Ended
             and then EVC_Core.Mode /= EVC_Modes.M_TR,
             "link: released at standstill (3.14.1.7, 3.16.3.4.5 a)");
   end Scenario_Session_NVCONTACT_Brake;

   --  3.5.7: the indication of the safe radio connection (Tables 1, 2)
   procedure Scenario_Session_Indication is
      use type EVC_Sessions.Indication_T;
   begin
      Check_Catalogue;
      Start_X;
      Order_Group (10, 100, Q_RBC => 1, NID_RBC => 300);
      Order_Group (20, 300, Q_RBC => 0, NID_RBC => 300);
      Order_Group (30, 500, Q_RBC => 1, NID_RBC => 301);
      Order_Group (40, 700, Q_RBC => 0, NID_RBC => 301);
      Run_X (15_000);
      --  MSG_STATUS is sent when a field changes (EVC_Core.Send_Status)
      Check (EVC_Sessions.Indication = EVC_Sessions.No_Connection
             and then Radio_Byte in 0 | 16#FF#,
             "indication: set-up requested: ""No Connection"" (3.5.7.1)");
      Give_Radio_Event (1, Set_Up_Failed);
      Stand;
      Sample (0);
      EVC_Core.Tick (45_000);
      Take;
      Check (EVC_Sessions.Indication = EVC_Sessions.Connection_Lost
             and then Radio_Byte = 2,
             "indication: not set up within the connection status timer "
             & "(45 s, A.3.1): ""Connection Lost/Set-Up failed"" (3.5.7.3, "
             & "Table 2 [2])");
      Give_Radio_Event (1, Connection_Set_Up);
      Stand;
      Check (EVC_Sessions.Indication = EVC_Sessions.Connection_Up
             and then Radio_Byte = 1,
             "indication: set up: ""Connection Up"" (Table 2 [4])");
      Give_Radio_Message (1, Msg (MCat.Track_M32, Now_T, 0, 7, 48));
      Stand;
      Give_Radio_Message (1, Msg (MCat.Track_M38, Now_T));
      Stand;
      Give_Radio_Event (1, Connection_Lost);
      Stand;
      Check (EVC_Sessions.Indication = EVC_Sessions.Connection_Up
             and then Is_Request (1, 1),
             "indication: lost, set up again: still ""Connection Up"" "
             & "while the timer runs (3.5.7.2.1, 3.5.7.3 b)");
      Sample (0);
      EVC_Core.Tick (45_000);
      Take;
      Check (EVC_Sessions.Indication = EVC_Sessions.Connection_Lost
             and then Radio_Byte = 2,
             "indication: the timer expires: ""Connection Lost/Set-Up "
             & "failed"" (Table 2 [2])");
      Give_Radio_Event (1, Connection_Set_Up);
      Stand;
      Check (EVC_Sessions.Indication = EVC_Sessions.Connection_Up,
             "indication: set up again: ""Connection Up""");
      Run_X (35_000);
      Give_Radio_Message (1, Msg (MCat.Track_M39, Now_T (1)));
      Stand;
      Check (EVC_Sessions.Indication = EVC_Sessions.No_Connection
             and then Radio_Byte = 0,
             "indication: terminated and released: ""No Connection"" "
             & "(Table 2 [5])");
      Run_X (55_000);
      Sample (0);
      EVC_Core.Tick (45_000);
      Take;
      Check (EVC_Sessions.Indication = EVC_Sessions.Connection_Lost
             and then R.Info (1).State = R.Connecting,
             "indication: a new session not set up in 45 s: ""Connection "
             & "Lost/Set-Up failed""");
      Run_X (75_000);
      Check (EVC_Sessions.Indication = EVC_Sessions.No_Connection
             and then R.Info (1).State = R.Idle,
             "indication: the requests stopped, no start of mission: "
             & """No Connection"" (3.5.7.4, Table 2 [3])");
   end Scenario_Session_Indication;

   --  3.5.4.4, 3.5.7.5 Table 2 [7], 3.12.1.2.1.5 (e5/onboard-misc, B271):
   --  the connection lost while the engine overlaps an announced radio
   --  hole: "No Connection" and no attempt to set it up again before the
   --  engine has left the hole, then the attempts as in 3.5.4.2
   procedure Scenario_Session_Radio_Hole is
      use type EVC_Sessions.Indication_T;
      C   : T68.Packet_T;
      Any : Boolean := False;

      function Requested return Boolean is
        (for some N in 1 .. Radio_Outputs => Is_Request (N, 1));

      --  Steps of 10 m, Any: a set-up request on the way
      procedure Go (Steps : Natural) is
      begin
         Any := False;
         for I in 1 .. Steps loop
            Step_X (1000);
            Any := Any or else Requested;
         end loop;
      end Go;
   begin
      Start_X;
      Order_Group (10, 100, Q_RBC => 1, NID_RBC => 300);
      --  the group at 200 m announces a radio hole from 300 m to 500 m
      Add_Group (Group (20, 200));
      C.Q_DIR := 2;
      C.Q_SCALE := 1;
      C.Q_TRACKINIT := 0;
      C.Has_D_TRACKCOND := True;
      C.D_TRACKCOND := 100;
      C.L_TRACKCOND := 200;
      C.M_TRACKCOND := 4;
      Carry (Track_N, 0, C);
      Run_X (15_000);
      Establish (1);
      Check (EVC_Sessions.Indication = EVC_Sessions.Connection_Up
             and then not EVC_Track_Conditions.Engine_In_Radio_Hole,
             "radio hole: the session set up before the hole");
      Run_X (35_000);
      Check (EVC_Track_Conditions.Engine_In_Radio_Hole
             and then EVC_Sessions.Indication = EVC_Sessions.Connection_Up,
             "radio hole: the engine overlaps the announced radio hole "
             & "(3.12.1.2.1.5), the connection still up");
      Give_Radio_Event (1, Connection_Lost);
      Stand;
      Check (EVC_Sessions.Indication = EVC_Sessions.No_Connection
             and then R.Info (1).State = R.Connection_Lost
             and then not Requested,
             "radio hole: the connection lost in it: ""No Connection"" "
             & "(Table 2 [7]), no attempt to set it up again (3.5.4.4)");
      Go (14);
      Check (not Any and then EVC_Track_Conditions.Engine_In_Radio_Hole,
             "radio hole: no attempt while the engine overlaps it");
      Go (4);
      Check (Any and then not EVC_Track_Conditions.Engine_In_Radio_Hole,
             "radio hole: set up again once the engine has left it "
             & "(3.5.4.4)");
      Give_Radio_Event (1, Connection_Set_Up);
      Stand;
      Check (EVC_Sessions.Indication = EVC_Sessions.Connection_Up
             and then R.Info (1).State = R.Established,
             "radio hole: the connection up again (Table 2 [4])");
   end Scenario_Session_Radio_Hole;

   ---------------------------------------------------------------------
   --  Phase 2 (e5/session-3): the level 2 start and end of mission
   ---------------------------------------------------------------------

   --  The DMI's frames (dmi_protocol.ads): a driver action, a text entry
   --  (kind 0 driver ID, 1 train running number), the Train Data of
   --  Table 40 (kind 2), the RBC data (kind 5: choice, RBC ID u32, the
   --  phone number's length and 16 digits)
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

   function Train_Entry return Byte_Array is
     (Frame (EVC_DMI_Port.MSG_DRIVER_DATA,
             Byte_Array'(1 => 2) & U16 (200) & U16 (135) & U16 (160)
             & Byte_Array'(1 => 2) & U16 (4) & Byte_Array'(0, 0, 1)));

   function RBC_Entry (Choice : Natural; Id : Unsigned_32; Phone : String)
     return Byte_Array
   is
      Res : Byte_Array (1 .. 23) := (others => 0);
   begin
      Res (1) := 5;
      Res (2) := Byte (Choice);
      Res (3) := Byte (Id and 255);
      Res (4) := Byte (Shift_Right (Id, 8) and 255);
      Res (5) := Byte (Shift_Right (Id, 16) and 255);
      Res (6) := Byte (Shift_Right (Id, 24));
      Res (7) := Byte (Phone'Length);
      for I in Phone'Range loop
         Res (8 + I - Phone'First) := Character'Pos (Phone (I));
      end loop;
      return Frame (EVC_DMI_Port.MSG_DRIVER_DATA, Res);
   end RBC_Entry;

   procedure Send (Bytes : Byte_Array) is
   begin
      Input (DMI, Bytes);
      Stand;
   end Send;

   --  The byte K (dmi_protocol.ads order from 1) of the MSG_ONBOARD of the
   --  last cycle: 6 data, 7 session, 8 rbc, 12 waiting, 14 radio
   function Onboard_Byte (K : Positive) return Natural is
     (if Find_DMI (EVC_DMI_Port.MSG_ONBOARD) = 0 then 16#FF#
      else Byte_At (Find_DMI (EVC_DMI_Port.MSG_ONBOARD), K));

   --  The RTM output that is the message NID (0: none)
   function Output_Of (NID : Natural) return Natural is
   begin
      for N in 1 .. Radio_Outputs loop
         if Is_Message (N, NID) then
            return N;
         end if;
      end loop;
      return 0;
   end Output_Of;

   --  A level 2 start of mission up to the driver's RBC contact (S1, S2,
   --  S3), one session
   procedure SoM_To_S3 is
   begin
      EVC_Config.Set_Radio_For_Test ((Sessions => 1, Engine_Id => 76_000, others => <>));
      EVC_Test_Modes.Start_E4;
      Send (Text_Entry (0, "1234"));
      Send (Action (11, 5));
      Send (RBC_Entry (0, 5 * 16_384 + 300, "0077"));
   end SoM_To_S3;

   --  e5/registration: the radio networks (3.5.6) in a level 2 start of
   --  mission, one session, the mobile answering by hand
   function Request_Of (Code : Natural) return Boolean is
     (for some N in 1 .. Radio_Outputs => Is_Request (N, Code));

   procedure Scenario_Session_Registration is
      use type ETCS_Variables.NID_MN_T;
      use type EVC_Config.Network_Type_T;
   begin
      Auto_Register := False;
      EVC_Config.Set_Radio_For_Test
        ((Sessions => 1, Engine_Id => 76_000, others => <>));
      EVC_Test_Modes.Start_E4;
      Check (R.Network.NID_MN = 0 and then not R.Network.Registered
             and then R.Network.Net_Type = EVC_Config.GSMR
             and then Onboard_Byte (14) = 3 + 4 * 3,
             "registration: at power-up ordered to the default network "
             & "(3.5.6.1 a, 3.5.6.3), the type the configured default "
             & "(3.5.6.4); MSG_ONBOARD radio: GSM-R, both systems, none "
             & "registered");
      --  A31 by D7 with the RBC contact known (the RBC data of S3 are
      --  offered only while registered, 5.4.3.2 S3): the level 2 by
      --  balise in SB, the Driver ID entered
      Add_Group (Group (10, 20));
      Run_X (5_000, 100);
      Stand;
      Send (Action (11, 5));
      R.Set_Contact ((Known => True, Valid => True,
                      RBC   => (NID_C => 5, NID_RBC => 300),
                      Radio => 16#0077#));
      Send (Text_Entry (0, "1234"));
      Check (R.Info (1).State = R.Connecting and then not Request_Of (1)
             and then Onboard_Byte (12) = 1,
             "registration: no mobile registered, no set-up request "
             & "(3.5.6.7 d); the start of mission waits (5.4.3.2 S4, "
             & "MSG_ONBOARD waiting 1)");
      Give_Radio_Event (1, Registration_Failed);
      Stand;
      Check (Status_Shown (EVC_DMI_Port.SS_GSMR_Registration_Failed, 0)
             and then not Request_Of (1),
             "registration: failed, the driver informed (5.4.3.2 A29 / "
             & "A42), still no set-up (3.5.6.7)");
      Give_Radio_Event (1, Registered);
      Stand;
      Check (Request_Of (1) and then Onboard_Byte (12) = 2
             and then Onboard_Byte (14) = 3 + 4 * 3 + 32 + 128,
             "registration: registered, the order kept is executed "
             & "(3.5.6.7; 5.4.3.2 S4 E6 -> A31); radio bit5");
      --  3.5.6.1 b), 3.18.4.3.6.1 b), 3.18.4.3.6.3 b): the driver's
      --  GSM-R network
      Send (Text_Entry (4, "262"));
      Check (R.Info (1).State /= R.Connecting
             and then R.Contact.Known and then not R.Contact.Valid
             and then R.Network.NID_MN = 16#262FFF#
             and then Onboard_Byte (15) = 2,
             "registration: the driver selects network 262: the session "
             & "terminated, the contact invalid, radio_wait 2 "
             & "(3.18.4.3.6.1 b, 3.18.4.3.6.3 b)");
      for I in 1 .. 30 loop
         exit when Request_Of (3);
         Stand;
      end loop;
      Check (Request_Of (3),
             "registration: ordered to 262 once the session is over "
             & "(3.5.6.1 b, 3.18.4.3.6.2)");
      Give_Radio_Event (1, Registered);
      Stand;
      Check (Onboard_Byte (15) = 0,
             "registration: done, radio_wait 0");
      --  3.18.4.3.6, DMI 11.3.15 / 11.3.16: the type and one system
      Send (Frame (EVC_DMI_Port.MSG_DRIVER_DATA, (6, 2)));
      Send (Frame (EVC_DMI_Port.MSG_DRIVER_DATA, (7, 1)));
      Check (R.Network.Net_Type = EVC_Config.FRMCS_GSMR
             and then Onboard_Byte (14) = 2 + 4 * 3 + 32 + 64 + 128
             and then EVC_Sessions.Network_Ready,
             "registration: FRMCS+GSM-R, mission with one radio system: "
             & "one system registered is enough (3.5.6.7 c)");
      Send (Frame (EVC_DMI_Port.MSG_DRIVER_DATA, (7, 0)));
      Check (not EVC_Sessions.Network_Ready,
             "registration: FRMCS+GSM-R with both systems and FRMCS not "
             & "registered: no set-up (3.5.6.7 b)");
      --  3.5.6.1 c), 3.5.6.5: the trackside's Radio Network transition
      --  order (packet 45), the session idle
      EVC_Sessions.Take_Network_Order (2, 16#123FFF#);
      Stand;
      Check (R.Network.Net_Type = EVC_Config.GSMR
             and then R.Network.NID_MN = 16#123FFF#
             and then Request_Of (3) and then not R.Network.Registered,
             "registration: a Radio Network transition order stored and "
             & "the mobile ordered to it at once (3.5.6.5)");
      Auto_Register := True;
      --  the radio configuration of the scenarios after this one
      EVC_Config.Set_Radio_For_Test (EVC_Config.Default_Radio);
   end Scenario_Session_Registration;

   --  5.4.3.2 D3 -> D7 -> S4: the position and level 2 valid at D2, the
   --  RBC contact unknown (a level transition by balise, 3050600_06):
   --  the registration is awaited at the Main window (MSG_ONBOARD waiting
   --  1, the hour glass) until E6, which leads to no session (A31 has no
   --  contact to call); the driver enters the RBC data from S10
   procedure Scenario_SoM_S4_Without_Contact is
   begin
      Auto_Register := False;
      EVC_Config.Set_Radio_For_Test
        ((Sessions => 1, Engine_Id => 76_000, others => <>));
      EVC_Test_Modes.Start_E4;
      Add_Group (Group (10, 20));
      Run_X (5_000, 100);
      Stand;
      Send (Action (11, 5));
      Send (Text_Entry (0, "1234"));
      Check (not R.Contact.Known and then EVC_Levels.Valid
             and then EVC_Modes."=" (EVC_Levels.Level, EVC_Modes.L2)
             and then EVC_Sessions.SoM_Awaiting_Registration
             and then Onboard_Byte (12) = 1,
             "SoM S4: level 2 and the position valid at D2, no contact: "
             & "D7 -> S4, MSG_ONBOARD waiting 1 (5.4.3.2 S4), got"
             & Onboard_Byte (12)'Image & R.Contact.Known'Image
             & EVC_Levels.Valid'Image);
      Give_Radio_Event (1, Registered);
      Stand;
      Check (Onboard_Byte (12) = 0 and then R.Info (1).State = R.Idle,
             "SoM S4: registered (E6): the wait ends, no session opened "
             & "without a contact (A31)");
      Auto_Register := True;
      EVC_Config.Set_Radio_For_Test (EVC_Config.Default_Radio);
   end Scenario_SoM_S4_Without_Contact;

   procedure Scenario_Session_SoM_Level_2 is
      M  : ETCS_Message.Message_T;
      St : ETCS_Message.Status_T;
      N  : Natural;
   begin
      SoM_To_S3;
      Check (R.Contact.Known and then R.Contact.Valid
             and then R.Contact.RBC = (NID_C => 5, NID_RBC => 300)
             and then R.Contact.Radio = 16#0077_FFFF_FFFF_FFFF#
             and then R.Info (1).State = R.Connecting
             and then Is_Request (1, 1)
             and then Onboard_Byte (12) = 2 and then Onboard_Byte (7) = 1
             and then Onboard_Byte (6) / 16 mod 2 = 1
             --  5.4.3.2 D2: the position unknown, neither position bit
             and then Onboard_Byte (9) / 32 mod 2 = 0
             and then Onboard_Byte (6) / 32 mod 2 = 0,
             "SoM L2: the RBC contact entered by the driver (5.4.3.2 S3) "
             & "valid (5.4.3.3), the session opened (A31), the DMI waits "
             & "for the RBC (MSG_ONBOARD waiting 2)");
      Give_Radio_Event (1, Connection_Set_Up);
      Stand;
      Give_Radio_Message (1, Msg (MCat.Track_M32, Now_T, 0, 7, 48));
      Stand;
      N := Output_Of (157);
      if N > 0 then
         Decode_Radio_Message (N, M, St);
      end if;
      Check (N > 0 and then St = ETCS_Message.Accepted
             and then M.Values (5) = 2 and then M.Count = 1
             and then M.Values (4) = 76_000
             --  session 3: the only one, its RBC of version 3.0 above 2.2
             --  (DMI Table 33 #11)
             and then Onboard_Byte (12) = 0 and then Onboard_Byte (7) = 3,
             "SoM L2: the session open (D31, D32), the SoM position report "
             & "157 'no position referred to an LRBG' (Q_STATUS 2, A34) "
             & "without Train Data, NID_ENGINE of the configuration");
      Give_Radio_Message (1, Msg (MCat.Track_M38, Now_T));
      Stand;
      Give_Radio_Message (1, Msg (MCat.Track_M41, Now_T));
      Stand;
      Check (EVC_Sessions.SoM_Reports_Sent = 1,
             "SoM L2: the train accepted (A23, D34), S10");

      --  S12: the Train Data validated, sent (3.18.3.4), repeated, then
      --  acknowledged (S11 -> S20)
      Send (Train_Entry);
      N := Output_Of (129);
      Check (N > 0 and then not R.Train_Data_Acknowledged,
             "SoM L2: the Train Data validated in the session: 129 "
             & "(3.18.3.4, 5.4.3.2 E16)");
      Sample (0);
      EVC_Core.Tick (15_000);
      Take;
      N := Output_Of (129);
      Check (N > 0, "SoM L2: 129 repeated without acknowledgement "
             & "(A.3.1, decision 4)");
      Ack_Train_Data (N);
      Check (R.Train_Data_Acknowledged and then Onboard_Byte (8) mod 2 = 1,
             "SoM L2: acknowledged by 8 (3.18.3.4.1, D15 / S11, MSG_ONBOARD "
             & "rbc bit0)");
      Sample (0);
      EVC_Core.Tick (15_000);
      Take;
      Check (Output_Of (129) = 0, "SoM L2: not repeated once acknowledged");

      --  S20 -> S21: 'Start' with a session open proposes no mode
      Send (Text_Entry (1, "5678"));
      Send (Action (5));
      Check (R.In_Communication and then not EVC_Mission.Proposed,
             "SoM L2: 'Start' with a session open goes to S21 (5.4.5.3 h): "
             & "no Staff Responsible proposed");
   end Scenario_Session_SoM_Level_2;

   --  The NID_OPERATIONAL of packet 5 in the first RTM output that is the
   --  message NID (0: no such message or no packet 5 in it)
   function TRN_In (NID     : Natural;
                    Version : Natural := 48) return Unsigned_64 is
      N  : constant Natural := Output_Of (NID);
      M  : ETCS_Message.Message_T;
      St : ETCS_Message.Status_T;
      P  : ETCS_Train_Packets.P5.Packet_T;
      OK : Boolean;
   begin
      if N = 0 then
         return 0;
      end if;
      Decode_Radio_Message (N, M, St, Version);
      for I in 1 .. M.Count loop
         if St = ETCS_Message.Accepted and then M.Index (I).NID = 5 then
            declare
               Rd : ETCS_Bits.Reader (ETCS_Message.Max_Bytes);
            begin
               ETCS_Message.Open_Packet (M, I, Rd);
               ETCS_Train_Packets.P5.Decode (Rd, P, OK);
               if OK then
                  return Unsigned_64 (P.NID_OPERATIONAL);
               end if;
            end;
         end if;
      end loop;
      return 0;
   end TRN_In;

   --  3.18.4.5.4: the train running number to the RBC after the driver's
   --  entry with the session established, once; not in the 157 while
   --  unknown (5.4.3.2 A33); after a new session with it valid
   procedure Scenario_Session_TRN is
   begin
      SoM_To_S3;
      Give_Radio_Event (1, Connection_Set_Up);
      Stand;
      Give_Radio_Message (1, Msg (MCat.Track_M32, Now_T, 0, 7, 48));
      Stand;
      Check (Output_Of (157) > 0 and then TRN_In (157) = 0,
             "TRN: none in the 157 while unknown (5.4.3.2 A33)");
      Give_Radio_Message (1, Msg (MCat.Track_M38, Now_T));
      Stand;
      Give_Radio_Message (1, Msg (MCat.Track_M41, Now_T));
      Stand;
      Send (Text_Entry (1, "5678"));
      Check (TRN_In (136) = 16#5678_FFFF#,
             "TRN: entered with the session established, sent in packet 5 "
             & "of a 136 (3.18.4.5.4, 8.4.4.4.2 b)");
      Stand;
      Check (TRN_In (136) = 0, "TRN: sent once");
   end Scenario_Session_TRN;

   ---------------------------------------------------------------------
   --  e5/sr-proposal: the RBC's answer to 'Start' in level 2
   ---------------------------------------------------------------------

   --  Message 2, the SR authorisation, with the LRBG unknown (the
   --  position of the start of mission) and D_SR D metres; T_TRAIN
   --  Earlier units of 10 ms before now (e5/same-cycle: a message 2 and a
   --  message 3 of one cycle need increasing stamps, 3.16.3.3.3)
   function SR_Authorisation (D       : Unsigned_64;
                              Earlier : Unsigned_64 := 0) return Byte_Array
   is
      V : ETCS_Message.Value_Array := (others => 0);
   begin
      V (3) := Now_T (2**32 - Earlier);
      V (5) := 1023;
      V (6) := 16_383;
      V (7) := 1;
      V (8) := D;
      return Message_Of (MCat.Track_M2, V);
   end SR_Authorisation;

   --  MSG_ONBOARD national bit 4 of the last cycle: the on-board tells
   --  the DMI that the driver may select "Override" (5.8.2.1, 5.4.5.3 a))
   function Override_Bit return Boolean is
     ((Onboard_Byte (10) / 16) mod 2 = 1);

   --  5.4.3.2 S21, E26 -> S24, E32: 'Start' in level 2 with the session
   --  established and the Train Data acknowledged sends the MA request
   --  and waits (DMI Table 50 S7: MSG_ONBOARD waiting 3); the SR
   --  authorisation (message 2) is E26: Staff Responsible proposed as in
   --  level 1 (S24), the driver's acknowledgement (E32) gives SR (4.6.3
   --  [8]). A message 2 without a 'Start' waiting proposes nothing
   --  (decision of e5/sr-proposal). E29 (an MA allowing FS) is covered by
   --  the mode change ending the wait and by Scenario_Bench_Level_2
   procedure Scenario_SoM_L2_SR_Proposal is
      N : Natural;
   begin
      SoM_To_S3;
      Establish (1);
      Give_Radio_Message (1, Msg (MCat.Track_M41, Now_T));
      Stand;
      Send (Train_Entry);
      N := Output_Of (129);
      if N > 0 then
         Ack_Train_Data (N);
      end if;
      Send (Text_Entry (1, "5678"));
      Check (N > 0 and then R.Train_Data_Acknowledged
             and then EVC_Core.Mode = EVC_Modes.M_SB,
             "SR proposal: the level 2 start of mission at S20");
      Check (Override_Bit,
             "SR proposal: S20, the DMI is told the override is selectable "
             & "(MSG_ONBOARD national bit 4, 5.4.5.3 a))");

      --  decision: message 2 before 'Start' proposes nothing
      Give_Radio_Message (1, SR_Authorisation (500));
      Stand;
      Check (not EVC_Mission.Proposed
             and then not EVC_Mission.Waiting_For_RBC,
             "SR proposal: an SR authorisation without 'Start' waiting "
             & "proposes nothing (5.4.3.2: S24 from S21 only)");

      --  S20 -> S21: the MA request, the DMI waits (Table 50 S7)
      Send (Action (5));
      Check (EVC_Mission.Waiting_For_RBC and then not EVC_Mission.Proposed
             and then EVC_Radio_Authority.MA_Request_Reasons mod 2 = 1
             and then Onboard_Byte (12) = 3,
             "SR proposal: 'Start' in level 2 sends the MA request and "
             & "waits (5.4.3.2 S21; MSG_ONBOARD waiting 3, DMI Table 50 S7)");
      Check (not Override_Bit,
             "SR proposal: S21, the override not selectable, the DMI told "
             & "(national bit 4 clear, 5.4.5.3 a))");

      --  E26 -> S24: SR proposed, the wait over
      Give_Radio_Message (1, SR_Authorisation (500));
      Stand;
      Check (EVC_Mission.Proposed
             and then EVC_Mission.Proposed_Mode = EVC_Modes.M_SR
             and then not EVC_Mission.Waiting_For_RBC
             and then Onboard_Byte (12) = 0
             and then EVC_Core.Mode = EVC_Modes.M_SB,
             "SR proposal: the SR authorisation (message 2, E26) proposes "
             & "Staff Responsible (5.4.3.2 S24), the DMI waits no more");
      Check (not Override_Bit,
             "SR proposal: S24, the override not selectable, the DMI told "
             & "(national bit 4 clear, 5.4.5.3 a))");

      --  E32: the driver's acknowledgement, SR
      Send (Frame (EVC_DMI_Port.MSG_DRIVER_ACTION, (2, 1, 0, 0, 0)));
      Stand;
      Check (EVC_Core.Mode = EVC_Modes.M_SR and then not EVC_Mission.Proposed
             and then EVC_Radio_Authority.RBC_SR_Given,
             "SR proposal: acknowledged (E32), the mission starts in SR "
             & "(4.6.3 [8]) with the RBC's SR distance (4.4.11.1.6.4 b)");
      Stand;
      Check (Override_Bit,
             "SR proposal: in SR at standstill with the data, the override "
             & "selectable again (5.8.2.1 a) to c)), the DMI told");
   end Scenario_SoM_L2_SR_Proposal;

   --  e5/mode-proposal: message 3 referring to the group NID_BG of
   --  country 123: an MA of 2000 m (packet 15), its gradient and SSP,
   --  and, when Mode is not negative, a mode profile (packet 80) of
   --  M_MAMODE Mode (0 OS, 1 SH, 2 LS) from D metres, 500 m long, at
   --  30 km/h, with an acknowledgement area of 100 m
   function MA_With_Profile (NID_BG : Natural;
                             Mode   : Integer;
                             D      : Natural) return Byte_Array
   is
      W  : Writer_T;
      V  : ETCS_Message.Value_Array := (others => 0);
      OK : Boolean;
      P  : ETCS_Track_Packets.P15.Packet_T;
      M  : T80.Packet_T;
   begin
      V (3) := Now_T;
      V (5) := 123;
      V (6) := Unsigned_64 (NID_BG);
      Start_Message (W, MCat.Track_M3, V);
      P.Q_DIR := 1;
      P.Q_SCALE := 1;
      P.L_ENDSECTION := 2000;
      ETCS_Track_Packets.P15.Encode (P, W, OK);
      Check (OK, "mode proposal: packet 15 encoded");
      T21.Encode (Grad ((1 => (0, 0))), W, OK);
      T27.Encode (SSP ((1 => (0, 100, False))), W, OK);
      if Mode >= 0 then
         M.Q_DIR := 1;
         M.Q_SCALE := 1;
         M.D_MAMODE := ETCS_Variables.D_MAMODE_T (D);
         M.M_MAMODE := ETCS_Variables.M_MAMODE_T (Mode);
         M.V_MAMODE := 6;
         M.L_MAMODE := 500;
         M.L_ACKMAMODE := 100;
         T80.Encode (M, W, OK);
         Check (OK, "mode proposal: packet 80 encoded");
      end if;
      return Message_Bytes (W);
   end MA_With_Profile;

   --  3.16.3.4.5 b), 3.13.10.4.10 Tables 9 and 11: in level 2 the
   --  service brake of T_NVCONTACT brings the train to standstill without
   --  a new message, the location based information is shortened to the
   --  train (EOA and SvL at its front ends, no release speed). Standing,
   --  no command and the status stable; a creep beyond them commands the
   --  emergency brake (t13, V_est above the release speed 0), revoked at
   --  standstill (r0, the status Indication by t0), and not commanded
   --  again while the train stands: the flip of a train moved against
   --  its shortened EOA
   procedure Scenario_Session_NVCONTACT_Standstill is
      NV      : Sim_Telegrams.T3.Packet_T :=
        Sim_Telegrams.National_Values (123);
      Changes : Natural := 0;
      Prev    : EVC_SDM.Result_T;
      Braked  : Boolean := False;

      --  Cycles at standstill, counting the changes of the status or of
      --  a command between consecutive cycles
      procedure Standing (N : Positive) is
      begin
         Changes := 0;
         Prev := EVC_Core.Supervision;
         for K in 1 .. N loop
            Stand;
            declare
               S : constant EVC_SDM.Result_T := EVC_Core.Supervision;
            begin
               if S.Status /= Prev.Status or else S.EB /= Prev.EB
                 or else S.SB /= Prev.SB or else S.TCO /= Prev.TCO
               then
                  Changes := Changes + 1;
               end if;
               Prev := S;
            end;
         end loop;
      end Standing;
   begin
      NV.T_NVCONTACT := 20;   -- s
      NV.M_NVCONTACT := 1;    -- the service brake
      Start_X;
      EVC_Core.Set_Mode_For_Test (EVC_Modes.M_OS, EVC_Modes.L2);
      Add_Group (Group (10, 100));
      EVC_Test_Authority.Establish_Session;
      Carry (Track_N, 1, NV);
      Run_X (11_000);
      --  an OS mode profile from the group, 500 m at 30 km/h
      Give_Radio_Message (1, MA_With_Profile (10, 0, 0));
      Stand_X (200);
      Run_X (24_000, Step_Cm => 50);
      Check (EVC_Sessions.Service_Brake,
             "contact standstill: T_NVCONTACT passed while running, the "
             & "service brake (3.16.3.4.2 b)");
      --  the train slowing down to standstill
      for D of Nat_List'(40, 30, 20, 10, 5, 2, 1) loop
         Speed_Cms := Unsigned_16 (D * 10);
         Step_X (Integer_64 (D));
      end loop;
      Speed_Cms := 1000;
      Standing (20);
      Check (EVC_Movement_Authority.MA.Withdrawn
             and then Changes = 0 and then not Prev.EB
             and then not Prev.SB and then Prev.Status /= EVC_SDM.IntS,
             "contact standstill: the MA shortened to the train "
             & "(3.16.3.4.5 b), standing: no command, the status stable");
      --  a creep of 1 cm in one cycle beyond the shortened EOA and SvL
      Speed_Cms := 10;
      Step_X (1);
      Braked := EVC_Core.Supervision.EB
                and then EVC_Core.Supervision.Status = EVC_SDM.IntS;
      Speed_Cms := 1000;
      Standing (3);
      Standing (20);
      Check (Braked and then Changes = 0 and then not Prev.EB
             and then not Prev.SB and then Prev.TCO
             and then Prev.Status = EVC_SDM.WaS,
             "contact standstill: a creep beyond the shortened EOA commands "
             & "the emergency brake (Table 9 t13), revoked at standstill "
             & "(Table 11 r0); standing beyond its W location the traction "
             & "cut-off and the Warning status stay (t2), not changing "
             & "every cycle (3.13.10.4.15)");
   end Scenario_Session_NVCONTACT_Standstill;

   --  e5/mode-proposal: the level 2 start of mission of
   --  Scenario_SoM_L2_SR_Proposal up to S20 (Train Data acknowledged,
   --  train running number entered), the train standing at 10 m, past the
   --  group 10 at 5 m (its position valid, the LRBG known to the RBC);
   --  V the system version of the RBC (M_VERSION of its message 32)
   procedure SoM_L2_At_S20 (V : Unsigned_64 := 48) is
      N    : Natural;
      N129 : Natural;
   begin
      EVC_Config.Set_Radio_For_Test
        ((Sessions => 1, Engine_Id => 76_000, others => <>));
      EVC_Test_Modes.Start_E4;
      Add_Group (Group (10, 20));
      Run_X (5_000, 100);
      Stand;
      Send (Text_Entry (0, "1234"));
      Send (Action (11, 5));
      Send (RBC_Entry (0, 5 * 16_384 + 300, "0077"));
      --  A33: the position reported valid, S10 without an answer of
      --  the RBC (a message 41, A23, would delete it: D34, A24)
      Establish (1, V);
      Stand;
      Send (Train_Entry);
      N := Output_Of (129);
      if N > 0 then
         Ack_Train_Data (N);
      end if;
      Send (Text_Entry (1, "5678"));
      N129 := Output_Of (129);
      Check (EVC_Position."=" (EVC_Position.Status, EVC_Position.Valid),
             "mode proposal: the position valid in SB");
      --  5.4.3.2 D2: MSG_ONBOARD train bit5 the position's status alone,
      --  data bit5 the position referred to an LRBG
      Check (Onboard_Byte (9) / 32 mod 2 = 1
             and then (Onboard_Byte (6) / 32 mod 2 = 1)
                      = EVC_Position.LRBG.Valid,
             "mode proposal: MSG_ONBOARD train bit5, the position's status "
             & "valid (5.4.3.2 D2), data bit5 with the LRBG, got"
             & Onboard_Byte (9)'Image & Onboard_Byte (6)'Image
             & EVC_Position.LRBG.Valid'Image);
      --  3.18.6.1: the stored values for the DMI's data view, sent with
      --  the train running number's change
      Check (DMI_Byte (EVC_DMI_Port.MSG_STORED_VALUES, 6) = 4
             and then DMI_Byte (EVC_DMI_Port.MSG_STORED_VALUES, 7) = 49
             and then DMI_Byte (EVC_DMI_Port.MSG_STORED_VALUES, 10) = 52
             and then DMI_Byte (EVC_DMI_Port.MSG_STORED_VALUES, 23) = 4
             and then DMI_Byte (EVC_DMI_Port.MSG_STORED_VALUES, 24) = 53
             and then DMI_Byte (EVC_DMI_Port.MSG_STORED_VALUES, 27) = 56,
             "mode proposal: MSG_STORED_VALUES Driver ID 1234, train running "
             & "number 5678 (3.18.6.1), got"
             & DMI_Byte (EVC_DMI_Port.MSG_STORED_VALUES, 6)'Image
             & DMI_Byte (EVC_DMI_Port.MSG_STORED_VALUES, 23)'Image);
      --  6.6.3.4.2: to an RBC of X = 1 the number goes as the Train Data
      if V < 32 and then N129 > 0 then
         Ack_Train_Data (N129);
      end if;
      Check (N > 0 and then R.Train_Data_Acknowledged
             and then EVC_Core.Mode = EVC_Modes.M_SB,
             "mode proposal: the level 2 start of mission at S20, got"
             & N'Image & R.Train_Data_Acknowledged'Image & " "
             & EVC_Modes.Mode_T'Image (EVC_Core.Mode));
   end SoM_L2_At_S20;

   --  5.4.3.2 S21, E27 -> S25, E33: 'Start' in level 2, an MA with a
   --  mode profile On Sight at the train's position proposes On Sight;
   --  the driver's acknowledgement gives OS (4.6.3 [15]).
   --  The proposal is the acknowledgement the procedures ask in SB in
   --  level 2 (EVC_Procedures.Profiles_Step, 5.7.4.1); it ends the wait
   procedure Scenario_SoM_L2_Mode_Proposal is
   begin
      SoM_L2_At_S20;
      Send (Action (5));
      Check (EVC_Mission.Waiting_For_RBC,
             "mode proposal: 'Start' in level 2 waits (5.4.3.2 S21)");
      Give_Radio_Message (1, MA_With_Profile (10, 0, 0));
      Stand;
      --  the request is raised after EVC_Mission.Evaluate in the cycle
      --  of the MA (EVC_Core.Run_Procedures): the wait ends at the next
      Stand;
      Check (EVC_Procedures.Ack_Requested
             and then EVC_Procedures.Ack_Mode = EVC_Modes.M_OS
             and then not EVC_Mission.Waiting_For_RBC
             and then EVC_Core.Mode = EVC_Modes.M_SB,
             "mode proposal: an MA with an On Sight profile at the train "
             & "(E27) proposes On Sight (5.4.3.2 S25)");
      Send (Frame (EVC_DMI_Port.MSG_DRIVER_ACTION, (2, 1, 0, 0, 0)));
      Stand;
      Check (EVC_Core.Mode = EVC_Modes.M_OS
             and then not EVC_Procedures.Ack_Requested,
             "mode proposal: acknowledged (E33), the mission starts in OS "
             & "(4.6.3 [15])");
   end Scenario_SoM_L2_Mode_Proposal;

   --  5.4.5.1: the session lost at a step after D11 (here S21, 'Start'
   --  waiting for the RBC's answer): the process goes to S10, the wait
   --  ends and 'Start' is not proposed again without a session
   procedure Scenario_SoM_L2_Session_Lost is
   begin
      SoM_L2_At_S20;
      Send (Action (5));
      Check (EVC_Mission.Waiting_For_RBC,
             "session lost: 'Start' in level 2 waits (5.4.3.2 S21)");
      --  a connection lost keeps the session (In_Communication, 3.5.4):
      --  the session itself lost
      R.Set_State (1, R.Idle);
      Stand;
      Stand;
      Check (not EVC_Mission.Waiting_For_RBC
             and then not EVC_Mission.Proposed
             and then EVC_Core.Mode = EVC_Modes.M_SB,
             "session lost after D11: back to S10, the wait for the RBC "
             & "ended (5.4.5.1):"
             & EVC_Mission.Waiting_For_RBC'Image
             & EVC_Mission.Proposed'Image
             & EVC_Radio.In_Communication'Image
             & " " & R.Info (1).State'Image);
   end Scenario_SoM_L2_Session_Lost;

   --  5.4.3.2 S21, E26 / E27 (decision of e5/same-cycle): 'Start' in
   --  level 2, then a message 2 and an MA with an On Sight profile at the
   --  train delivered in one cycle. The message 2 proposes SR in that
   --  cycle; the MA's acknowledgement request comes in the next and
   --  withdraws the SR proposal: On Sight is proposed (S25), not SR
   procedure Scenario_SoM_L2_Same_Cycle is
   begin
      SoM_L2_At_S20;
      Send (Action (5));
      Check (EVC_Mission.Waiting_For_RBC,
             "same cycle: 'Start' in level 2 waits (5.4.3.2 S21)");
      Give_Radio_Message (1, SR_Authorisation (500, Earlier => 1));
      Give_Radio_Message (1, MA_With_Profile (10, 0, 0));
      Stand;
      Check (EVC_Mission.Proposed
             and then EVC_Mission.Proposed_Mode = EVC_Modes.M_SR
             and then EVC_Radio_Authority.Radio_MAs_Accepted = 1,
             "same cycle: the message 2 proposes SR in its cycle, the MA "
             & "accepted after the mission's evaluation (E26 before E27)");
      Stand;
      Check (EVC_Procedures.Ack_Requested
             and then EVC_Procedures.Ack_Mode = EVC_Modes.M_OS
             and then not EVC_Mission.Proposed
             and then not EVC_Mission.Waiting_For_RBC
             and then EVC_Core.Mode = EVC_Modes.M_SB,
             "same cycle: a message 2 and an MA with an On Sight profile "
             & "in one cycle propose On Sight, not SR (5.4.3.2 E27 / S25)");
      Send (Frame (EVC_DMI_Port.MSG_DRIVER_ACTION, (2, 1, 0, 0, 0)));
      Stand;
      Check (EVC_Core.Mode = EVC_Modes.M_OS
             and then not EVC_Procedures.Ack_Requested
             and then not EVC_Mission.Proposed,
             "same cycle: acknowledged, the mission starts in OS "
             & "(4.6.3 [15])");
   end Scenario_SoM_L2_Same_Cycle;

   --  5.4.3.2 S21, E27 -> S25, E33 with a Limited Supervision profile
   --  (packet 80 M_MAMODE 2) at the train's position: Limited Supervision
   --  proposed, the acknowledgement gives LS (4.6.3 [70])
   procedure Scenario_SoM_L2_Mode_Proposal_LS is
   begin
      SoM_L2_At_S20;
      Send (Action (5));
      Give_Radio_Message (1, MA_With_Profile (10, 2, 0));
      Stand;
      Stand;
      Check (EVC_Procedures.Ack_Requested
             and then EVC_Procedures.Ack_Mode = EVC_Modes.M_LS
             and then not EVC_Mission.Waiting_For_RBC
             and then not EVC_Mission.Proposed
             and then EVC_Core.Mode = EVC_Modes.M_SB,
             "mode proposal: an MA with a Limited Supervision profile at "
             & "the train (E27) proposes Limited Supervision (5.4.3.2 S25)");
      Send (Frame (EVC_DMI_Port.MSG_DRIVER_ACTION, (2, 1, 0, 0, 0)));
      Stand;
      Check (EVC_Core.Mode = EVC_Modes.M_LS,
             "mode proposal: acknowledged (E33), Limited Supervision "
             & "(4.6.3 [70])");
   end Scenario_SoM_L2_Mode_Proposal_LS;

   procedure Scenario_SoM_L2_Override is
   begin
      --  S20 in SB in level 2, Train Data and train running number valid
      --  (5.8.2.1 b), c)): Override taken, SR, the position kept (valid)
      SoM_L2_At_S20;
      Check (not EVC_Procedures.Override_Active,
             "SoM L2 override: no override before the selection");
      Send (Action (6));
      Check (EVC_Procedures.Override_Active
             and then EVC_Core.Mode = EVC_Modes.M_SR
             and then EVC_Position."=" (EVC_Position.Status,
                                        EVC_Position.Valid),
             "SoM L2 override: selected at S20, the procedure Override "
             & "active, the valid position kept (5.4.5.3 a), "
             & "5.8.2.1 b) Stand By in level 2), SR at once "
             & "(5.8.3.1 a)");

      --  S21: 'Start' given, waiting for the RBC: not offered
      SoM_L2_At_S20;
      Send (Action (5));
      Check (EVC_Mission.Waiting_For_RBC,
             "SoM L2 override: 'Start' in level 2 waits (5.4.3.2 S21)");
      Send (Action (6));
      Check (not EVC_Procedures.Override_Active,
             "SoM L2 override: not taken at S21, only at S10 and S20 "
             & "(5.4.5.3 a), EVC_Procedures.Override_Allowed)");
      Check (EVC_Core.Mode = EVC_Modes.M_SB,
             "SoM L2 override: SB kept at S21");
   end Scenario_SoM_L2_Override;

   --  5.4.5.3 a): "only at S10 and S20 and if the conditions defined in
   --  5.8.2.1 for Stand By are fulfilled, to select "Override"". A level
   --  2 start of mission: not taken at S1 (no driver ID), at S4 (the
   --  session being established, no Train Data: 5.8.2.1 c)), at S11
   --  (Train Data and train running number valid, the acknowledgement of
   --  the RBC awaited), taken at S20; after the End of Mission (the desk
   --  closed in SR, SB: 5.5.2.1.1) the Train Data and the train running
   --  number are to be revalidated (4.10), not taken at S1 again
   procedure Scenario_SoM_L2_Override_Before_S10 is
      N  : Natural;
      M  : ETCS_Message.Message_T;
      St : ETCS_Message.Status_T;

      procedure Try (Where : String; Taken : Boolean) is
      begin
         --  the DMI was told beforehand whether the selection is taken
         Check (Override_Bit = Taken
                and then EVC_Procedures.Override_Selectable = Taken,
                "override before S10: " & Where & ", MSG_ONBOARD national "
                & "bit 4 " & (if Taken then "set" else "clear"));
         Send (Action (6));
         Check (EVC_Procedures.Override_Active = Taken
                and then (EVC_Core.Mode = EVC_Modes.M_SR) = Taken,
                "override before S10: " & Where
                & (if Taken then " taken" else " not taken")
                & " (5.4.5.3 a), 5.8.2.1 c))");
      end Try;
   begin
      EVC_Config.Set_Radio_For_Test
        ((Sessions => 1, Engine_Id => 76_000, others => <>));
      EVC_Test_Modes.Start_E4;
      Add_Group (Group (10, 20));
      Run_X (5_000, 100);
      Stand;
      Try ("at S1, the driver ID not entered", False);
      Send (Text_Entry (0, "1234"));
      Send (Action (11, 5));
      Send (RBC_Entry (0, 5 * 16_384 + 300, "0077"));
      Check (R.Being_Established (1),
             "override before S10: S4, the session being established");
      Try ("at S4", False);
      Establish (1);
      Stand;
      Send (Train_Entry);
      N := Output_Of (129);
      if N > 0 then
         Decode_Radio_Message (N, M, St);
      end if;
      Send (Text_Entry (1, "5678"));
      Check (N > 0 and then not R.Train_Data_Acknowledged
             and then EVC_Train_Data.Valid
             and then EVC_Mission."=" (EVC_Mission.TRN_Status,
                                       EVC_Mission.Valid),
             "override before S10: S11, the Train Data and the train "
             & "running number valid, the acknowledgement awaited");
      Try ("at S11", False);
      --  message 8 with the T_TRAIN of the Train Data (8.7.4 field 6)
      Give_Radio_Message (1, Msg (MCat.Track_M8, Now_T, 0, 7, M.Values (3)));
      Stand;
      Stand;
      Check (R.Train_Data_Acknowledged,
             "override before S10: S20, the Train Data acknowledged");
      Try ("at S20", True);
      Input (TIU, (Byte (TIU_Signal_T'Pos (Cab_A_Active) + 1), 0));
      Stand;
      Input (TIU, (Byte (TIU_Signal_T'Pos (Cab_A_Active) + 1), 1));
      Stand;
      Check (EVC_Core.Mode = EVC_Modes.M_SB
             and then not EVC_Train_Data.Valid
             and then EVC_Mission."/=" (EVC_Mission.TRN_Status,
                                        EVC_Mission.Valid),
             "override before S10: the End of Mission in SB, the Train "
             & "Data and the train running number to be revalidated "
             & "(4.10)");
      --  the override selected at S20 above stays active over SB (none of
      --  5.8.4.1 a) to i)): the selection not taken is SB kept
      Send (Action (6));
      Check (EVC_Core.Mode = EVC_Modes.M_SB,
             "override before S10: at S1 after the End of Mission not "
             & "taken (5.4.5.3 a), 5.8.2.1 c))");
      EVC_Config.Set_Radio_For_Test (EVC_Config.Default_Radio);
   end Scenario_SoM_L2_Override_Before_S10;

   --  5.4.5.3 a) after S20: the Radio data re-entered at S20 (5.4.5.3 j),
   --  level 2: S3, then S4 or A31) with the Train Data validated at S12
   --  and the train running number kept valid (no new entry into SB,
   --  4.10 does not apply): while the registration or the session of the
   --  start of mission is awaited the process is not at S10 nor S20, the
   --  override is not taken; at S20 again it is. 3.5.3.5.2: the session
   --  with RBC 300 is terminated and the one with RBC 301 established,
   --  with two sessions configured beside it, with one after it
   procedure Scenario_SoM_L2_Override_From_S20 is

      procedure Run (Sessions : EVC_Config.Radio_Sessions_T) is
         N  : Natural;
         M  : ETCS_Message.Message_T;
         St : ETCS_Message.Status_T;
         S2 : constant Natural := (if Sessions = 1 then 1 else 2);
         SR : constant R.Session_T := R.Session_T (S2);
         Tag : constant String := " (" & Sessions'Image & " sessions)";
         --  The RTM output that is the message NID of session SR
         function Output_On (NID : Natural) return Natural is
         begin
            for J in 1 .. Radio_Outputs loop
               if Is_Message (J, NID, S2) then
                  return J;
               end if;
            end loop;
            return 0;
         end Output_On;
      begin
         EVC_Config.Set_Radio_For_Test
           ((Sessions => Sessions, Engine_Id => 76_000, others => <>));
         EVC_Test_Modes.Start_E4;
         Add_Group (Group (10, 20));
         Run_X (5_000, 100);
         Stand;
         Send (Text_Entry (0, "1234"));
         Send (Action (11, 5));
         Send (RBC_Entry (0, 5 * 16_384 + 300, "0077"));
         Establish (1);
         Stand;
         Send (Train_Entry);
         N := Output_Of (129);
         if N > 0 then
            Decode_Radio_Message (N, M, St);
         end if;
         Send (Text_Entry (1, "5678"));
         Give_Radio_Message
           (1, Msg (MCat.Track_M8, Now_T, 0, 7, M.Values (3)));
         Stand;
         Stand;
         Check (N > 0 and then R.Train_Data_Acknowledged
                and then EVC_Core.Mode = EVC_Modes.M_SB,
                "override from S20: S20, the Train Data acknowledged" & Tag);
         --  5.4.5.3 j): the Radio data re-entered, another RBC
         Send (RBC_Entry (0, 5 * 16_384 + 301, "0077"));
         Check (EVC_Train_Data.Valid
                and then EVC_Mission."=" (EVC_Mission.TRN_Status,
                                          EVC_Mission.Valid)
                and then EVC_Sessions.SoM_Opening,
                "override from S20: A31 after the Radio data, the Train "
                & "Data and the train running number still valid" & Tag);
         Check (R.Info (1).State = R.Terminating
                and then R.Info (1).RBC.NID_RBC = 300,
                "override from S20: A31 with RBC 301 terminates the session "
                & "with RBC 300 (3.5.3.5.2), 156 sent" & Tag & ", got "
                & R.Info (1).State'Image & R.Info (1).RBC.NID_RBC'Image);
         if Sessions > 1 then
            Check (R.Being_Established (2),
                   "override from S20: A31, the session with the RBC "
                   & "entered being established beside it" & Tag);
         end if;
         Check (not Override_Bit,
                "override from S20: A31, MSG_ONBOARD national bit 4 clear"
                & Tag);
         Send (Action (6));
         Check (not EVC_Procedures.Override_Active
                and then EVC_Core.Mode = EVC_Modes.M_SB,
                "override from S20: at A31 not taken (5.4.5.3 a))" & Tag);
         Stand;
         Check (EVC_Sessions.SoM_Opening,
                "override from S20: A31 kept while the session with RBC 300 "
                & "terminates (3.5.3.5.2), not A32" & Tag);
         --  3.5.5.3.1: the termination acknowledged, the connection
         --  released
         Give_Radio_Message (1, Msg (MCat.Track_M39, Now_T (1)));
         Stand;
         Check (R.Being_Established (SR)
                and then R.Info (SR).RBC.NID_RBC = 301
                and then EVC_Sessions.SoM_Opening,
                "override from S20: the session with RBC 301 being "
                & "established (3.5.3.5.2)" & Tag & ", got "
                & R.Info (SR).State'Image & R.Info (SR).RBC.NID_RBC'Image);
         --  3.5.3.7 b) to e) for RBC 301; A33: the SoM position report
         --  with the Train Data (packet 11), their acknowledgement awaited
         Give_Radio_Event (S2, Connection_Set_Up);
         Stand;
         Give_Radio_Message (S2, Msg (MCat.Track_M32, Now_T, 0, 7, 48));
         Stand;
         N := Output_On (157);
         if N > 0 then
            Decode_Radio_Message (N, M, St);
         end if;
         Give_Radio_Message (S2, Msg (MCat.Track_M38, Now_T));
         Stand;
         Stand;
         Check (not EVC_Sessions.SoM_Opening
                and then not EVC_Sessions.SoM_Awaiting_Registration
                and then R.Established (SR),
                "override from S20: the session opened, S10 again" & Tag);
         --  the Train Data of the report acknowledged by RBC 301
         if N > 0 then
            Give_Radio_Message
              (S2, Msg (MCat.Track_M8, Now_T, 0, 7, M.Values (3)));
         end if;
         Stand;
         Stand;
         Check (N > 0 and then R.Train_Data_Acknowledged,
                "override from S20: the Train Data of the SoM position "
                & "report acknowledged by RBC 301" & Tag);
         Check (Override_Bit,
                "override from S20: S10 again, MSG_ONBOARD national bit 4 "
                & "set" & Tag);
         Send (Action (6));
         Check (EVC_Procedures.Override_Active
                and then EVC_Core.Mode = EVC_Modes.M_SR,
                "override from S20: at S10 again taken (5.4.5.3 a))" & Tag);
      end Run;
   begin
      Run (2);
      Run (1);
      EVC_Config.Set_Radio_For_Test (EVC_Config.Default_Radio);
   end Scenario_SoM_L2_Override_From_S20;

   --  5.4.3.2 S21, E27 -> S25, E33 with a Shunting profile (packet 80
   --  M_MAMODE 1) at the train's position: Shunting proposed, the
   --  acknowledgement gives SH (4.6.3 [50])
   procedure Scenario_SoM_L2_Mode_Proposal_SH is
   begin
      SoM_L2_At_S20;
      Send (Action (5));
      Give_Radio_Message (1, MA_With_Profile (10, 1, 0));
      Stand;
      Stand;
      Check (EVC_Procedures.Ack_Requested
             and then EVC_Procedures.Ack_Mode = EVC_Modes.M_SH
             and then not EVC_Mission.Waiting_For_RBC
             and then EVC_Core.Mode = EVC_Modes.M_SB,
             "mode proposal: an MA with a Shunting profile at the train "
             & "(E27) proposes Shunting (5.4.3.2 S25)");
      Send (Frame (EVC_DMI_Port.MSG_DRIVER_ACTION, (2, 1, 0, 0, 0)));
      Stand;
      Check (EVC_Core.Mode = EVC_Modes.M_SH,
             "mode proposal: acknowledged (E33), Shunting (4.6.3 [50])");
   end Scenario_SoM_L2_Mode_Proposal_SH;

   --  5.4.3.2 S21, E29: an MA without a mode profile gives FS, nothing
   --  proposed
   procedure Scenario_SoM_L2_MA_Without_Profile is
   begin
      SoM_L2_At_S20;
      Send (Action (5));
      Give_Radio_Message (1, MA_With_Profile (10, -1, 0));
      Stand;
      Stand;
      Check (EVC_Core.Mode = EVC_Modes.M_FS
             and then not EVC_Procedures.Ack_Requested
             and then not EVC_Mission.Proposed
             and then not EVC_Mission.Waiting_For_RBC,
             "mode proposal: an MA without a mode profile (E29) gives FS, "
             & "nothing proposed (5.4.3.2 S21)");
   end Scenario_SoM_L2_MA_Without_Profile;

   --  Up to 5.11.2.2 S150 in level 2: the start of mission of
   --  SoM_L2_At_S20 to SR (no MA on-board), TR by the test entry of the
   --  core, the trip acknowledged (PT), the exit from TR recognised by the RBC (message 6, E125),
   --  then 'Start': the MA request and the wait (S140 b, S150)
   procedure PT_L2_At_S150 is
   begin
      SoM_L2_At_S20;
      Send (Action (5));
      Give_Radio_Message (1, SR_Authorisation (500));
      Stand;
      Send (Frame (EVC_DMI_Port.MSG_DRIVER_ACTION, (2, 1, 0, 0, 0)));
      Stand;
      --  TR by the test entry, PT by the driver's acknowledgement: both
      --  halves see the mode change (4.8.4 [1] in each)
      EVC_Core.Set_Mode_For_Test (EVC_Modes.M_TR, EVC_Modes.L2);
      Stand;
      Send (Frame (EVC_DMI_Port.MSG_DRIVER_ACTION, (2, 1, 0, 0, 0)));
      Stand;
      Give_Radio_Message (1, Msg (MCat.Track_M6, Now_T));
      Stand;
      Send (Action (5));
      Check (EVC_Core.Mode = EVC_Modes.M_PT
             and then EVC_Mission.Waiting_For_RBC,
             "PT level 2: 'Start' after message 6 waits for the RBC "
             & "(5.11.2.2 S150)");
   end PT_L2_At_S150;

   --  5.11.2.2 S150 a) -> S160: in PT level 2, the SR authorisation
   --  (message 2) proposes SR, the acknowledgement gives SR (4.6.3 [8])
   procedure Scenario_PT_L2_SR_Proposal is
   begin
      PT_L2_At_S150;
      Give_Radio_Message (1, SR_Authorisation (500));
      Stand;
      Check (EVC_Mission.Proposed
             and then EVC_Mission.Proposed_Mode = EVC_Modes.M_SR
             and then not EVC_Mission.Waiting_For_RBC,
             "PT level 2: message 2 proposes SR (5.11.2.2 S150 a), S160)");
      Send (Frame (EVC_DMI_Port.MSG_DRIVER_ACTION, (2, 1, 0, 0, 0)));
      Stand;
      Check (EVC_Core.Mode = EVC_Modes.M_SR,
             "PT level 2: acknowledged, SR (4.6.3 [8])");
   end Scenario_PT_L2_SR_Proposal;

   --  5.11.2.2 S150 b) -> S170: in PT level 2, an MA with an On Sight
   --  profile at the train's position proposes On Sight (the request of
   --  EVC_Procedures.Profiles_Step, 5.7.4.1), the acknowledgement gives OS
   --  (4.6.3 [15])
   procedure Scenario_PT_L2_Mode_Proposal is
   begin
      PT_L2_At_S150;
      Give_Radio_Message (1, MA_With_Profile (10, 0, 0));
      Stand;
      Stand;
      Check (EVC_Procedures.Ack_Requested
             and then EVC_Procedures.Ack_Mode = EVC_Modes.M_OS
             and then not EVC_Mission.Waiting_For_RBC
             and then EVC_Core.Mode = EVC_Modes.M_PT,
             "PT level 2: an MA with an On Sight profile proposes On Sight "
             & "(5.11.2.2 S150 b), S170)");
      Send (Frame (EVC_DMI_Port.MSG_DRIVER_ACTION, (2, 1, 0, 0, 0)));
      Stand;
      Check (EVC_Core.Mode = EVC_Modes.M_OS,
             "PT level 2: acknowledged, OS (4.6.3 [15])");
   end Scenario_PT_L2_Mode_Proposal;

   procedure Scenario_Session_SoM_Failures is
   begin
      --  A31 / D31 / A32: three failed attempts (A.3.1)
      SoM_To_S3;
      for I in 1 .. 3 loop
         Give_Radio_Event (1, Set_Up_Failed);
         Stand;
      end loop;
      Check (R.Info (1).State = R.Idle and then Onboard_Byte (12) = 0
             and then Radio_Byte = 2,
             "SoM L2: the session could not be opened after three attempts "
             & "(A32, A.3.1): the driver informed (3.5.7), S10");
      Check (EVC_Sessions."=" (EVC_Sessions.Indication, EVC_Sessions.Connection_Lost),
             "SoM L2: the final attempt to set up the safe radio "
             & "connection failed in a start of mission: ""Connection "
             & "Lost/Set-Up failed"" (3.5.7.5, Table 2 [1])");

      --  A38, D35, A39, A40: the train rejected
      SoM_To_S3;
      Establish (1);
      Give_Radio_Message (1, Msg (MCat.Track_M40, Now_T));
      Stand;
      Check (Output_Of (156) > 0 and then Status_Shown (20, 0),
             "SoM L2: the train rejected (A38): the session terminated "
             & "(156) and 'Train is rejected' shown (A40)");
      --  e5/session-4: the deletion applied by EVC_Core.Evaluate_Radio
      Check (EVC_Position.Status = EVC_Position.Unknown
             and then not EVC_Position.LRBG.Valid,
             "SoM L2: the train rejected, the position deleted (D35, A39)");
   end Scenario_Session_SoM_Failures;

   procedure Scenario_Session_EoM is
   begin
      --  a mission in level 1 with a session: the desk closed, SB: End
      --  of Mission (5.5.2.1.1, 5.5.3.1.3), no repetition (desk closed)
      EVC_Config.Set_Radio_For_Test ((Sessions => 1, Engine_Id => 0, others => <>));
      Start_X;
      Order_Group (10, 100, Q_RBC => 1, NID_RBC => 300);
      Run_X (15_000);
      Establish (1);
      Input (TIU, (Byte (TIU_Signal_T'Pos (Cab_A_Active) + 1), 0));
      Stand;
      declare
         N  : constant Natural := Output_Of (150);
         M  : ETCS_Message.Message_T;
         St : ETCS_Message.Status_T := ETCS_Message.Truncated;
      begin
         if N > 0 then
            Decode_Radio_Message (N, M, St);
         end if;
         Check (EVC_Sessions.EoM_Sent = 1 and then N > 0
                and then St = ETCS_Message.Accepted
                and then M.Values (5) = 0,
                "EoM: the mode SB entered with a session: message 150 "
                & "(5.5.3.1.3), Q_DESK 0 the desk closed (8.6.10, "
                & "7.5.1.102.2)");
      end;
      EVC_Config.Set_Radio_For_Test (EVC_Config.Default_Radio);
   end Scenario_Session_EoM;

   --  e6/message-45: Sleeping with the RBC. 4.4.6.1.10 b): in level 2
   --  the session is opened when entering and when exiting Sleeping, to
   --  report the change of mode; 4.4.6.1.13: no compatible version with
   --  the on-board in Sleeping, the reaction of 3.5.3.7 d) 2nd bullet
   --  (154, the session terminated) without a driver's indication
   procedure Scenario_Session_Sleeping is
   begin
      EVC_Config.Set_Radio_For_Test
        ((Sessions => 1, Engine_Id => 0, others => <>));
      Start_X;
      --  in Shunting the group's packet 42 stores the contact, no
      --  session (4.8.4 [3]); then Stand By with the desk closed
      Order_Group (10, 100, Q_RBC => 1, NID_RBC => 300);
      EVC_Core.Set_Mode_For_Test (EVC_Modes.M_SH, EVC_Modes.L2);
      Run_X (15_000);
      Stand_X (2_000);
      EVC_Core.Set_Mode_For_Test (EVC_Modes.M_SB, EVC_Modes.L2);
      Input (TIU, (Byte (TIU_Signal_T'Pos (Cab_A_Active) + 1), 0));
      Stand_X (1_000);
      Check (EVC_Core.Mode = EVC_Modes.M_SB and then R.Info (1).State = R.Idle
             and then R.Contact.Known,
             "sleeping: SB in level 2, the contact stored, no session "
             & EVC_Modes.Mode_T'Image (EVC_Core.Mode) & " "
             & R.Session_State_T'Image (R.Info (1).State));
      Input (TIU, (Byte (TIU_Signal_T'Pos (Sleeping_Requested) + 1), 1));
      Stand_X (1_000);
      Check (EVC_Core.Mode = EVC_Modes.M_SL
             and then R.Info (1).State = R.Connecting,
             "sleeping: SL entered in level 2, the session requested "
             & "(4.4.6.1.10 b) " & EVC_Modes.Mode_T'Image (EVC_Core.Mode)
             & " " & R.Session_State_T'Image (R.Info (1).State));
      Establish (1, V => 64);
      Check (Is_Message (1, 154) and then R.Info (1).State = R.Terminating,
             "sleeping: no compatible version: 154, the session "
             & "terminated (4.4.6.1.13, 3.5.3.7 d) 2nd bullet)");
      Check (not Status_Shown (EVC_DMI_Port.SS_Trackside_Not_Compatible, 0),
             "sleeping: no driver's indication ""Trackside not "
             & "compatible"" in SL (4.4.6.1.13)");
      Give_Radio_Message (1, Msg (MCat.Track_M39, Now_T (1)));
      Stand_X (1_000);
      Input (TIU, (Byte (TIU_Signal_T'Pos (Sleeping_Requested) + 1), 0));
      Stand_X (1_000);
      Check (EVC_Core.Mode = EVC_Modes.M_SB
             and then R.Info (1).State = R.Connecting,
             "sleeping: SL left in level 2, the session requested "
             & "(4.4.6.1.10 b) " & EVC_Modes.Mode_T'Image (EVC_Core.Mode)
             & " " & R.Session_State_T'Image (R.Info (1).State));
      EVC_Config.Set_Radio_For_Test (EVC_Config.Default_Radio);
   end Scenario_Session_Sleeping;

   procedure Scenario_Session_Fault is
      --  the packets 4 of the next N cycles, the M_ERROR of the last
      procedure Reports (N : Positive; Count, Error : out Natural) is
         C, E : Natural;
      begin
         Count := 0;
         Error := Natural'Last;
         for K in 1 .. N loop
            Stand;
            Error_Reports (0, C, E);
            Count := Count + C;
            if C > 0 then
               Error := E;
            end if;
         end loop;
      end Reports;

      --  SL entered in level 2, the session requested (4.4.6.1.10 b))
      procedure To_Sleeping is
      begin
         Start_X;
         Order_Group (10, 100, Q_RBC => 1, NID_RBC => 300);
         EVC_Core.Set_Mode_For_Test (EVC_Modes.M_SH, EVC_Modes.L2);
         Run_X (15_000);
         Stand_X (2_000);
         EVC_Core.Set_Mode_For_Test (EVC_Modes.M_SB, EVC_Modes.L2);
         Input (TIU, (Byte (TIU_Signal_T'Pos (Cab_A_Active) + 1), 0));
         Stand_X (1_000);
         Input (TIU, (Byte (TIU_Signal_T'Pos (Sleeping_Requested) + 1), 1));
         Stand_X (1_000);
      end To_Sleeping;

      --  the mode set to M with its input given, Sleeping not requested
      procedure To_Mode (M : EVC_Modes.Mode_T; Permit : TIU_Signal_T;
                         Cab : Boolean := False) is
      begin
         EVC_Core.Set_Mode_For_Test (M, EVC_Modes.L2);
         Input (TIU, (Byte (TIU_Signal_T'Pos (Permit) + 1), 1));
         Input (TIU, (Byte (TIU_Signal_T'Pos (Sleeping_Requested) + 1), 0));
         if Cab then
            Input (TIU, (Byte (TIU_Signal_T'Pos (Cab_A_Active) + 1), 1));
         end if;
         Stand_X (1_000);
      end To_Mode;

      Count, Error : Natural;
   begin
      EVC_Config.Set_Radio_For_Test
        ((Sessions => 1, Engine_Id => 0, others => <>));
      --  SL in level 2 with no session: the session refused (no
      --  compatible version) and ended by the RBC
      To_Sleeping;
      Establish (1, V => 64);
      Give_Radio_Message (1, Msg (MCat.Track_M39, Now_T (1)));
      Stand_X (1_000);
      Check (EVC_Core.Mode = EVC_Modes.M_SL
             and then R.Info (1).State = R.Idle,
             "fault in SL: level 2, no session "
             & EVC_Modes.Mode_T'Image (EVC_Core.Mode) & " "
             & R.Session_State_T'Image (R.Info (1).State));
      EVC_Core.Enter_Failure;
      Check (not EVC_Core.Failed and then EVC_Sessions.Fault_Report_Due
             and then EVC_Sessions.Session_Due,
             "fault in SL: the error information due, the session to open "
             & "(4.4.6.1.6, 4.4.6.1.10 c))");
      Stand;
      Check (R.Info (1).State = R.Connecting,
             "fault in SL: the session requested to report the fault "
             & "(4.4.6.1.10 c)) "
             & R.Session_State_T'Image (R.Info (1).State));
      --  the session established at the system version (3.5.3.7 d)), its
      --  acknowledgement after
      Give_Radio_Event (1, Connection_Set_Up);
      Stand;
      Check (not EVC_Sessions.Fault_Report_Due
             or else R.Info (1).State /= R.Established,
             "fault in SL: the error kept until the session is established");
      Give_Radio_Message (1, Msg (MCat.Track_M32, Now_T, 0, 7, 48));
      Reports (1, Count, Error);
      Give_Radio_Message (1, Msg (MCat.Track_M38, Now_T));
      declare
         C, E : Natural;
      begin
         Reports (2, C, E);
         Count := Count + C;
         if C > 0 then
            Error := E;
         end if;
      end;
      Check (Count = 1 and then Error = 6
             and then not EVC_Sessions.Fault_Report_Due,
             "fault in SL: once the session is established, the 136 with "
             & "packet 4, M_ERROR 6 (4.4.6.1.6, 7.5.1.64); count"
             & Count'Image & ", M_ERROR" & Error'Image);
      --  a second fault with the session established: a second report in
      --  the next cycle
      EVC_Core.Enter_Failure;
      Reports (1, Count, Error);
      Check (Count = 1 and then Error = 6,
             "fault in SL: a second fault, a second packet 4 in the next "
             & "cycle; count" & Count'Image & ", M_ERROR" & Error'Image);
      Reports (3, Count, Error);
      Check (Count = 0 and then not EVC_Core.Failed
             and then EVC_Core.Mode = EVC_Modes.M_SL,
             "fault in SL: one packet 4 per fault, the mode kept; count"
             & Count'Image);

      --  NL in level 2 with a session established
      To_Sleeping;
      --  the desk opened before the session is established (5.4.1.4)
      To_Mode (EVC_Modes.M_NL, Non_Leading_Permitted, Cab => True);
      Establish (1);
      Reports (2, Count, Error);
      Check (EVC_Core.Mode = EVC_Modes.M_NL
             and then R.Info (1).State = R.Established and then Count = 0,
             "fault in NL: NL with a session, no error "
             & EVC_Modes.Mode_T'Image (EVC_Core.Mode) & " "
             & R.Session_State_T'Image (R.Info (1).State) & Count'Image);
      EVC_Core.Enter_Failure;
      Check (not EVC_Sessions.Session_Due,
             "fault in NL: no session to open (4.4.6.1.10 c) is SL's)");
      Reports (1, Count, Error);
      Check (Count = 1 and then Error = 6 and then not EVC_Core.Failed,
             "fault in NL: the 136 with packet 4, M_ERROR 6 in the next "
             & "cycle (4.4.15.1.5); count" & Count'Image
             & ", M_ERROR" & Error'Image);

      --  PS in level 2 with a session established: nothing is sent
      To_Sleeping;
      Establish (1);
      To_Mode (EVC_Modes.M_PS, Passive_Shunting_Permitted);
      Reports (2, Count, Error);
      Check (EVC_Core.Mode = EVC_Modes.M_PS
             and then R.Info (1).State = R.Established,
             "fault in PS: PS with a session "
             & EVC_Modes.Mode_T'Image (EVC_Core.Mode));
      EVC_Core.Enter_Failure;
      Reports (3, Count, Error);
      Check (Count = 0 and then EVC_Core.Fault_Memorised
             and then not EVC_Sessions.Fault_Report_Due
             and then not EVC_Core.Failed,
             "fault in PS: memorised, no error information sent (no such "
             & "sentence in 4.4.20.1.10); count" & Count'Image);
      EVC_Config.Set_Radio_For_Test (EVC_Config.Default_Radio);
   end Scenario_Session_Fault;

   --  5.4.1.4: a session established while the desk is closed (Sleeping
   --  with the RBC in level 2, 4.4.6.1.10 b), the desk opened in SB: the
   --  session is terminated first (156); a session whose termination is
   --  ongoing is left to it (no second 156, the RBC's 39 ends it), and so
   --  is one being established
   procedure Scenario_Session_Desk_Opening is
      --  no message 156 among the RTM outputs of the last cycle
      function No_156 return Boolean is
        (for all J in 1 .. Radio_Outputs => not Is_Message (J, 156));
   begin
      EVC_Config.Set_Radio_For_Test
        ((Sessions => 1, Engine_Id => 0, others => <>));
      Start_X;
      Order_Group (10, 100, Q_RBC => 1, NID_RBC => 300);
      EVC_Core.Set_Mode_For_Test (EVC_Modes.M_SH, EVC_Modes.L2);
      Run_X (15_000);
      Stand_X (2_000);
      EVC_Core.Set_Mode_For_Test (EVC_Modes.M_SB, EVC_Modes.L2);
      Input (TIU, (Byte (TIU_Signal_T'Pos (Cab_A_Active) + 1), 0));
      Stand_X (1_000);
      Input (TIU, (Byte (TIU_Signal_T'Pos (Sleeping_Requested) + 1), 1));
      Stand_X (1_000);
      Establish (1);
      Input (TIU, (Byte (TIU_Signal_T'Pos (Sleeping_Requested) + 1), 0));
      Stand_X (1_000);
      Check (EVC_Core.Mode = EVC_Modes.M_SB
             and then R.Info (1).State = R.Established,
             "desk opening: SB with the desk closed, the session of "
             & "Sleeping established " & EVC_Modes.Mode_T'Image (EVC_Core.Mode)
             & " " & R.Session_State_T'Image (R.Info (1).State));
      Input (TIU, (Byte (TIU_Signal_T'Pos (Cab_A_Active) + 1), 1));
      Stand;
      Check (R.Info (1).State = R.Terminating and then Is_Message (1, 156),
             "desk opening: the established session terminated first, "
             & "156 (5.4.1.4) " & R.Session_State_T'Image (R.Info (1).State));
      --  the desk closed and opened again before the RBC's 39: the
      --  termination is ongoing, the session is left to it, no second 156
      Input (TIU, (Byte (TIU_Signal_T'Pos (Cab_A_Active) + 1), 0));
      Stand;
      Input (TIU, (Byte (TIU_Signal_T'Pos (Cab_A_Active) + 1), 1));
      Stand;
      Check (R.Info (1).State = R.Terminating and then No_156,
             "desk opening: a session terminating at desk opening is left "
             & "to its termination, no second 156 (5.4.1.4) "
             & R.Session_State_T'Image (R.Info (1).State));
      Give_Radio_Message (1, Msg (MCat.Track_M39, Now_T (1)));
      Stand;
      Check (R.Info (1).State = R.Idle,
             "desk opening: the termination acknowledged, the session "
             & "released (3.5.5.3.1)");
      Input (TIU, (Byte (TIU_Signal_T'Pos (Cab_A_Active) + 1), 0));
      Stand;
      Input (TIU, (Byte (TIU_Signal_T'Pos (Cab_A_Active) + 1), 1));
      Stand;
      Check (R.Info (1).State = R.Idle and then Radio_Outputs = 0,
             "desk opening: no session, nothing to terminate (5.4.1.4)");
      --  a session being established at desk opening (the one of Sleeping
      --  asked for with the desk closed): not established, so not
      --  terminated (5.4.1.4 names the established one only)
      Input (TIU, (Byte (TIU_Signal_T'Pos (Cab_A_Active) + 1), 0));
      Stand_X (1_000);
      Input (TIU, (Byte (TIU_Signal_T'Pos (Sleeping_Requested) + 1), 1));
      Stand_X (1_000);
      Check (R.Being_Established (1),
             "desk opening: the session of Sleeping being established "
             & R.Session_State_T'Image (R.Info (1).State));
      Input (TIU, (Byte (TIU_Signal_T'Pos (Cab_A_Active) + 1), 1));
      Stand;
      Check (R.Being_Established (1) and then No_156,
             "desk opening: a session being established is left alone, no "
             & "156 (5.4.1.4) " & R.Session_State_T'Image (R.Info (1).State));
      Input (TIU, (Byte (TIU_Signal_T'Pos (Sleeping_Requested) + 1), 0));
      Stand;
      EVC_Config.Set_Radio_For_Test (EVC_Config.Default_Radio);
   end Scenario_Session_Desk_Opening;

   procedure Scenario_Mode_Report_Repeated is
      use type EVC_Core.Time_Ms_T;
      T0    : EVC_Core.Time_Ms_T := 0;
      Sent  : Natural := 0;
      Times : array (1 .. 4) of EVC_Core.Time_Ms_T := (others => 0);
      Ended : Boolean := False;

      --  stand for Ms, counting the reports 136 to session 1 and their
      --  times from T0, and whether the session left Established with
      --  its 156
      procedure Watch (Ms : EVC_Core.Time_Ms_T) is
         Start : constant EVC_Core.Time_Ms_T := EVC_Core.Time_Ms;
      begin
         while EVC_Core.Time_Ms - Start < Ms loop
            Stand;
            if (for some J in 1 .. Radio_Outputs => Is_Message (J, 136))
            then
               Sent := Sent + 1;
               if Sent <= Times'Last then
                  Times (Sent) := EVC_Core.Time_Ms - T0;
               end if;
            end if;
            Ended := Ended
              or else (R.Info (1).State = R.Terminating
                       and then (for some J in 1 .. Radio_Outputs =>
                                   Is_Message (J, 156)));
         end loop;
      end Watch;

      function Image return String is
        (Sent'Image & " at" & Times (1)'Image & Times (2)'Image
         & Times (3)'Image & Times (4)'Image & " ended " & Ended'Image);
   begin
      --  SH in level 2 by the acknowledged mode proposal: the report of
      --  the mode change sent in that cycle (5.6.2.2 A095)
      Scenario_SoM_L2_Mode_Proposal_SH;
      T0 := EVC_Core.Time_Ms;
      Watch (59_000);
      Check (Sent = 3 and then Times (1) in 14_500 .. 16_000
             and then Times (2) in 29_500 .. 31_000
             and then Times (3) in 44_500 .. 46_000
             and then not Ended and then R.Info (1).State = R.Established,
             "mode report: the report of SH repeated three times 15 s "
             & "apart without the RBC's order to terminate (5.6.4.2, A.3.1)"
             & Image);
      Watch (2_000);
      Check (Sent = 3 and then Ended,
             "mode report: no reply 15 s after the last repetition, the "
             & "session terminated, 156 (5.6.4.3)" & Image);
      --  PT in level 2 without message 6: the report of PT repeated, the
      --  session terminated (5.11.2.2 A115, S120)
      SoM_L2_At_S20;
      Send (Action (5));
      Give_Radio_Message (1, SR_Authorisation (500));
      Stand;
      Send (Frame (EVC_DMI_Port.MSG_DRIVER_ACTION, (2, 1, 0, 0, 0)));
      Stand;
      EVC_Core.Set_Mode_For_Test (EVC_Modes.M_TR, EVC_Modes.L2);
      Stand;
      Send (Frame (EVC_DMI_Port.MSG_DRIVER_ACTION, (2, 1, 0, 0, 0)));
      T0 := EVC_Core.Time_Ms;
      Sent := 0;
      Times := (others => 0);
      Ended := False;
      Watch (61_000);
      Check (EVC_Core.Mode = EVC_Modes.M_PT and then Sent = 3
             and then Times (1) in 14_500 .. 16_000
             and then Times (3) in 44_500 .. 46_000 and then Ended,
             "mode report: the report of PT repeated three times without "
             & "message 6, the session terminated 15 s after the last "
             & "(5.11.4.1.1, 5.11.4.1.2)" & Image);
      --  message 6 received: no repetition
      PT_L2_At_S150;
      T0 := EVC_Core.Time_Ms;
      Sent := 0;
      Times := (others => 0);
      Ended := False;
      Watch (61_000);
      Check (Times (1) not in 14_500 .. 16_000 and then not Ended
             and then R.Info (1).State = R.Established,
             "mode report: message 6 received, the report of PT not "
             & "repeated, the session kept (5.11.4.1.1)" & Image);
      EVC_Config.Set_Radio_For_Test (EVC_Config.Default_Radio);
   end Scenario_Mode_Report_Repeated;

   procedure Scenario_SH_Request_Failed is
      use type EVC_Core.Time_Ms_T;
      Start : EVC_Core.Time_Ms_T;
      Ended : Boolean := False;
      Gone  : EVC_Core.Time_Ms_T := 0;
   begin
      --  SR in level 2 at standstill, the session with RBC 300
      --  established; the driver selects Shunting (message 130, 5.6.2.2
      --  A045), the RBC never answers
      SoM_L2_At_S20;
      Send (Action (5));
      Give_Radio_Message (1, SR_Authorisation (500));
      Stand;
      Send (Frame (EVC_DMI_Port.MSG_DRIVER_ACTION, (2, 1, 0, 0, 0)));
      Stand;
      Send (Action (7));
      Start := EVC_Core.Time_Ms;
      while EVC_Core.Time_Ms - Start < 65_000 and then not Ended loop
         Stand;
         Ended := R.Info (1).State = R.Terminating
           and then (for some J in 1 .. Radio_Outputs =>
                       Is_Message (J, 156));
         Gone := EVC_Core.Time_Ms - Start;
      end loop;
      Check (EVC_Modes."=" (EVC_Core.Mode, EVC_Modes.M_SR)
             and then EVC_Radio_Authority.SH_Request_Failed
             and then Ended and then Gone in 59_000 .. 62_000,
             "SH request failed: 130 unanswered after three repetitions, "
             & "the request failed and the session terminated, 156 "
             & "(5.6.4.1.2) at" & Gone'Image & " ms "
             & EVC_Radio_Authority.SH_Request_Failed'Image & Ended'Image);
      EVC_Config.Set_Radio_For_Test (EVC_Config.Default_Radio);
   end Scenario_SH_Request_Failed;

   ---------------------------------------------------------------------
   --  Phase 3 (e5/session-4): the position reports of 3.6.5
   ---------------------------------------------------------------------

   --  Message 24 referred to the group NID_BG of country 123 with packet
   --  58: every T_CYC s, no distance period, M_LOC (7.5.1.69), valid
   --  for Q_DIR
   function Report_Parameters (NID_BG : Natural; T_Cyc : Natural;
                               M_LOC  : Natural;
                               Q_DIR  : Natural := 2) return Byte_Array
   is
      P  : ETCS_Track_Packets.P58.Packet_T;
      W  : Writer_T;
      V  : ETCS_Message.Value_Array := (others => 0);
      OK : Boolean;
   begin
      V (3) := Now_T;
      V (5) := 123;
      V (6) := Unsigned_64 (NID_BG);
      Start_Message (W, MCat.Track_M24, V);
      P.Q_DIR := ETCS_Variables.Q_DIR_T (Q_DIR);
      P.Q_SCALE := 1;
      P.T_CYCLOC := ETCS_Variables.T_CYCLOC_T (T_Cyc);
      P.D_CYCLOC := 32_767;    -- 7.5.1.18: no distance period
      P.M_LOC := ETCS_Variables.M_LOC_T (M_LOC);
      ETCS_Track_Packets.P58.Encode (P, W, OK);
      Check (OK, "reports: packet 58 encoded");
      return Message_Bytes (W);
   end Report_Parameters;

   --  Message 24 referred to the group NID_BG of country 123 with packet
   --  42: Q_RBC 0, terminate the session (3.5.5.1 a), valid in the
   --  direction Q_DIR of that group
   function Terminate_Order (NID_BG : Natural; Q_DIR : Natural := 2)
                             return Byte_Array is
      P  : TP42.Packet_T;
      W  : Writer_T;
      V  : ETCS_Message.Value_Array := (others => 0);
      OK : Boolean;
   begin
      V (3) := Now_T;
      V (5) := 123;
      V (6) := Unsigned_64 (NID_BG);
      Start_Message (W, MCat.Track_M24, V);
      P.Q_DIR := ETCS_Variables.Q_DIR_T (Q_DIR);
      P.Q_RBC := 0;
      P.NID_C := 5;
      P.NID_RBC := 300;
      P.NID_RADIO := 16#0077#;
      TP42.Encode (P, W, OK);
      Check (OK, "reports: packet 42 encoded");
      return Message_Bytes (W);
   end Terminate_Order;

   procedure Scenario_Session_Reports is
      N : Natural;
   begin
      Start_X;
      Order_Group (10, 100, Q_RBC => 1, NID_RBC => 300);
      Add_Group (Group (20, 300));
      Add_Group (Group (30, 500));
      Run_X (15_000);
      Check (EVC_Sessions.Position_Reports_Sent = 0,
             "reports: none without a session (3.6.5.1.4 a, i, j)");
      Establish (1);
      Check (EVC_Sessions.Position_Reports_Sent = 1,
             "reports: the session established, one report (3.6.5.1.4 "
             & "h)");
      N := EVC_Sessions.Position_Reports_Sent;
      Run_X (35_000);
      Stand_X (2_000);
      Check (EVC_Sessions.Position_Reports_Sent = N + 3,
             "reports: standstill left, the LRBG passed without "
             & "parameters, standstill reached (3.6.5.1.4 i, j, a), got"
             & Img (EVC_Sessions.Position_Reports_Sent - N));

      Give_Radio_Message (1, Report_Parameters (20, 5, 2));
      Stand;
      N := EVC_Sessions.Position_Reports_Sent;
      Stand_X (12_000);
      Check (EVC_Sessions.Report_Parameters_Taken = 1
             and then EVC_Sessions.Position_Reports_Sent = N + 2,
             "reports: packet 58 referred to the LRBG, every 5 s: two "
             & "reports in 12 s (3.6.5.1.5 a, 3.6.5.1.7)");
      --  7.5.1.153: T_CYCLOC 255, no time period
      Give_Radio_Message (1, Report_Parameters (20, 255, 2));
      Stand;
      N := EVC_Sessions.Position_Reports_Sent;
      Run_X (55_000);
      Stand_X (2_000);
      Check (EVC_Sessions.Report_Parameters_Taken = 2
             and then EVC_Sessions.Position_Reports_Sent = N + 2,
             "reports: new parameters replace the old (3.6.5.1.7); with "
             & "parameters stored the passage of an LRBG is not reported "
             & "(3.6.5.1.4 j), standstill left and reached are, got"
             & Img (EVC_Sessions.Position_Reports_Sent - N));

      --  4.5.2, "Report Train Position": in Shunting neither standstill
      --  left or reached nor what the RBC requested is reported
      EVC_Core.Set_Mode_For_Test (EVC_Modes.M_SH, EVC_Modes.L2);
      Stand;
      N := EVC_Sessions.Position_Reports_Sent;
      Run_X (8_000);
      Stand_X (2_000);
      Check (EVC_Core.Mode = EVC_Modes.M_SH
             and then EVC_Sessions.Position_Reports_Sent = N,
             "reports: none in Shunting for standstill left and reached "
             & "(4.5.2 table, rows 3.6.5.1.4 a, i), got"
             & Img (EVC_Sessions.Position_Reports_Sent - N));

      --  4.8.4, "Position Report parameters" (e5/radio-items, B211):
      --  rejected in SH (SUBSET-076 4080428_01 step 99)
      N := EVC_Sessions.Report_Parameters_Taken;
      Give_Radio_Message (1, Report_Parameters (20, 5, 2));
      Stand;
      Check (EVC_Sessions.Report_Parameters_Taken = N,
             "reports: packet 58 received in Shunting is rejected (4.8.4, "
             & "Position Report parameters: R in SH)");

      --  3.6.3.1.3: an order valid for the reverse direction of the
      --  LRBG, which the train passed in its nominal one, is ignored
      --  (SUBSET-076 5070300_02 step 77)
      Give_Radio_Message (1, Terminate_Order (30, Q_DIR => 0));
      Stand;
      Check (Output_Of (156) = 0,
             "reports: packet 42 Q_RBC 0 by radio for the other direction "
             & "of the LRBG is ignored (3.6.3.1.3): no 156");

      --  3.5.5.1 a): the order to terminate by radio
      Give_Radio_Message (1, Terminate_Order (30));
      Stand;
      Check (Output_Of (156) > 0,
             "reports: packet 42 Q_RBC 0 by radio, the session terminated "
             & "(3.5.5.1 a): 156");
   end Scenario_Session_Reports;

   --  Runs to To_Cm a cycle at a time; of the last 136 sent on the way:
   --  the NID of its first packet (0 or 1; 999 without one) and, for
   --  packet 1, its NID_PRVLRBG's NID_BG
   procedure Run_Reports (To_Cm : Integer_64;
                          First : out Natural;
                          Prev  : out Natural)
   is
      M  : ETCS_Message.Message_T;
      St : ETCS_Message.Status_T;
      P  : R1.Packet_T;
      OK : Boolean;
   begin
      First := 999;
      Prev := 999;
      while Train_Cm < To_Cm loop
         Run_X (Integer_64'Min (Train_Cm + 1000, To_Cm));
         for N in 1 .. Radio_Outputs loop
            if Is_Message (N, 136) then
               Decode_Radio_Message (N, M, St);
               if St = ETCS_Message.Accepted and then M.Count >= 1 then
                  First := Natural (M.Index (1).NID);
                  Prev := 999;
                  if First = 1 then
                     declare
                        Rd : ETCS_Bits.Reader (ETCS_Message.Max_Bytes);
                     begin
                        ETCS_Message.Open_Packet (M, 1, Rd);
                        R1.Decode (Rd, P, OK);
                        Prev := (if OK then Natural (P.NID_BG_PRVLRBG)
                                 else 999);
                     end;
                  end if;
               end if;
            end if;
         end loop;
      end loop;
   end Run_Reports;

   --  e5/report-packet: the packet of a 136 after a single balise group.
   --  3.4.2.3.2.2, 3.4.4.4: a linked single group gets its orientation
   --  from the linking, the report is packet 0; 3.4.2.3.3.1, .2: an
   --  unlinked one, the previous LRBG known, packet 1 with that previous
   --  LRBG (the case of SUBSET-076 5150400_02 step 71, BG2d)
   --  Message 24 referred to the group NID_BG with packet 74, the fixed
   --  text to acknowledge from the group on, its report of the driver's
   --  acknowledgement (Report) to the RBC NID_RBC of country 5
   function M24_Text (NID_BG : Natural; Report : Boolean;
                      Id, NID_RBC : Natural) return Byte_Array
   is
      W  : Writer_T;
      V  : ETCS_Message.Value_Array := (others => 0);
      OK : Boolean;
      P  : ETCS_Track_Packets.P74.Packet_T;
   begin
      V (3) := Now_T;
      V (5) := 123;
      V (6) := Unsigned_64 (NID_BG);
      Start_Message (W, MCat.Track_M24, V);
      P.Q_DIR := 2;
      P.Q_SCALE := 1;
      P.Q_TEXT := 1;
      P.L_TEXTDISPLAY := 1000;
      P.T_TEXTDISPLAY := 1023;
      P.M_MODETEXTDISPLAY := 15;
      P.M_LEVELTEXTDISPLAY := 4;
      P.M_MODETEXTDISPLAY_2 := 15;
      P.M_LEVELTEXTDISPLAY_2 := 4;
      P.Q_TEXTCONFIRM := 1;
      P.Has_Q_CONFTEXTDISPLAY := True;
      if Report then
         P.Q_TEXTREPORT := 1;
         P.Has_NID_TEXTMESSAGE := True;
         P.NID_TEXTMESSAGE := ETCS_Variables.NID_TEXTMESSAGE_T (Id);
         P.NID_C := 5;
         P.NID_RBC := ETCS_Variables.NID_RBC_T (NID_RBC);
      end if;
      ETCS_Track_Packets.P74.Encode (P, W, OK);
      Check (OK, "text report: packet 74 encoded");
      return Message_Bytes (W);
   end M24_Text;

   --  The driver acknowledges the text of on-board identifier Id (Table
   --  40, kind 2: a fixed text)
   procedure Ack_Text (Id : Natural) is
   begin
      Send (Frame (16#40#, (2, 2, 0, Byte (Id), 0)));
   end Ack_Text;

   procedure Scenario_Text_Ack_Report is
      M  : ETCS_Message.Message_T;
      St : ETCS_Message.Status_T;
      N  : Natural;
   begin
      Start_X;
      --  4.8.3: a text from the RBC is accepted in level 2 (R [2] in
      --  the other levels)
      EVC_Core.Set_Mode_For_Test (Legacy_Mode, EVC_Modes.L2);
      Order_Group (10, 100, Q_RBC => 1, NID_RBC => 300);
      Run_X (15_000);
      Establish (1);
      Give_Radio_Message (1, M24_Text (10, True, 7, 300));
      Stand;
      Give_Radio_Message (1, M24_Text (10, False, 0, 300));
      Stand;
      Give_Radio_Message (1, M24_Text (10, True, 9, 301));
      Stand;
      Ack_Text (1);
      N := Output_Of (158);
      if N > 0 then
         Decode_Radio_Message (N, M, St);
      end if;
      Check (N > 0 and then St = ETCS_Message.Accepted
             and then M.Values (5) = 7 and then M.Count = 1,
             "text report: the acknowledgement reported to the RBC of the "
             & "request, message 158 with NID_TEXTMESSAGE and packet 0 "
             & "(3.12.3.5.2, 8.6.16)");
      --  the next text to be acknowledged sent 1 s after (DMI 5.4.1.9)
      Stand_X (1_200);
      Check (EVC_Text_Messages.Displayed = 1,
             "text report: the second text sent once the first is "
             & "acknowledged");
      Ack_Text (2);
      Check (Output_Of (158) = 0,
             "text report: no report requested, no message 158");
      Stand_X (1_200);
      Check (EVC_Text_Messages.Displayed = 1,
             "text report: the third text sent once the second is "
             & "acknowledged");
      Ack_Text (3);
      Check (Output_Of (158) = 0,
             "text report: no session with the RBC of the request, no "
             & "message 158 (3.12.3.5.2, decision)");
   end Scenario_Text_Ack_Report;

   --  Q_INTEGRITY and L_TRAININT of the position report (136) among the
   --  RTM outputs of the last cycle; Q 9 when there is none
   procedure Integrity_Of_Report (Q : out Natural; L : out Natural) is
      M  : ETCS_Message.Message_T;
      St : ETCS_Message.Status_T;
      OK : Boolean;
   begin
      Q := 9;
      L := 0;
      for N in 1 .. Radio_Outputs loop
         if Is_Message (N, 136) then
            Decode_Radio_Message (N, M, St);
            if St = ETCS_Message.Accepted and then M.Count >= 1 then
               declare
                  Rd : ETCS_Bits.Reader (ETCS_Message.Max_Bytes);
                  P0 : R0.Packet_T;
                  P1 : R1.Packet_T;
               begin
                  ETCS_Message.Open_Packet (M, 1, Rd);
                  if Natural (M.Index (1).NID) = 0 then
                     R0.Decode (Rd, P0, OK);
                     if OK then
                        Q := Natural (P0.Q_INTEGRITY);
                        L := Natural (P0.L_TRAININT);
                     end if;
                  else
                     R1.Decode (Rd, P1, OK);
                     if OK then
                        Q := Natural (P1.Q_INTEGRITY);
                        L := Natural (P1.L_TRAININT);
                     end if;
                  end if;
               end;
            end if;
         end if;
      end loop;
   end Integrity_Of_Report;

   --  N_AXLE of packet 11 in the RTM output N (message 129); -1 when it
   --  does not decode
   function Axles_Of (N : Positive) return Integer is
      M  : ETCS_Message.Message_T;
      St : ETCS_Message.Status_T;
      OK : Boolean;
   begin
      Decode_Radio_Message (N, M, St);
      if St = ETCS_Message.Accepted then
         for K in 1 .. M.Count loop
            if Natural (M.Index (K).NID) = 11 then
               declare
                  Rd  : ETCS_Bits.Reader (ETCS_Message.Max_Bytes);
                  P11 : ETCS_Train_Packets.P11.Packet_T;
               begin
                  ETCS_Message.Open_Packet (M, K, Rd);
                  ETCS_Train_Packets.P11.Decode (Rd, P11, OK);
                  if OK then
                     return Integer (P11.N_AXLE);
                  end if;
               end;
            end if;
         end loop;
      end if;
      return -1;
   end Axles_Of;

   --  The TIU frame of an available safe consist length (EVC_Ports signal
   --  15): the lengths in front of the engine (nominal, min, max), then
   --  in rear of it, metres
   function Consist_Frame (F_Nom, F_Min, F_Max, R_Nom, R_Min, R_Max : Natural)
     return Byte_Array
   is
      L     : constant array (0 .. 5) of Natural :=
        (F_Nom, F_Min, F_Max, R_Nom, R_Min, R_Max);
      Frame : Byte_Array (1 .. TIU_SCL_Length) := (others => 0);
   begin
      Frame (1) := 15;
      Frame (2) := 1;
      for K in L'Range loop
         Frame (3 + 2 * K) := Byte (L (K) mod 256);
         Frame (4 + 2 * K) := Byte (L (K) / 256);
      end loop;
      return Frame;
   end Consist_Frame;

   --  Table 2c without valid Train Data, with the safe consist length
   --  (4.4.7.1.6 b), 3.6.1.7): a length in front of the engine
   --  invalidates the Train Data (3.18.3.5 a)
   procedure Integrity_With_Consist is
      Q, L : Natural;
   begin
      Stand;
      EVC_Core.Handle_Input (TIU, Consist_Frame (20, 19, 21, 400, 398, 402));
      Stand;
      Check (not EVC_Train_Data.Valid
             and then EVC_Train_Data.Consist_Available
             and then EVC_Sessions.Integrity_Status = 0,
             "integrity with the safe consist length: no valid Train Data, "
             & "no information yet");
      --  [2] with the safe consist length: 19 m in front (min) and 402 m
      --  in rear (max) when the orientation is the active cab's (3.6.1.7)
      Send (Frame (16#40#, (10, 0, 0)));
      Integrity_Of_Report (Q, L);
      Check (Q = 2 and then L >= 421 and then L <= 441,
             "integrity with the safe consist length: confirmed by the "
             & "driver, the confirmed length from the consist's (Table 2c "
             & "[2], 4.4.7.1.6 b), 3.6.1.7), got" & Img (Q) & Img (L));
      Stand;
      --  [3] then [7]: the consist changed
      EVC_Core.Handle_Input (TIU, (14, 1));
      Stand;
      Check (EVC_Sessions.Integrity_Status = 1,
             "integrity with the safe consist length: confirmed by the TIU "
             & "(Table 2c [3]), got" & Img (EVC_Sessions.Integrity_Status));
      EVC_Core.Handle_Input (TIU, Consist_Frame (20, 19, 21, 410, 405, 412));
      Stand;
      Check (EVC_Sessions.Integrity_Status = 0,
             "integrity with the safe consist length: the consist changed, "
             & "no information (Table 2c [7])");
      --  [4]: the on-board captures the consist from the train interface
      EVC_Core.Handle_Input (TIU, (14, 2));
      Stand;
      Integrity_Of_Report (Q, L);
      Check (EVC_Sessions.Integrity_Status = 3 and then Q = 3,
             "integrity with the safe consist length: lost, reported at "
             & "once (Table 2c [4], decision 6), got" & Img (Q));
      Stand;
      Check (EVC_Sessions.Integrity_Status = 3,
             "integrity with the safe consist length: lost kept, no valid "
             & "Train Data is not [1]");
   end Integrity_With_Consist;

   procedure Scenario_Train_Integrity is
      Q, L    : Natural;
      Length  : Natural;
   begin
      Start_X;
      Order_Group (10, 100, Q_RBC => 1, NID_RBC => 300);
      Run_X (15_000);
      Give_Radio_Event (1, Connection_Set_Up);
      Stand;
      Give_Radio_Message (1, Msg (MCat.Track_M32, Now_T, 0, 7, 48));
      Stand;
      Check (Onboard_Byte (8) / 8 mod 2 = 1,
             "integrity: train length and doubt within the range of "
             & "L_TRAININT, the RBC bit 3 of MSG_ONBOARD (DMI 11.2.3.5 #3)");
      for N in 1 .. Radio_Outputs loop
         if Is_Message (N, 129) then
            Check (Axles_Of (N) = Natural (EVC_Config.Current.Train.N_Axle)
                   and then Axles_Of (N) = 4,
                   "train data: N_AXLE of packet 11 the installation "
                   & "datum, 4 axles (3.18.3.2 k), 3.18.3.4 i)), got"
                   & Integer'Image (Axles_Of (N)));
            Ack_Train_Data (N);
         end if;
      end loop;
      Length := Natural (EVC_Train_Data.Length) / 100;
      Check (R.Train_Data_Acknowledged and then EVC_Sessions.Integrity_Status = 0,
             "integrity: no train integrity information after the session's "
             & "establishment (3.6.5.2.6)");

      --  the driver's confirmation at standstill (3.6.5.2.2, Table 2c [2])
      Send (Frame (16#40#, (10, 0, 0)));
      Integrity_Of_Report (Q, L);
      Check (Q = 2 and then L >= Length and then L <= Length + 20,
             "integrity: confirmed by the driver, reported at once with the "
             & "confirmed train length (3.6.5.1.4 c), 3.6.5.2.3, 3.6.5.2.4), "
             & "got" & Img (Q) & Img (L) & Img (Length));
      Stand;
      Check (EVC_Sessions.Integrity_Status = 0,
             "integrity: reported once, then no information (Table 2c [5])");

      --  the external source (Table 2c [3], [4], [6]; 3.6.5.2.8)
      EVC_Core.Handle_Input (TIU, (14, 1));
      Stand;
      Integrity_Of_Report (Q, L);
      Check (EVC_Sessions.Integrity_Status = 1 and then Q = 9,
             "integrity: confirmed by the TIU, no report of its own "
             & "(3.6.5.2.8)");
      EVC_Core.Handle_Input (TIU, (14, 2));
      Stand;
      Integrity_Of_Report (Q, L);
      Check (EVC_Sessions.Integrity_Status = 3 and then Q = 3,
             "integrity: lost, reported at once (3.6.5.1.4 d), Table 2c "
             & "[4]), got" & Img (Q));
      Stand;
      Check (EVC_Sessions.Integrity_Status = 3,
             "integrity: lost, kept in the reports that follow (3.6.5.2.9)");
      EVC_Core.Handle_Input (TIU, (14, 0));
      Stand;
      Check (EVC_Sessions.Integrity_Status = 0,
             "integrity: status unknown from the TIU, no information "
             & "(Table 2c [6])");

      --  a confirmation while moving
      Input (DMI, Frame (16#40#, (10, 0, 0)));
      Run_X (Train_Cm + 2_000);
      Check (EVC_Sessions.Integrity_Status = 0,
             "integrity: the driver's confirmation only at standstill "
             & "(3.6.5.2.2)");
      Integrity_With_Consist;
   end Scenario_Train_Integrity;

   procedure Scenario_Report_Packet is
      First, Prev : Natural;
   begin
      Start_X;
      Order_Group (10, 100, Q_RBC => 1, NID_RBC => 300);
      Add_Group (With_Links (Group (20, 300),
                             Link_To ((1 => 200), (1 => 30))));
      Add_Group (Group (30, 500, 1));
      Add_Group (Group (40, 700, 1));
      Run_X (15_000);
      Establish (1);
      Run_X (40_000);
      Run_Reports (55_000, First, Prev);
      Check (Natural (EVC_Position.LRBG.Id.NID_BG) = 30 and then First = 0,
             "report packet: a linked single group, packet 0 "
             & "(3.4.2.3.2.2, 3.4.4.4), got" & Img (First));
      Run_Reports (75_000, First, Prev);
      Check (Natural (EVC_Position.LRBG.Id.NID_BG) = 40 and then First = 1
             and then Prev = 30,
             "report packet: an unlinked single group, packet 1 with the "
             & "previous LRBG (3.4.2.3.3.1, 3.4.2.3.3.2), got"
             & Img (First) & Img (Prev));
   end Scenario_Report_Packet;

   --  Message 45 from the RBC: the co-ordinate system of the group NID_BG
   --  of country 123, nominal (Q_ORIENTATION 1) or reverse (0)
   function Coordinate_Assignment (NID_BG : Natural; Nominal : Boolean)
                                   return Byte_Array is
      W : Writer_T;
      V : ETCS_Message.Value_Array := (others => 0);
   begin
      V (3) := Now_T;
      V (5) := 123;
      V (6) := Unsigned_64 (NID_BG);
      V (7) := (if Nominal then 1 else 0);
      Start_Message (W, MCat.Track_M45, V);
      return Message_Bytes (W);
   end Coordinate_Assignment;

   --  e6/message-45: message 45 by radio. 3.4.2.3.3.6: the RBC assigns
   --  a co-ordinate system to an unlinked single group the on-board
   --  reported in a packet 1 (3.4.2.3.3.1); the next report is a packet
   --  0 with the directions against the group (3.4.2.3.3.2: the
   --  reference from the previous LRBG towards it); 4.8.4 (the row
   --  "Assignment of Co-ordinate system")
   procedure Scenario_Coordinate_Assignment is
      use type EVC_Position.Report_Kind_T;
      use type ETCS_Variables.Q_DIRLRBG_T;
      use type ETCS_Variables.NID_BG_T;
      First, Prev : Natural;

      --  Standing Ms: First the packet of the last report (999: none)
      procedure Stand_Reports (Ms : Natural) is
         M  : ETCS_Message.Message_T;
         St : ETCS_Message.Status_T;
      begin
         First := 999;
         for K in 1 .. Ms / 100 loop
            Stand_X (100);
            for N in 1 .. Radio_Outputs loop
               if Is_Message (N, 136) then
                  Decode_Radio_Message (N, M, St);
                  if St = ETCS_Message.Accepted and then M.Count >= 1 then
                     First := Natural (M.Index (1).NID);
                  end if;
               end if;
            end loop;
         end loop;
      end Stand_Reports;
   begin
      Start_X;
      Order_Group (10, 100, Q_RBC => 1, NID_RBC => 300);
      Add_Group (With_Links (Group (20, 300),
                             Link_To ((1 => 200), (1 => 30))));
      Add_Group (Group (30, 500, 1));
      Add_Group (Group (40, 700, 1));
      Run_X (15_000);
      Establish (1);
      Run_X (40_000);
      --  a report every 2 s
      Give_Radio_Message (1, Report_Parameters (20, 2, 2));
      Run_Reports (75_000, First, Prev);
      Stand_Reports (3000);
      Check (Natural (EVC_Position.LRBG.Id.NID_BG) = 40 and then First = 1
             and then EVC_Core.Mode = EVC_Modes.M_FS,
             "assignment: an unlinked single group in FS, packet 1 "
             & "(3.4.2.3.3.1), got" & Img (First));
      --  4.8.4: R in FS
      Give_Radio_Message (1, Coordinate_Assignment (40, True));
      Stand_Reports (3000);
      Check (First = 1 and then EVC_Position.Report_Kind
                                  = EVC_Position.Report_P1,
             "assignment: rejected in FS (4.8.4.2 Table), packet 1, got"
             & Img (First));
      --  4.8.4: A in SR; reverse against the reference from 30 to 40
      EVC_Core.Set_Mode_For_Test (EVC_Modes.M_SR, EVC_Levels.Level);
      Stand_X (500);
      Give_Radio_Message (1, Coordinate_Assignment (40, False));
      Stand_Reports (3000);
      Check (First = 0 and then EVC_Position.Report_Kind
                                  = EVC_Position.Report_P0
             and then EVC_Position.Position_Report
                        (EVC_Modes.M_SR, EVC_Levels.Level).Q_DIRLRBG = 0
             and then EVC_Position.Position_Report
                        (EVC_Modes.M_SR, EVC_Levels.Level).NID_BG = 40,
             "assignment: accepted in SR (3.4.2.3.3.6), packet 0, the "
             & "group reverse, got" & Img (First));
   end Scenario_Coordinate_Assignment;

   --  4.4.18.1.7: the position reports in RV refer to the location of the
   --  driving cab as before reversing: the estimated front end stays the
   --  end of the active cab (3.6.1.3.4, the train orientation unchanged),
   --  so as the train backs its distance to the LRBG decreases by the
   --  distance run, Q_DIRLRBG and Q_DLRBG hold, and only the running
   --  direction Q_DIRTRAIN turns (3.6.1.3: it is the running direction's)
   procedure Scenario_Report_Reversing is
      use type ETCS_Variables.Q_SCALE_T;
      use type ETCS_Variables.Q_DIRLRBG_T;
      use type ETCS_Variables.Q_DLRBG_T;
      use type ETCS_Variables.Q_DIRTRAIN_T;
      First, Prev : Natural;
      Before, After : R0.Packet_T;
      Got : Boolean;

      --  Standing Ms: P the packet 0 of the last report (Got: one came)
      procedure Stand_Report (Ms : Natural; P : out R0.Packet_T) is
         M  : ETCS_Message.Message_T;
         St : ETCS_Message.Status_T;
         OK : Boolean;
      begin
         Got := False;
         P := (others => <>);
         for K in 1 .. Ms / 100 loop
            Stand_X (100);
            for N in 1 .. Radio_Outputs loop
               if Is_Message (N, 136) then
                  Decode_Radio_Message (N, M, St);
                  if St = ETCS_Message.Accepted and then M.Count >= 1
                    and then Natural (M.Index (1).NID) = 0
                  then
                     declare
                        Rd : ETCS_Bits.Reader (ETCS_Message.Max_Bytes);
                     begin
                        ETCS_Message.Open_Packet (M, 1, Rd);
                        R0.Decode (Rd, P, OK);
                        Got := OK;
                     end;
                  end if;
               end if;
            end loop;
         end loop;
      end Stand_Report;
   begin
      Start_X;
      Order_Group (10, 100, Q_RBC => 1, NID_RBC => 300);
      Add_Group (With_Links (Group (20, 300),
                             Link_To ((1 => 200), (1 => 30))));
      Add_Group (Group (30, 500));
      Run_X (15_000);
      Establish (1);
      Run_X (40_000);
      --  a report every 2 s
      Give_Radio_Message (1, Report_Parameters (20, 2, 2));
      Run_Reports (70_000, First, Prev);
      Stand_Report (3000, Before);
      Check (Got and then Natural (EVC_Position.LRBG.Id.NID_BG) = 30
             and then EVC_Core.Mode = EVC_Modes.M_FS,
             "reversing report: packet 0 in FS on the linked group 30");
      EVC_Core.Set_Mode_For_Test (EVC_Modes.M_RV, EVC_Levels.Level);
      --  20 m back, 1 m a cycle
      Run_X (Train_Cm - 2000, Step_Cm => 100);
      Stand_Report (3000, After);
      Check (Got and then EVC_Core.Mode = EVC_Modes.M_RV
             and then After.Q_SCALE = Before.Q_SCALE
             and then Before.Q_SCALE <= 2
             --  the decrease in cm (Q_SCALE 0, 1, 2: 10 cm, 1 m, 10 m)
             and then (Integer (Before.D_LRBG) - Integer (After.D_LRBG))
                        * 10 ** (Natural (Before.Q_SCALE) + 1)
                        in 1_900 .. 2_100
             and then After.Q_DIRLRBG = Before.Q_DIRLRBG
             and then After.Q_DLRBG = Before.Q_DLRBG
             and then After.Q_DIRTRAIN /= Before.Q_DIRTRAIN
             and then After.Q_DIRTRAIN in 0 .. 1,
             "4.4.18.1.7: in RV the report refers to the driving cab as "
             & "before reversing, D_LRBG" & Before.D_LRBG'Image & " ->"
             & After.D_LRBG'Image & ", Q_DIRTRAIN" & Before.Q_DIRTRAIN'Image
             & " ->" & After.Q_DIRTRAIN'Image);
   end Scenario_Report_Reversing;

   procedure Scenario_Session_Error_Report is
      Count, Error, Recorded : Natural := 0;
      T : Unsigned_64;

      --  Two cycles, the error reports of each added up
      procedure Step is
         C, E : Natural;
      begin
         for K in 1 .. 2 loop
            Stand;
            Error_Reports (0, C, E);
            Count := Count + C;
            Recorded := Recorded + JRU_Count (13);
            if C > 0 then
               Error := E;
            end if;
         end loop;
      end Step;
   begin
      Start_X;
      Order_Group (10, 100, Q_RBC => 1, NID_RBC => 300);
      Run_X (15_000);
      Establish (1);
      T := Now_T (100);
      Give_Radio_Message (1, Msg (MCat.Track_M24, T));
      Step;
      Check (Count = 0,
             "error report: none for a consistent message 24, got"
             & Img (Count));
      --  3.16.3.3.3: a stamp not above the last one, the message rejected
      Give_Radio_Message (1, Msg (MCat.Track_M24, T));
      Step;
      Check (Count = 1 and then Error = 4,
             "error report: the stamp not above the last (3.16.3.3.3), "
             & "one 136 with packet 4 M_ERROR 4 (3.16.3.1.1 b, "
             & "3.16.3.1.1.2, 7.4.3.4, 7.5.1.64), got" & Img (Count)
             & Img (Error));
      Give_Radio_Message (1, Msg (MCat.Track_M24, T - 1));
      Give_Radio_Message (1, Msg (MCat.Track_M24, T - 2));
      Step;
      Check (Count = 3 and then Error = 4,
             "error report: once per inconsistent message, two in one "
             & "cycle reported in two messages (3.16.3.1.1.2), got"
             & Img (Count));
      Check (Recorded = 3,
             "error report: each recorded as JRU record 13, got"
             & Img (Recorded));
      --  8.4.4.1.1: an unknown NID_MESSAGE from this RBC of 3.0 is an
      --  invalid value (3.17.3.11 b) only for an RBC of 3.Y, Y above 0)
      declare
         M : Byte_Array := Msg (MCat.Track_M24, T + 5);
      begin
         M (M'First) := 255;
         Give_Radio_Message (1, M);
      end;
      Step;
      Check (Count = 4 and then Error = 3 and then Recorded = 4,
             "error report: an unknown NID_MESSAGE from an RBC of 3.0, "
             & "packet 4 M_ERROR 3 and JRU record 13 (8.4.4.1.1), got"
             & Img (Count) & Img (Error) & Img (Recorded));
      --  3.16.1.1.1, 3.16.3.1.1 c): a message the codec refuses (a spare
      --  value, Q_DIR 3 in a packet), M_ERROR 3
      declare
         W : Writer_T;
         V : ETCS_Message.Value_Array := (others => 0);
      begin
         V (3) := T + 10;
         Start_Message (W, MCat.Track_M24, V);
         ETCS_Bits.Write (W, 8, 200);   -- NID_PACKET
         ETCS_Bits.Write (W, 2, 3);     -- Q_DIR spare
         ETCS_Bits.Write (W, 13, 40);   -- L_PACKET
         ETCS_Bits.Fill (W, 17, One => True);
         Give_Radio_Message (1, Message_Bytes (W));
      end;
      Step;
      Check (Count = 5 and then Error = 3 and then Recorded = 5,
             "error report: a message refused by the codec, packet 4 "
             & "M_ERROR 3 (3.16.1.1, 3.16.3.1.1, 7.5.1.64) and JRU record "
             & "13, got" & Img (Count) & Img (Error) & Img (Recorded));
      --  e5/reports-136, 3.16.1.1: a packet chapter 7 does not define
      --  (NID_PACKET 155, which the codec skips by its L_PACKET) makes the
      --  message not compliant: M_ERROR 3 (SUBSET-076 7040200_03 step 65)
      declare
         W : Writer_T;
         V : ETCS_Message.Value_Array := (others => 0);
      begin
         V (3) := T + 20;
         Start_Message (W, MCat.Track_M24, V);
         ETCS_Bits.Write (W, 8, 155);   -- NID_PACKET
         ETCS_Bits.Write (W, 2, 0);     -- Q_DIR
         ETCS_Bits.Write (W, 13, 31);   -- L_PACKET
         ETCS_Bits.Write (W, 8, 0);
         Give_Radio_Message (1, Message_Bytes (W));
      end;
      Step;
      Check (Count = 6 and then Error = 3 and then Recorded = 6,
             "error report: a message with a packet chapter 7 does not "
             & "define, packet 4 M_ERROR 3 (3.16.1.1, 3.16.3.1.1.2), got"
             & Img (Count) & Img (Error) & Img (Recorded));
   end Scenario_Session_Error_Report;

   procedure Scenario_Message_Failed_Check is
      Count, Error, Errors_Recorded, From_RBC : Natural := 0;
      T : Unsigned_64;

      --  Two cycles, the error reports and the records 9 and 13 added up
      procedure Step is
         C, E : Natural;
      begin
         for K in 1 .. 2 loop
            Stand;
            Error_Reports (0, C, E);
            Count := Count + C;
            Errors_Recorded := Errors_Recorded + JRU_Count (13);
            From_RBC := From_RBC + JRU_Count (3);
            if C > 0 then
               Error := E;
            end if;
         end loop;
      end Step;
   begin
      Start_X;
      Order_Group (10, 100, Q_RBC => 1, NID_RBC => 300);
      Run_X (15_000);
      Establish (1);
      T := Now_T (100);
      Step;
      Count := 0;
      Error := 0;
      Errors_Recorded := 0;
      From_RBC := 0;
      --  the event 9 of session 1 with the message as received
      Input (RTM, Byte_Array'(RTM_Tag_Event, 1,
                              Byte (RTM_Event_T'Pos (Message_Failed) + 1))
                  & Msg (MCat.Track_M24, T));
      Step;
      Check (Count = 1 and then Error = 3 and then Errors_Recorded = 1
             and then From_RBC = 1,
             "failed Euroradio check: the message recorded (record 9), "
             & "reported by packet 4 M_ERROR 3 (3.16.3.1.1 a, "
             & "3.16.3.1.1.2, 7.5.1.64) and the error recorded (record "
             & "13), got" & Img (Count) & Img (Error)
             & Img (Errors_Recorded) & Img (From_RBC));
      --  not evaluated: its time stamp is not the latest received, a
      --  message of the same stamp is taken without a sequence error
      Give_Radio_Message (1, Msg (MCat.Track_M24, T));
      Step;
      Check (Count = 1 and then From_RBC = 2,
             "failed Euroradio check: the message not evaluated, the next "
             & "of the same time stamp taken (no M_ERROR 4, 3.16.3.3.3), "
             & "got" & Img (Count) & Img (Error) & Img (From_RBC));
   end Scenario_Message_Failed_Check;

   --  e5/jru-radio, SUBSET-027 record 9 (the on-board's JRU event 3):
   --  every message received (3.16.3.1.1.2) recorded once, at reception,
   --  used or not, consistent or not (SUBSET-076 4080436_01 step 70)
   procedure Scenario_Session_JRU_Received is
      Received, Refused : Natural := 0;
      T : Unsigned_64;

      --  Two cycles, the records of each added up
      procedure Step is
      begin
         Received := 0;
         Refused := 0;
         for K in 1 .. 2 loop
            Stand;
            Received := Received + JRU_Count (3);
            Refused := Refused + JRU_Count (13);
         end loop;
      end Step;

      procedure Expect (Text : String; R, E : Natural) is
      begin
         Check (Received = R and then Refused = E,
                "JRU message from the RBC: " & Text & ", record 9 (event 3)"
                & " and 13 expected" & Img (R) & Img (E) & ", got"
                & Img (Received) & Img (Refused));
      end Expect;
   begin
      Start_X;
      Order_Group (10, 100, Q_RBC => 1, NID_RBC => 300);
      Run_X (15_000);
      Establish (1);
      T := Now_T (100);
      --  message 24 without M_ACK: received, not used by any consumer
      Give_Radio_Message (1, Msg (MCat.Track_M24, T));
      Step;
      Expect ("a message 24 without effect", 1, 0);
      --  message 24 with M_ACK, taken and answered by 146: no second record
      Give_Radio_Message (1, Msg (MCat.Track_M24, T + 10, Ack => 1));
      Step;
      Expect ("a message 24 taken by a consumer", 1, 0);
      --  3.16.3.3.3: the stamp not above the last, refused after reception
      Give_Radio_Message (1, Msg (MCat.Track_M24, T));
      Step;
      Expect ("a message refused by its time stamp", 1, 1);
      --  3.17.3.11 b): an unknown NID_MESSAGE (254) from an RBC of 3.15
      --  recorded, not reported (SUBSET-076 8040400_01 step 64, its
      --  message 32 of M_VERSION 3.15); from one of 3.0 recorded and
      --  refused (8.4.4.1.1)
      EVC_Radio.Set_Version (1, 63);
      declare
         M : Byte_Array := Msg (MCat.Track_M24, T + 20);
      begin
         M (M'First) := 254;
         Give_Radio_Message (1, M);
      end;
      Step;
      Expect ("an unknown message (254) from 3.15", 1, 0);
      EVC_Radio.Set_Version (1, 48);
      declare
         M : Byte_Array := Msg (MCat.Track_M24, T + 25);
      begin
         M (M'First) := 254;
         Give_Radio_Message (1, M);
      end;
      Step;
      Expect ("an unknown message (254) from 3.0", 1, 1);
      --  two messages in one cycle: two records
      Give_Radio_Message (1, Msg (MCat.Track_M24, T + 30));
      Give_Radio_Message (1, Msg (MCat.Track_M24, T + 40));
      Step;
      Expect ("two messages", 2, 0);
   end Scenario_Session_JRU_Received;

   --  3.6.1.7, 3.18.3 (tenth round): the train length of the valid Train
   --  Data reaches the position once per cycle (EVC_Core
   --  Sync_Train_Length), so that the min safe rear end and its triggers
   --  (3.6.5.1.5 c, 3.15.1.3.1 c) exist in service, not only in the tests
   --  of EVC_Position; a fresh on-board without Train Data knows none
   procedure Scenario_Train_Length_To_Position is
      use type EVC_Distances.Cm_T;
   begin
      SoM_L2_At_S20;
      Stand;
      Check (EVC_Position.Train_Length_Known
             and then EVC_Position.Length_Of_Train = EVC_Train_Data.Length
             and then EVC_Train_Data.Length > 0,
             "train length: the valid Train Data's length known to the "
             & "position (3.6.1.7)");
      Check (EVC_Position.Min_Safe_Rear
               = EVC_Position.Min_Safe_Front - EVC_Train_Data.Length,
             "train length: the min safe rear end behind the front by it");
      EVC_Test_Modes.Start_E4;
      Stand;
      Check (EVC_Position.Train_Length_Known
             and then EVC_Position.Length_Of_Train
                      = EVC_Config.Current.Train.Engine_Length,
             "train length: in SB without valid Train Data the engine's "
             & "(4.4.7.1.6)");
      EVC_Config.Set_Radio_For_Test (EVC_Config.Default_Radio);
   end Scenario_Train_Length_To_Position;

   --  3.5.3.4 c), 4.5.2, 4.8.4 [3] (e5/mode-change-session): in level 2,
   --  Shunting, a group's packet 42 stores the RBC contact without a
   --  session; Exit Shunting to SB is a mode change to report: the
   --  session is set up, then the position report goes. Without a
   --  contact nothing is requested.
   procedure Scenario_Session_Mode_Change is
      N : Natural;
   begin
      for With_Contact in reverse Boolean loop
         Start_X;
         if With_Contact then
            Order_Group (10, 100, Q_RBC => 1, NID_RBC => 300);
         else
            Add_Group (Group (10, 100));
         end if;
         EVC_Core.Set_Mode_For_Test (EVC_Modes.M_SH, EVC_Modes.L2);
         Run_X (15_000);
         Stand_X (2_000);
         Check (EVC_Core.Mode = EVC_Modes.M_SH
                and then R.Info (1).State = R.Idle
                and then R.Contact.Known = With_Contact,
                "mode change session: in SH the packet 42 stores the "
                & "contact, no session (4.8.4 [3]), contact "
                & Boolean'Image (With_Contact) & " "
                & EVC_Modes.Mode_T'Image (EVC_Core.Mode) & " "
                & R.Session_State_T'Image (R.Info (1).State) & " "
                & Boolean'Image (R.Contact.Known));
         N := EVC_Sessions.Position_Reports_Sent;
         Send (Action (8));
         Stand;
         Check (EVC_Core.Mode = EVC_Modes.M_SB
                and then (R.Info (1).State = R.Connecting) = With_Contact,
                "mode change session: Exit Shunting to SB in level 2 "
                & "(4.5.2: reported), the set-up requested with a stored "
                & "contact only (3.5.3.4 c), contact "
                & Boolean'Image (With_Contact));
         if With_Contact then
            Establish (1);
            Check (EVC_Sessions.Position_Reports_Sent > N,
                   "mode change session: the session established, the "
                   & "position report sent (3.6.5.1.4 b, h)");
         end if;
      end loop;
   end Scenario_Session_Mode_Change;

   --  3.5.3.4 a) and c), 5.4.3.2 S0, S1, D2, D3, D7, A31, 4.11.1.1: in
   --  level 2 with a valid RBC contact, a power cycle at standstill
   --  without a cold movement: the kept level and contact valid again,
   --  the power-up's entry into Stand-By opens no session (no RBC to
   --  report it to; neither with the desk opened), the start of mission
   --  opens it once the driver ID is entered
   procedure Scenario_Session_Power_Up is
   begin
      --  the position: the group passed in Shunting, level 2
      Start_X;
      Add_Group (Group (10, 100));
      EVC_Core.Set_Mode_For_Test (EVC_Modes.M_SH, EVC_Modes.L2);
      Run_X (15_000);
      Stand_X (2_000);
      EVC_Core.Set_Mode_For_Test (EVC_Modes.M_SB, EVC_Modes.L2);
      R.Set_Contact ((Known => True, Valid => True,
                      RBC   => (NID_C => 5, NID_RBC => 300),
                      Radio => 16#0077_FFFF_FFFF_FFFF#));
      Stand;
      Check (EVC_Position.Status = EVC_Position.Valid,
             "power-up session: the position before the power cycle");
      EVC_Core.Power_Up;
      Cold_Byte := 1;
      Cold_Distance := 100;
      for I in 1 .. 5 loop
         Stand;
      end loop;
      Check (EVC_Core.Mode = EVC_Modes.M_SB
             and then EVC_Levels.Valid
             and then EVC_Modes."=" (EVC_Levels.Level, EVC_Modes.L2)
             and then R.Contact.Known and then R.Contact.Valid
             and then R.Info (1).State = R.Idle,
             "power-up session: no cold movement, the level 2 and the RBC "
             & "contact valid again (4.11.1.1), no session opened by the "
             & "entry into SB (3.5.3.4 a), c)) "
             & R.Session_State_T'Image (R.Info (1).State));
      Input (TIU, (Byte (TIU_Signal_T'Pos (Cab_A_Active) + 1), 1));
      Stand;
      Check (R.Info (1).State = R.Idle,
             "power-up session: the desk opened, the driver ID awaited "
             & "(5.4.3.2 S1): no session");
      Send (Text_Entry (0, "1234"));
      Check (R.Info (1).State = R.Connecting,
             "power-up session: the driver ID entered, the stored level 2 "
             & "and valid contact: the session opened (D2, D3, D7, A31) "
             & R.Session_State_T'Image (R.Info (1).State));
      Cold_Byte := 0;
      Cold_Distance := 0;
   end Scenario_Session_Power_Up;

   --  3.5.3.7 a): the session of a mode change to report (3.5.3.4 c) is
   --  given up after the third failed set-up of its safe radio connection
   --  (A.3.1), no start of mission ongoing: "No Connection" (3.5.7.5
   --  Table 2 [3], not [1])
   procedure Scenario_Session_Mode_Change_Capped is
      use type EVC_Sessions.Indication_T;
   begin
      Start_X;
      Order_Group (10, 100, Q_RBC => 1, NID_RBC => 300);
      EVC_Core.Set_Mode_For_Test (EVC_Modes.M_SH, EVC_Modes.L2);
      Run_X (15_000);
      Stand_X (2_000);
      Send (Action (8));
      Stand;
      for I in 1 .. 2 loop
         Give_Radio_Event (1, Set_Up_Failed);
         Stand;
      end loop;
      Check (R.Info (1).State = R.Connecting,
             "mode change capped: after two failed set-ups of the safe "
             & "radio connection a third requested (3.5.3.7 a)");
      Give_Radio_Event (1, Set_Up_Failed);
      Stand;
      Check (R.Info (1).State = R.Idle
             and then EVC_Sessions.Indication = EVC_Sessions.No_Connection,
             "mode change capped: the session of 3.5.3.4 c) given up after "
             & "the third failed set-up (3.5.3.7 a, A.3.1), No Connection "
             & "(Table 2 [3]) "
             & R.Session_State_T'Image (R.Info (1).State));
   end Scenario_Session_Mode_Change_Capped;

   --  3.5.4.5: a message to send while the safe radio connection is lost
   --  is considered as sent: the position report requested then is
   --  neither given to the RTM port nor kept for the reconnection
   procedure Scenario_Session_Lost_Send is
      N : Natural;
   begin
      EVC_Config.Set_Radio_For_Test ((Sessions => 1, others => <>));
      Start_X;
      Order_Group (10, 100, Q_RBC => 1, NID_RBC => 300);
      Run_X (15_000);
      Establish (1);
      Give_Radio_Event (1, Connection_Lost);
      Stand;
      N := EVC_Sessions.Position_Reports_Sent;
      EVC_Sessions.Request_Position_Report;
      Stand;
      Check (R.Info (1).State = R.Connection_Lost
             and then EVC_Sessions.Position_Reports_Sent = N
             and then not (for some I in 1 .. Radio_Outputs =>
                             Is_Message (I, 136)),
             "lost send: the position report due while the safe radio "
             & "connection is lost is not given to the port (3.5.4.5)");
      Give_Radio_Event (1, Connection_Set_Up);
      Stand;
      Check (R.Info (1).State = R.Established
             and then EVC_Sessions.Position_Reports_Sent = N,
             "lost send: considered as sent, it is not sent after the "
             & "connection is set up again (3.5.4.5) "
             & Natural'Image (EVC_Sessions.Position_Reports_Sent - N));
      EVC_Config.Set_Radio_For_Test (EVC_Config.Default_Radio);
   end Scenario_Session_Lost_Send;

   --  The release of the safe radio connection of S requested in the
   --  last cycle
   function Released (S : Natural := 1) return Boolean is
     (for some N in 1 .. Radio_Outputs => Is_Request (N, 2, S));

   --  3.5.3.8 a): the driver closes the desk during a level 2 start of
   --  mission while its session is being established: the establishment
   --  aborted, the safe radio connection released
   procedure Scenario_Session_Abort_Desk is
   begin
      SoM_To_S3;
      Check (R.Being_Established (1),
             "abort desk: the session of the start of mission being "
             & "established");
      Input (TIU, (Byte (TIU_Signal_T'Pos (Cab_A_Active) + 1), 0));
      Stand;
      Check (R.Info (1).State = R.Idle and then Released,
             "abort desk: the desk closed during the start of mission: "
             & "the establishment aborted, the connection released "
             & "(3.5.3.8 a)");
      EVC_Config.Set_Radio_For_Test (EVC_Config.Default_Radio);
   end Scenario_Session_Abort_Desk;

   --  3.5.3.8 b): End of Mission (the desk closed in level 1) while a
   --  session ordered by a balise group is being established
   procedure Scenario_Session_Abort_EoM is
   begin
      EVC_Config.Set_Radio_For_Test
        ((Sessions => 1, Engine_Id => 0, others => <>));
      Start_X;
      Order_Group (10, 100, Q_RBC => 1, NID_RBC => 300);
      Run_X (15_000);
      Check (R.Being_Established (1),
             "abort EoM: the session ordered by the group being "
             & "established");
      Input (TIU, (Byte (TIU_Signal_T'Pos (Cab_A_Active) + 1), 0));
      Stand;
      Check (R.Info (1).State = R.Idle and then Released
             and then EVC_Sessions.EoM_Sent = 0,
             "abort EoM: End of Mission: the establishment aborted, the "
             & "connection released, no 150 (3.5.3.8 b)");
      EVC_Config.Set_Radio_For_Test (EVC_Config.Default_Radio);
   end Scenario_Session_Abort_EoM;

   --  3.5.3.11: the driver selects the EIRENE short number in a level 2
   --  start of mission: the stored RBC ID and phone number not used
   procedure Scenario_Session_Short_Number is
      Stored : constant R.RBC_Contact_T :=
        (Known => True, Valid => True,
         RBC   => (NID_C => 5, NID_RBC => 300),
         Radio => 16#0077_FFFF_FFFF_FFFF#);
   begin
      EVC_Config.Set_Radio_For_Test
        ((Sessions => 1, Engine_Id => 76_000, others => <>));
      EVC_Test_Modes.Start_E4;
      R.Set_Contact (Stored);
      Send (Text_Entry (0, "1234"));
      Send (Action (11, 5));
      Send (RBC_Entry (2, 0, ""));
      Check (R.Being_Established (1)
             and then R.Info (1).RBC = R.No_RBC
             and then R.Info (1).Radio = ETCS_Variables.NID_RADIO_T'Last
             and then R.Contact.RBC = Stored.RBC,
             "short number: the session set up with the EIRENE short "
             & "number, not the stored RBC ID and number, which stay "
             & "(3.5.3.11)");
      Establish_Session (1, Identity => True, NID_C => 7, NID_RBC => 301);
      Check (R.Established (1)
             and then R.Contact.Known and then R.Contact.Valid
             and then R.Contact.RBC = (NID_C => 7, NID_RBC => 301)
             and then R.Contact.Radio = ETCS_Variables.NID_RADIO_T'Last,
             "short number: the session established, the RBC identity "
             & "reported by EURORADIO and the short number stored as the "
             & "RBC contact (3.18.4.3.4)");
      EVC_Config.Set_Radio_For_Test (EVC_Config.Default_Radio);
   end Scenario_Session_Short_Number;

   --  3.5.3.4 g): a level 2 start of mission during which no session
   --  could be established (three failed attempts) completed: the mode
   --  change out of SB (EVC_Sessions.Mode_Changed, as EVC_Core calls it)
   --  establishes the session with the stored contact
   procedure Scenario_Session_SoM_Completed is
   begin
      SoM_To_S3;
      for I in 1 .. 3 loop
         Give_Radio_Event (1, Set_Up_Failed);
         Stand;
      end loop;
      Check (R.Info (1).State = R.Idle and then R.Contact.Valid,
             "SoM completed: no session after three attempts, the "
             & "entered contact valid");
      EVC_Sessions.Mode_Changed (EVC_Modes.M_SB, EVC_Modes.M_SR);
      Stand;
      Check (R.Being_Established (1)
             and then R.Info (1).RBC = (NID_C => 5, NID_RBC => 300),
             "SoM completed: the start of mission completed in level 2 "
             & "without a session: the session established (3.5.3.4 g)");
      EVC_Config.Set_Radio_For_Test (EVC_Config.Default_Radio);
   end Scenario_Session_SoM_Completed;

   --  3.5.3.8 g), 3.5.3.4 e): a session ordered by a balise group is
   --  being established when the engine reaches an announced
   --  radio hole: aborted, its connection released; established again
   --  once the engine has left the hole
   procedure Scenario_Session_Hole_Rows is
      C       : T68.Packet_T;
      Any_Rel : Boolean := False;
      Any_Req : Boolean := False;
   begin
      EVC_Config.Set_Radio_For_Test
        ((Sessions => 1, Engine_Id => 0, others => <>));
      Start_X;
      Order_Group (10, 100, Q_RBC => 1, NID_RBC => 300);
      Add_Group (Group (20, 200));
      C.Q_DIR := 2;
      C.Q_SCALE := 1;
      C.Q_TRACKINIT := 0;
      C.Has_D_TRACKCOND := True;
      C.D_TRACKCOND := 100;
      C.L_TRACKCOND := 200;
      C.M_TRACKCOND := 4;
      Carry (Track_N, 0, C);
      Run_X (15_000);
      Check (R.Being_Established (1)
             and then not EVC_Track_Conditions.Engine_In_Radio_Hole,
             "hole rows: the session ordered at 100 m being established "
             & "before the hole");
      for I in 1 .. 30 loop
         Step_X (1000);
         Any_Rel := Any_Rel or else Released;
         exit when EVC_Track_Conditions.Engine_In_Radio_Hole;
      end loop;
      Check (EVC_Track_Conditions.Engine_In_Radio_Hole
             and then R.Info (1).State = R.Idle and then Any_Rel,
             "hole rows: the engine front end at the start of the radio "
             & "hole: the establishment aborted, the connection released "
             & "(3.5.3.8 g)");
      --  the run goes on in level 2 (3.5.3.4 e is a level 2 condition;
      --  the group's packet 68 is read in level 1)
      EVC_Core.Set_Mode_For_Test (EVC_Core.Mode, EVC_Modes.L2);
      for I in 1 .. 40 loop
         Step_X (1000);
         Any_Req := Any_Req
           or else (for some N in 1 .. Radio_Outputs => Is_Request (N, 1));
         exit when not EVC_Track_Conditions.Engine_In_Radio_Hole;
      end loop;
      Check (not EVC_Track_Conditions.Engine_In_Radio_Hole
             and then Any_Req and then R.Being_Established (1),
             "hole rows: the engine has left the radio hole: the session "
             & "established again in level 2 (3.5.3.4 e)");
      EVC_Config.Set_Radio_For_Test (EVC_Config.Default_Radio);
   end Scenario_Session_Hole_Rows;

   --  3.5.3.4 h): in level 2 outside the start of mission the driver
   --  selects another RBC's contact in the Radio data window: the
   --  session with it established (the one with the former RBC
   --  terminated, 3.5.3.5.2); the same RBC again: no second session
   --  (3.5.3.4.1)
   procedure Scenario_Session_Driver_Contact is
      Other : constant R.RBC_Id_T := (NID_C => 5, NID_RBC => 301);
   begin
      Start_X;
      EVC_Core.Set_Mode_For_Test (EVC_Modes.M_FS, EVC_Modes.L2);
      EVC_Test_Authority.Establish_Session;
      Send (RBC_Entry (0, 5 * 16_384 + 301, "0078"));
      Check (R.In_Session_With (Other)
             and then (for some S in R.Session_T =>
                         R.Being_Established (S)
                         and then R.Info (S).RBC = Other)
             and then R.Info (1).State = R.Terminating,
             "driver contact: the RBC contact selected in level 2 outside "
             & "the start of mission: the session with it being "
             & "established, the former one terminated (3.5.3.4 h)");
      Send (RBC_Entry (0, 5 * 16_384 + 301, "0078"));
      Check ((for all S in R.Session_T =>
                (if R.Info (S).RBC = Other
                 then R.Info (S).State /= R.Idle)),
             "driver contact: the same contact again: no second session "
             & "(3.5.3.4.1)");
   end Scenario_Session_Driver_Contact;


   --  3.16.3.4.1.3: T_NVCONTACT 10 s, train trip as its reaction;
   --  no supervision while the engine overlaps an announced radio hole;
   --  after it, until a new message, the time the engine left the hole
   --  is the reference
   procedure Scenario_Session_Hole_Contact is
      NV : Sim_Telegrams.T3.Packet_T := Sim_Telegrams.National_Values (123);
      C  : T68.Packet_T;
   begin
      Start_X;
      NV.T_NVCONTACT := 10;   -- s
      NV.M_NVCONTACT := 0;    -- train trip
      Order_Group (10, 100, Q_RBC => 1, NID_RBC => 300);
      Carry (Track_N, 1, NV);
      Add_Group (Group (20, 200));
      C.Q_DIR := 2;
      C.Q_SCALE := 1;
      C.Q_TRACKINIT := 0;
      C.Has_D_TRACKCOND := True;
      C.D_TRACKCOND := 100;
      C.L_TRACKCOND := 200;
      C.M_TRACKCOND := 4;
      Carry (Track_N, 0, C);
      Run_X (15_000);
      Establish (1);
      Run_X (35_000);
      --  4.5.2 Figure 1: the supervision of level 2 (the hole read in
      --  level 1)
      EVC_Core.Set_Mode_For_Test (EVC_Modes.M_FS, EVC_Modes.L2);
      Sample (0);
      EVC_Core.Tick (11_000);
      Take;
      Check (EVC_Track_Conditions.Engine_In_Radio_Hole
             and then not EVC_Sessions.T_NVCONTACT_Trip,
             "hole contact: no message for more than T_NVCONTACT while the "
             & "engine overlaps the radio hole: no reaction (3.16.3.4.1.3)");
      for I in 1 .. 40 loop
         Step_X (1000);
         exit when not EVC_Track_Conditions.Engine_In_Radio_Hole;
      end loop;
      Check (not EVC_Track_Conditions.Engine_In_Radio_Hole
             and then not EVC_Sessions.T_NVCONTACT_Trip,
             "hole contact: out of the hole, the latest message older than "
             & "T_NVCONTACT: no reaction, the time of leaving the hole is "
             & "the reference (3.16.3.4.1.3)");
      Sample (0);
      EVC_Core.Tick (11_000);
      Take;
      Check (EVC_Sessions.T_NVCONTACT_Trip,
             "hole contact: T_NVCONTACT after leaving the hole without a "
             & "message: the trip (3.16.3.4.1.3, 3.16.3.4.2 a)");
      Give_Radio_Message (1, Msg (MCat.Track_M24, Now_T (1)));
      Stand;
   end Scenario_Session_Hole_Contact;

   --  3.16.3.3.2: two messages of one cycle, the acknowledgement 146 of
   --  a message 24 with M_ACK and the Train Data 129, carry different
   --  time stamps; the acknowledgement 8 of the 129 is matched on the
   --  stamp it was sent with
   procedure Scenario_Session_Stamp_Increment is
      M   : ETCS_Message.Message_T;
      St  : ETCS_Message.Status_T;
      N9  : Natural;
      N6  : Natural;
      T9  : Unsigned_64 := 0;
      T6  : Unsigned_64 := 0;
   begin
      SoM_To_S3;
      Give_Radio_Event (1, Connection_Set_Up);
      Stand;
      Give_Radio_Message (1, Msg (MCat.Track_M32, Now_T, 0, 7, 48));
      Stand;
      Give_Radio_Message (1, Msg (MCat.Track_M38, Now_T));
      Stand;
      Give_Radio_Message (1, Msg (MCat.Track_M41, Now_T));
      Stand;
      Give_Radio_Message (1, Msg (MCat.Track_M24, Now_T, 1));
      Send (Train_Entry);
      N9 := Output_Of (129);
      N6 := Output_Of (146);
      if N9 > 0 then
         Decode_Radio_Message (N9, M, St);
         T9 := M.Values (3);
      end if;
      if N6 > 0 then
         Decode_Radio_Message (N6, M, St);
         T6 := M.Values (3);
      end if;
      Check (N9 > 0 and then N6 > 0 and then T9 /= T6
             and then (T9 = T6 + 1 or else T6 = T9 + 1)
             and then Unsigned_64 (R.Info (1).Last_Sent)
                      = Unsigned_64'Max (T9, T6),
             "stamps: 146 and 129 of one cycle one unit apart, the "
             & "second above the first (3.16.3.3.2)");
      Ack_Train_Data (N9);
      Check (R.Train_Data_Acknowledged,
             "stamps: the 8 with the stamp the 129 was sent with "
             & "acknowledges it (3.16.3.3.2, 3.18.3.4.1)");
   end Scenario_Session_Stamp_Increment;

   --  3.16.3.4.5 a), 3.14.1.7: the service brake of T_NVCONTACT stays
   --  when national values with a longer T_NVCONTACT are taken while it
   --  is applied; a new message releases it
   procedure Scenario_Session_NVCONTACT_Values is
      NV  : Sim_Telegrams.T3.Packet_T := Sim_Telegrams.National_Values (123);
      NV2 : Sim_Telegrams.T3.Packet_T := Sim_Telegrams.National_Values (123);
   begin
      Start_X;
      NV.T_NVCONTACT := 5;    -- s
      NV.M_NVCONTACT := 1;    -- service brake
      NV2.T_NVCONTACT := 60;
      NV2.M_NVCONTACT := 1;
      Order_Group (10, 100, Q_RBC => 1, NID_RBC => 300);
      Carry (Track_N, 1, NV);
      Add_Group (Group (11, 320));
      Carry (Track_N, 1, NV2);
      Run_X (15_000);
      Establish (1);
      --  4.5.2 Figure 1: the supervision of level 2
      EVC_Core.Set_Mode_For_Test (EVC_Modes.M_FS, EVC_Modes.L2);
      Run_X (30_000, 200);
      Check (EVC_Sessions.Service_Brake,
             "link values: T_NVCONTACT 5 s passed, the service brake");
      Run_X (34_000, 200);
      Check (EVC_National_Values.Current.T_NVCONTACT = 60_000,
             "link values: T_NVCONTACT 60 s taken at 320 m");
      Check (EVC_Sessions.Service_Brake,
             "link values: T_NVCONTACT 60 s taken at 320 m, the service "
             & "brake kept until standstill or a new message (3.16.3.4.5 "
             & "a, 3.14.1.7)");
      Give_Radio_Message (1, Msg (MCat.Track_M24, Now_T (1)));
      Stand;
      Check (not EVC_Sessions.Service_Brake,
             "link values: a new message releases it (3.14.1.7)");
   end Scenario_Session_NVCONTACT_Values;

   --  A group NID at At_M metres with a session management order to
   --  establish a session with RBC NID_RBC (packet 42) when Order, and a
   --  Radio Network transition order to the GSM-R network MN (packet 45)
   --  when Network, or an RBC transition order to RBC To_RBC at D_M
   --  metres (packet 131) when Transition
   procedure Order_Rows_Group (NID       : Natural;
                               At_M      : Integer_64;
                               NID_RBC   : Natural;
                               Order     : Boolean;
                               Network   : Boolean := False;
                               MN        : ETCS_Variables.NID_MN_T := 0;
                               Transition : Boolean := False;
                               D_M       : Natural := 0;
                               To_RBC    : Natural := 0)
   is
      W   : Writer_T;
      Got : Boolean := True;
      P   : TP42.Packet_T;
      N   : ETCS_Track_Packets.P45.Packet_T;
   begin
      Add_Group (Group (NID, At_M));
      if Order then
         P.Q_DIR := 2;
         P.Q_RBC := 1;
         P.NID_C := 5;
         P.NID_RBC := ETCS_Variables.NID_RBC_T (NID_RBC);
         P.NID_RADIO := 16#0077#;
         TP42.Encode (P, W, Got);
         Check (Got, "order rows: packet encoded");
      end if;
      if Network then
         N.Q_DIR := 2;
         N.Q_NETWORKTYPE := 2;
         N.Has_NID_MN := True;
         N.NID_MN := MN;
         ETCS_Track_Packets.P45.Encode (N, W, Got);
         Check (Got, "order rows: packet encoded");
      end if;
      if Transition then
         ETCS_Track_Packets.P131.Encode
           ((NID_PACKET     => 131,
             Q_DIR          => 2,
             L_PACKET       => 0,
             Q_SCALE        => 1,
             D_RBCTR        => ETCS_Variables.D_RBCTR_T (D_M),
             NID_C          => 5,
             NID_RBC        => ETCS_Variables.NID_RBC_T (To_RBC),
             NID_RADIO      => 16#0077#,
             Q_SLEEPSESSION => 0), W, Got);
         Check (Got, "order rows: packet encoded");
      end if;
      Finish_Carry (Track_N, 0, W, Got);
   end Order_Rows_Group;

   --  No session with RBC NID_RBC requested or open
   function No_Session_With (NID_RBC : Natural) return Boolean is
     (for all S in R.Session_T =>
        R.Info (S).State = R.Idle
        or else R.Info (S).RBC.NID_RBC
                /= ETCS_Variables.NID_RBC_T (NID_RBC));

   --  The exceptions of the session orders in 4.8.3 and 4.8.4:
   --  [15] of 4.8.3 (an order to establish a session together with a
   --  Radio Network transition order to a network not registered to:
   --  rejected; to the network registered to: taken), [14] of 4.8.3 (an
   --  order to establish a session with the Accepting RBC of an RBC
   --  transition order received in the same message or stored: rejected,
   --  the handover's), [8] of 4.8.4 with 4.4.8.1.5.3 and 4.4.20.1.13 (in
   --  SH and PS only an RBC transition order at once, for the contact)
   procedure Scenario_Session_Order_Rows is
      use type ETCS_Variables.NID_MN_T;
      MN : ETCS_Variables.NID_MN_T;
   begin
      Start_X;
      Stand;
      Order_Rows_Group (10, 100, 300, Order => True, Network => True,
                        MN => 16#999FFF#);
      Run_X (15_000);
      Check (R.Network.NID_MN = 16#999FFF# and then No_Session_With (300)
             and then not (R.Contact.Known
                           and then R.Contact.RBC.NID_RBC = 300),
             "order rows: an order to establish together with a Radio "
             & "Network transition order to a network not registered to is "
             & "rejected, the network order taken (4.8.3 [15])");
      Start_X;
      Stand;
      MN := R.Network.NID_MN;
      Order_Rows_Group (10, 100, 300, Order => True, Network => True,
                        MN => MN);
      Run_X (15_000);
      Check (R.Info (1).State = R.Connecting
             and then R.Info (1).RBC.NID_RBC = 300,
             "order rows: together with an order to the network registered "
             & "to, the session is requested (4.8.3 [15])");

      Start_X;
      EVC_Core.Set_Mode_For_Test (EVC_Modes.M_SR, EVC_Modes.L2);
      Order_Rows_Group (10, 100, 400, Order => True, Transition => True,
                        D_M => 2000, To_RBC => 400);
      Run_X (15_000);
      Check (EVC_Sessions.RBC_Order_Stored and then No_Session_With (400),
             "order rows: an order to establish with the Accepting RBC of "
             & "an RBC transition order of the same message is rejected "
             & "(4.8.3 [14])");
      Order_Rows_Group (20, 300, 400, Order => True);
      Run_X (35_000);
      Stand;
      Check (EVC_Sessions.RBC_Order_Stored and then No_Session_With (400),
             "order rows: and with the Accepting RBC of the RBC transition "
             & "order stored (4.8.3 [14])");

      Start_X;
      EVC_Core.Set_Mode_For_Test (EVC_Modes.M_SH, EVC_Modes.L2);
      Order_Rows_Group (10, 100, 0, Order => False, Transition => True,
                        D_M => 2000, To_RBC => 400);
      Order_Rows_Group (20, 130, 0, Order => False, Transition => True,
                        D_M => 0, To_RBC => 500);
      Run_X (11_000);
      Stand;
      Check (not EVC_Sessions.RBC_Order_Stored
             and then not (R.Contact.Known
                           and then R.Contact.RBC.NID_RBC = 400),
             "order rows: in SH an RBC transition announcement is rejected "
             & "(4.8.4 [8], 4.4.8.1.5.3)");
      Run_X (15_000);
      Stand;
      Check (not EVC_Sessions.RBC_Order_Stored
             and then R.Contact.Known and then R.Contact.RBC.NID_RBC = 500
             and then No_Session_With (500),
             "order rows: in SH an RBC transition order at once stores the "
             & "RBC contact only, no handover (4.8.4 [8], 4.4.8.1.5.3)");
      Start_X;
      EVC_Core.Set_Mode_For_Test (EVC_Modes.M_PS, EVC_Modes.L2);
      Order_Rows_Group (10, 100, 0, Order => False, Transition => True,
                        D_M => 0, To_RBC => 500);
      Run_X (15_000);
      Check (not EVC_Sessions.RBC_Order_Stored
             and then R.Contact.Known and then R.Contact.RBC.NID_RBC = 500
             and then No_Session_With (500),
             "order rows: in PS the same (4.8.4 [8], 4.4.20.1.13)");
   end Scenario_Session_Order_Rows;

   --  3.6.3.1.3: packet 58 (7.4.2.15) valid for the reverse direction of
   --  the LRBG of its message only is not for this train and is ignored;
   --  valid for the nominal direction it is taken
   procedure Scenario_Report_Parameters_Direction is
      N : Natural;
   begin
      Start_X;
      Order_Group (10, 100, Q_RBC => 1, NID_RBC => 300);
      Add_Group (Group (20, 300));
      Run_X (35_000);
      Establish (1);
      Stand;
      N := EVC_Sessions.Report_Parameters_Taken;
      Give_Radio_Message (1, Report_Parameters (20, 5, 2, Q_DIR => 0));
      Stand_X (1_000);
      Check (EVC_Sessions.Report_Parameters_Taken = N,
             "reports: packet 58 with Q_DIR reverse ignored (3.6.3.1.3, "
             & "7.5.1.103)");
      Give_Radio_Message (1, Report_Parameters (20, 5, 2, Q_DIR => 1));
      Stand_X (1_000);
      Check (EVC_Sessions.Report_Parameters_Taken = N + 1,
             "reports: packet 58 valid for the nominal direction of the "
             & "LRBG taken (3.6.3.1.3)");
   end Scenario_Report_Parameters_Direction;
   --  5.6.2.2 in level 2, Shunting selected at standstill with the session
   --  with RBC 300 established: the request for shunting (130, A045),
   --  "SH authorised" (28, E090), SH (A050); without a mission (SB at S20
   --  of the start of mission) D040 -> D080 -> A095: the mode change
   --  reported (136), S100: the session kept until the RBC's order to
   --  terminate (packet 42 Q_RBC 0 in message 24, 3.5.5.1 a)), A115: 156;
   --  with a mission (SR) D040 -> A100: the End of Mission procedure
   --  (5.5.2.3.1, 5.5.3.1.3 step 2: message 150; 5.5.3.1.4 steps 3, 4: the
   --  RBC's order, 156)
   procedure Scenario_Shunting_L2_Terminated is
      use type EVC_Core.Time_Ms_T;
      Log   : array (1 .. 24) of Natural := (others => 0);
      Count : Natural := 0;

      --  stand for Ms, appending the messages 130, 136, 150 and 156 sent
      --  to session 1 in their order
      procedure Watch (Ms : EVC_Core.Time_Ms_T) is
         Start : constant EVC_Core.Time_Ms_T := EVC_Core.Time_Ms;
      begin
         while EVC_Core.Time_Ms - Start < Ms loop
            Stand;
            for J in 1 .. Radio_Outputs loop
               for NID of Nat_List'(130, 136, 150, 156) loop
                  if Is_Message (J, NID) and then Count < Log'Last then
                     Count := Count + 1;
                     Log (Count) := NID;
                  end if;
               end loop;
            end loop;
         end loop;
      end Watch;

      --  the position in the log of the first NID from From on, 0 if none
      function First (NID : Natural; From : Positive := 1) return Natural is
      begin
         for I in From .. Count loop
            if Log (I) = NID then
               return I;
            end if;
         end loop;
         return 0;
      end First;

      function Image return String is
         S : String (1 .. 4 * Log'Length) := (others => ' ');
      begin
         for I in 1 .. Count loop
            S (4 * I - 3 .. 4 * I) := Log (I)'Image;
         end loop;
         return " sent:" & S (1 .. 4 * Count);
      end Image;

      --  message 28 answering the latest request for shunting, LRBG 10
      function SH_Authorised return Byte_Array is
         W : Writer_T;
         V : ETCS_Message.Value_Array := (others => 0);
      begin
         V (3) := Now_T;
         V (5) := 123;
         V (6) := 10;
         V (7) := Unsigned_64 (EVC_Radio_Authority.SH_Request_Stamp);
         Start_Message (W, MCat.Track_M28, V);
         return Message_Bytes (W);
      end SH_Authorised;

      --  Shunting selected at standstill, granted; the log from there on
      --  (the request goes out in the cycle of the selection)
      procedure Shunting_Granted is
         Before : constant Natural := EVC_Radio_Authority.SH_Requests_Sent;
      begin
         Count := 0;
         Send (Action (7));
         if EVC_Radio_Authority.SH_Requests_Sent > Before then
            Count := 1;
            Log (1) := 130;
         end if;
         Watch (1_000);
         Give_Radio_Message (1, SH_Authorised);
         Watch (500);
      end Shunting_Granted;

      EoM : Natural;
      Req : Natural;
   begin
      --  without a mission: SB at S20
      SoM_L2_At_S20;
      Shunting_Granted;
      Req := First (130);
      Check (EVC_Core.Mode = EVC_Modes.M_SH and then Req > 0
             and then First (136, Req + 1) > 0
             and then First (156) = 0
             and then R.Info (1).State = R.Established,
             "shunting L2: no mission, 130 (A045), SH authorised (E090, "
             & "A050), the mode change reported (D080, A095)" & Image);
      Watch (5_000);
      Check (First (156) = 0 and then R.Info (1).State = R.Established,
             "shunting L2: S100, the session kept while the RBC's order is "
             & "awaited" & Image);
      Give_Radio_Message (1, Terminate_Order (10));
      Watch (1_000);
      Check (First (156) > 0 and then R.Info (1).State = R.Terminating,
             "shunting L2: the RBC's order to terminate, 156 (A115)"
             & Image);
      Give_Radio_Message (1, Msg (MCat.Track_M39, Now_T (1)));
      Watch (1_000);
      Check (R.Info (1).State /= R.Established
             and then EVC_Core.Mode = EVC_Modes.M_SH,
             "shunting L2: the session ended, SH kept (A115 END)" & Image);

      --  with a mission: SR by the start of mission
      SoM_L2_At_S20;
      Send (Action (5));
      Give_Radio_Message (1, SR_Authorisation (500));
      Stand;
      Send (Frame (EVC_DMI_Port.MSG_DRIVER_ACTION, (2, 1, 0, 0, 0)));
      Stand;
      EoM := EVC_Sessions.EoM_Sent;
      Shunting_Granted;
      Req := First (130);
      Check (EVC_Core.Mode = EVC_Modes.M_SH and then Req > 0
             and then First (150, Req + 1) > 0
             and then EVC_Sessions.EoM_Sent = EoM + 1
             and then First (156) = 0
             and then R.Info (1).State = R.Established,
             "shunting L2: a mission, 130, SH authorised, the End of "
             & "Mission reported (D040, A100, 5.5.3.1.3)" & Image);
      Give_Radio_Message (1, Terminate_Order (10));
      Watch (1_000);
      Check (First (156) > 0 and then R.Info (1).State = R.Terminating,
             "shunting L2: the RBC's order to terminate after the End of "
             & "Mission, 156 (5.5.3.1.4 steps 3, 4)" & Image);
      EVC_Config.Set_Radio_For_Test (EVC_Config.Default_Radio);
   end Scenario_Shunting_L2_Terminated;


   --  3.16.3.4.3, 7.5.1.64: the safe radio connection released and set up
   --  again 60 s after T_NVCONTACT expired, the error reported once
   --  re-established (packet 4, M_ERROR 5); no report when a new message
   --  ends the reaction before the release
   procedure Scenario_Contact_Error_Report is
      NV : Sim_Telegrams.T3.Packet_T := Sim_Telegrams.National_Values (123);
      Count, Error : Natural := 0;

      --  Two cycles at standstill, the error reports of each added up
      procedure Step is
         C, E : Natural;
      begin
         for K in 1 .. 2 loop
            Stand;
            Error_Reports (0, C, E);
            Count := Count + C;
            if C > 0 then
               Error := E;
            end if;
         end loop;
      end Step;
   begin
      Start_X;
      NV.T_NVCONTACT := 10;   -- s
      NV.M_NVCONTACT := 2;    -- no reaction
      Order_Group (10, 100, Q_RBC => 1, NID_RBC => 300);
      Carry (Track_N, 1, NV);
      Run_X (15_000);
      Establish (1);
      --  4.5.2 Figure 1: the supervision of level 2
      EVC_Core.Set_Mode_For_Test (EVC_Modes.M_FS, EVC_Modes.L2);
      Stand;
      --  a new message 20 s after the expiry: no release, no report
      Sample (0);
      EVC_Core.Tick (11_000);
      Take;
      Sample (0);
      EVC_Core.Tick (20_000);
      Take;
      Give_Radio_Message (1, Msg (MCat.Track_M24, Now_T (1)));
      Step;
      Sample (0);
      EVC_Core.Tick (50_000);
      Take;
      Step;
      Check (R.Info (1).State = R.Established and then Count = 0,
             "contact error: a new message before the additional delay, "
             & "no release, no M_ERROR 5 (7.5.1.64), got" & Img (Count));
      --  T_NVCONTACT expires, 60 s more: released and set up again
      Sample (0);
      EVC_Core.Tick (11_000);
      Take;
      Sample (0);
      EVC_Core.Tick (60_000);
      Take;
      Step;
      Check (R.Info (1).State = R.Connection_Lost and then Count = 0,
             "contact error: released 60 s after the expiry (3.16.3.4.3), "
             & "nothing reported while the connection is down, got"
             & Img (Count));
      Give_Radio_Event (1, Connection_Set_Up);
      Step;
      Check (R.Info (1).State = R.Established and then Count = 1
             and then Error = 5,
             "contact error: once the connection is re-established, one "
             & "position report with packet 4 M_ERROR 5 (3.16.3.4.3, "
             & "3.16.4.1, 7.5.1.64), got" & Img (Count) & Img (Error));
      Give_Radio_Event (1, Connection_Lost);
      Give_Radio_Event (1, Connection_Set_Up);
      Step;
      Check (Count = 1,
             "contact error: a later loss of the connection set up again "
             & "is not reported again, got" & Img (Count));
   end Scenario_Contact_Error_Report;


   --  3.16.4.1: a balise group error found while the safe radio connection
   --  of the established session is lost is reported once the connection
   --  is set up again; 3.6.5.1.4 l): each error found in the wait gets its
   --  own report, in the order found (8.4.1.5: one packet 4 per message)
   procedure Scenario_Balise_Error_While_Lost is
      Count, First, Error : Natural := 0;

      --  Runs to To_Cm a cycle at a time, the error reports added up, the
      --  M_ERROR of the first and of the last kept
      procedure Run_Errors (To_Cm : Integer_64) is
         C, E : Natural;
      begin
         while Train_Cm < To_Cm loop
            Step_X (1_000);
            Error_Reports (0, C, E);
            if C > 0 and then Count = 0 then
               First := E;
            end if;
            Count := Count + C;
            if C > 0 then
               Error := E;
            end if;
         end loop;
      end Run_Errors;
   begin
      Start_X;
      EVC_Core.Set_Mode_For_Test (Legacy_Mode, EVC_Modes.L2);
      Order_Group (10, 100, Q_RBC => 1, NID_RBC => 300);
      Add_Group (Group (20, 300));
      Track (2).Skip := 1;
      Add_Group (Group (30, 600));
      Track (3).Linked := False;
      Track (3).Skip := 1;
      Run_X (15_000);
      Establish (1);
      Give_Radio_Event (1, Connection_Lost);
      Run_Errors (70_000);
      Check (R.Info (1).State = R.Connection_Lost and then Count = 0,
             "balise error while lost: a linked group's message "
             & "inconsistent at 300 m, an unlinked one's at 600 m, the "
             & "connection lost, nothing sent, got" & Img (Count));
      Give_Radio_Event (1, Connection_Set_Up);
      Run_Errors (75_000);
      Check (Count = 2 and then First = 1 and then Error = 2,
             "balise error while lost: each error reported once the "
             & "connection is set up again, M_ERROR 1 then 2 (3.16.4.1 'as "
             & "soon as the availability of a safe radio connection "
             & "permits', 3.6.5.1.4 l)), got" & Img (Count) & Img (First)
             & Img (Error));
   end Scenario_Balise_Error_While_Lost;

   --  3.5.5.2 a), 3.5.4.5: an order to terminate an established session
   --  whose safe radio connection is lost: 156 due and considered as
   --  sent; 3.5.7.4, Table 2 [6]: the requests to set up the connection
   --  stopped and the "connection status" timer with them, "No
   --  Connection"; 3.5.5.3.1, 3.5.5.3.2: the repetitions, then terminated
   procedure Scenario_Session_Terminate_Lost is
      use type EVC_Sessions.Indication_T;
      Asked : Boolean := False;

      --  Ms standing, the set-up requests of the cycle noted
      procedure Wait (Ms : Natural) is
      begin
         Sample (0);
         EVC_Core.Tick (Ms);
         Take;
         for I in 1 .. Radio_Outputs loop
            Asked := Asked or else Is_Request (I, 1);
         end loop;
      end Wait;
   begin
      Start_X;
      Order_Group (10, 100, Q_RBC => 1, NID_RBC => 300);
      Order_Group (20, 300, Q_RBC => 0, NID_RBC => 300);
      Run_X (15_000);
      Establish (1);
      Give_Radio_Event (1, Connection_Lost);
      Run_X (35_000);
      Check (R.Info (1).State = R.Terminating,
             "terminate lost: the order to terminate read while the "
             & "connection is lost, 156 due (3.5.5.2 a), 3.5.4.5)");
      Wait (45_000);
      Check (not Asked
             and then EVC_Sessions.Indication = EVC_Sessions.No_Connection,
             "terminate lost: no request to set up the connection after "
             & "the order, the connection status timer stopped, ""No "
             & "Connection"" (3.5.7.4, Table 2 [6]), got "
             & Boolean'Image (Asked) & " "
             & EVC_Sessions.Indication_T'Image (EVC_Sessions.Indication));
      for K in 1 .. 4 loop
         Wait (45_000);
      end loop;
      Check (R.Info (1).State = R.Idle and then not Asked,
             "terminate lost: no acknowledgement after the repetitions, "
             & "terminated (3.5.5.3.2), no set-up requested in the wait");
   end Scenario_Session_Terminate_Lost;

   --  3.5.3.4 h), 3.5.3.4.2: in level 2 outside the start of mission the
   --  driver enters the contact of the RBC whose session is terminating
   --  (156 sent): the new session once the 39 has ended the former one
   --  and the connection is released; from the entry until the new
   --  session is established the on-board awaits the RBC, MSG_ONBOARD
   --  waiting 2: the Main window with the hour glass ST05 (DMI 11.2.1.6)
   procedure Scenario_Session_Entry_Terminating is
      Id : Unsigned_32;

      function Other_Active return Boolean is
        (for some S in R.Session_T =>
           S /= 1 and then R.Info (S).State /= R.Idle);
   begin
      Start_X;
      EVC_Core.Set_Mode_For_Test (EVC_Modes.M_SR, EVC_Modes.L2);
      Order_Group (10, 100, Q_RBC => 1, NID_RBC => 300);
      Order_Group (20, 300, Q_RBC => 0, NID_RBC => 300);
      Run_X (15_000);
      Establish (1);
      Stand;
      Check (Onboard_Byte (12) = 0,
             "entry terminating: established, nothing awaited");
      Run_X (35_000);
      Check (R.Info (1).State = R.Terminating,
             "entry terminating: the order to terminate read, 156 sent "
             & "(3.5.5.2 a)");
      Id := Unsigned_32 (R.Info (1).RBC.NID_C) * 16_384
        + Unsigned_32 (R.Info (1).RBC.NID_RBC);
      Send (RBC_Entry (0, Id, "0077"));
      Check (R.Info (1).State = R.Terminating and then not Other_Active
             and then Onboard_Byte (12) = 2,
             "entry terminating: the same RBC entered: no new session "
             & "while terminating (3.5.3.4.2), MSG_ONBOARD waiting 2 (the "
             & "hour glass, DMI 11.2.1.6), got waiting"
             & Natural'Image (Onboard_Byte (12)));
      Give_Radio_Message (1, Msg (MCat.Track_M39, Now_T (1)));
      Stand;
      Stand;
      Check ((for some S in R.Session_T =>
                R.Being_Established (S)
                and then R.Info (S).RBC.NID_RBC = 300)
             and then Onboard_Byte (12) = 2,
             "entry terminating: terminated by the 39, the new session "
             & "being established (3.5.3.4.2), still waiting 2, got"
             & Natural'Image (Onboard_Byte (12)));
      for S in R.Session_T loop
         if R.Being_Established (S) then
            Establish (Natural (S));
         end if;
      end loop;
      Stand;
      Check (Onboard_Byte (12) = 0,
             "entry terminating: the new session established, nothing "
             & "awaited, got waiting" & Natural'Image (Onboard_Byte (12)));
   end Scenario_Session_Entry_Terminating;

   --  3.5.3.4 d): decision of 2026-12-08 (the user): a selection of level
   --  2 in level 2 without a session is taken as 3.5.3.4 d), as the
   --  corrected SUBSET-076 sequence 3180400_04 expects. In level 2 FS at
   --  standstill the RBC orders the termination of the session (message
   --  24, packet 42 Q_RBC 0); the driver then selects level 2: the session
   --  with the stored RBC is requested and the on-board awaits it,
   --  MSG_ONBOARD waiting 2 (DMI Table 50 D5 -> S8, the hour glass ST05)
   --  until it is established. Controls: the same selection with the
   --  session established opens nothing (3.5.3.4.1); a selection of level
   --  1 in level 1 opens nothing.
   procedure Scenario_Session_Level_2_Reselected is
      use type EVC_Modes.Level_T;
      function None_Active return Boolean is
        (for all S in R.Session_T => R.Info (S).State = R.Idle);
      function Opening_300 return Boolean is
        (for some S in R.Session_T =>
           R.Being_Established (S) and then R.Info (S).RBC.NID_RBC = 300);
      procedure Select_Level (Code : Byte) is
      begin
         Send (Frame (EVC_DMI_Port.MSG_DRIVER_ACTION, (11, Code, 0)));
         Stand;
      end Select_Level;
   begin
      Start_X;
      EVC_Core.Set_Mode_For_Test (EVC_Modes.M_FS, EVC_Modes.L2);
      Order_Group (10, 100, Q_RBC => 1, NID_RBC => 300);
      Run_X (15_000);
      Establish (1);
      Stand;
      Check (R.Info (1).State = R.Established and then R.Contact.Valid
             and then R.Contact.RBC.NID_RBC = 300,
             "level 2 reselected: the session with RBC 300 established, "
             & "its contact stored (3.18.4.3.1)");
      Give_Radio_Message (1, Terminate_Order (10));
      Stand;
      Give_Radio_Message (1, Msg (MCat.Track_M39, Now_T (1)));
      Stand;
      Stand;
      Check (None_Active and then EVC_Levels.Level = EVC_Modes.L2
             and then R.Contact.Valid,
             "level 2 reselected: the RBC's termination order carried out "
             & "(3.5.5.2), level 2 kept, the contact still valid "
             & "(3.18.4.3.1)");
      Select_Level (5);
      Check (EVC_Levels.Level = EVC_Modes.L2 and then Opening_300
             and then Onboard_Byte (12) = 2,
             "level 2 reselected: the driver selects level 2 in level 2 "
             & "without a session: the session with the stored RBC "
             & "requested (3.5.3.4 d), decision of 2026-12-08), MSG_ONBOARD "
             & "waiting 2 (DMI Table 50 S8), got waiting"
             & Natural'Image (Onboard_Byte (12)));
      for S in R.Session_T loop
         if R.Being_Established (S) then
            Establish (Natural (S));
         end if;
      end loop;
      Stand;
      Check (Onboard_Byte (12) = 0
             and then (for some S in R.Session_T => R.Established (S)),
             "level 2 reselected: the session established, nothing "
             & "awaited, got waiting" & Natural'Image (Onboard_Byte (12)));

      Select_Level (5);
      Stand;
      Check (Onboard_Byte (12) = 0
             and then not (for some S in R.Session_T =>
                             R.Being_Established (S)),
             "level 2 reselected: the same selection with the session "
             & "established opens nothing (3.5.3.4.1), got waiting"
             & Natural'Image (Onboard_Byte (12)));

      Start_X;
      EVC_Core.Set_Mode_For_Test (EVC_Modes.M_SR, EVC_Modes.L1);
      R.Set_Contact
        ((Known => True, Valid => True,
          RBC   => (NID_C => 123, NID_RBC => 300), Radio => 0));
      Stand;
      Select_Level (4);
      Stand;
      Check (EVC_Levels.Level = EVC_Modes.L1 and then None_Active
             and then Onboard_Byte (12) = 0,
             "level 2 reselected: a selection of level 1 in level 1 opens "
             & "nothing");
   end Scenario_Session_Level_2_Reselected;

   --  3.5.3.4 d), 3.5.3.4.2: the driver's selection of level 2 in level 2
   --  (taken as d) by the decision of 2026-12-08) made while the session
   --  with the stored RBC terminates (156 sent, 39 awaited): the new
   --  session with this RBC is established as soon as the old one is
   --  terminated, by its acknowledgement (3.5.5.2 c) or after the last
   --  repetition of 156 (3.5.5.3.2); meanwhile MSG_ONBOARD waiting 2 (DMI
   --  Table 50 D5 -> S8, the hour glass ST05)
   procedure Scenario_Session_Level_2_Reselected_Terminating is
      function Terminating return Boolean is
        (for some S in R.Session_T => R.Info (S).State = R.Terminating);
      function Opening_300 return Boolean is
        (for some S in R.Session_T =>
           R.Being_Established (S) and then R.Info (S).RBC.NID_RBC = 300);
      function States return String is
        (", sessions " & R.Session_State_T'Image (R.Info (1).State) & " "
         & R.Session_State_T'Image (R.Info (2).State));
      procedure Run (By_Ack : Boolean; Name : String) is
      begin
         Start_X;
         EVC_Core.Set_Mode_For_Test (EVC_Modes.M_FS, EVC_Modes.L2);
         Order_Group (10, 100, Q_RBC => 1, NID_RBC => 300);
         Run_X (15_000);
         Establish (1);
         Stand;
         Give_Radio_Message (1, Terminate_Order (10));
         Stand;
         Check (Terminating and then R.Contact.Valid,
                Name & ": the RBC's termination order carried out, 156 "
                & "sent, 39 awaited (3.5.5.2 a)");
         Send (Frame (EVC_DMI_Port.MSG_DRIVER_ACTION, (11, 5, 0)));
         Stand;
         Check (Onboard_Byte (12) = 2 and then not Opening_300,
                Name & ": the selection of level 2 while the session "
                & "terminates: waiting 2 (DMI Table 50 S8), nothing opened "
                & "before the end of the old session (3.5.3.4.2), got "
                & "waiting" & Natural'Image (Onboard_Byte (12)));
         if By_Ack then
            Give_Radio_Message (1, Msg (MCat.Track_M39, Now_T (1)));
            Stand;
         else
            Stand_X (65_000);
         end if;
         Stand;
         Check (not Terminating and then Opening_300
                and then Onboard_Byte (12) = 2,
                Name & ": the old session terminated (3.5.5.2 c), "
                & "3.5.5.3.2): the session with the stored RBC 300 "
                & "requested (3.5.3.4.2), still waiting 2, got waiting"
                & Natural'Image (Onboard_Byte (12)) & States);
         for S in R.Session_T loop
            if R.Being_Established (S) then
               Establish (Natural (S));
            end if;
         end loop;
         Stand;
         Check (Onboard_Byte (12) = 0
                and then (for some S in R.Session_T => R.Established (S)),
                Name & ": the new session established, nothing awaited, "
                & "got waiting" & Natural'Image (Onboard_Byte (12)));
      end Run;
   begin
      Run (True, "level 2 reselected while terminating (39)");
      Run (False, "level 2 reselected while terminating (no 39)");
   end Scenario_Session_Level_2_Reselected_Terminating;

   --  3.5.3.8 b), 3.5.3.4.2, 5.5.4.1.2: the selection of level 2 of
   --  Scenario_Session_Level_2_Reselected_Terminating kept pending, then
   --  the End of Mission (the desk closed at standstill) before the old
   --  session is terminated: decision of 2026-12-10, the pending session
   --  is cancelled with the establishment it belongs to; no session is
   --  opened after the End of Mission, the hour glass gone; the control:
   --  without the End of Mission the session is requested as before
   procedure Scenario_Session_Level_2_Pending_EoM is
      function Terminating return Boolean is
        (for some S in R.Session_T => R.Info (S).State = R.Terminating);
      function Opening_300 return Boolean is
        (for some S in R.Session_T =>
           R.Being_Established (S) and then R.Info (S).RBC.NID_RBC = 300);
      procedure Run (End_It, By_Ack : Boolean; Name : String) is
         Opened : Boolean := False;
      begin
         Start_X;
         EVC_Core.Set_Mode_For_Test (EVC_Modes.M_FS, EVC_Modes.L2);
         Order_Group (10, 100, Q_RBC => 1, NID_RBC => 300);
         Run_X (15_000);
         Establish (1);
         Stand;
         Give_Radio_Message (1, Terminate_Order (10));
         Stand;
         Send (Frame (EVC_DMI_Port.MSG_DRIVER_ACTION, (11, 5, 0)));
         Stand;
         Check (Terminating and then Onboard_Byte (12) = 2
                and then not Opening_300,
                Name & ": the selection of level 2 kept pending while the "
                & "session terminates, waiting 2 (3.5.3.4.2)");
         if End_It then
            --  the TIU input Cab_A_Active (EVC_Ports) off: End of Mission
            --  (the wait is evaluated with the mode of the cycle's start:
            --  the hour glass goes in the cycle after the one of SB)
            Input (TIU, (Byte (TIU_Signal_T'Pos (Cab_A_Active) + 1), 0));
            Stand;
            Stand;
            Check (EVC_Core.Mode = EVC_Modes.M_SB
                   and then Onboard_Byte (12) = 0,
                   Name & ": the desk closed, SB (End of Mission), the hour "
                   & "glass gone, got waiting"
                   & Natural'Image (Onboard_Byte (12)));
         end if;
         if By_Ack then
            Give_Radio_Message (1, Msg (MCat.Track_M39, Now_T (1)));
            Stand;
         else
            Stand_X (65_000);
         end if;
         for I in 1 .. 8 loop
            Stand;
            Opened := Opened or else Opening_300
              or else (for some S in R.Session_T => R.Established (S));
         end loop;
         if End_It then
            Check (not Opened and then not Terminating
                   and then Onboard_Byte (12) = 0,
                   Name & ": the old session terminated, no session opened "
                   & "after the End of Mission (3.5.3.8 b), 5.5.4.1.2), got "
                   & "waiting" & Natural'Image (Onboard_Byte (12)));
         else
            Check (Opened and then Onboard_Byte (12) = 2,
                   Name & ": control, no End of Mission: the session with "
                   & "the stored RBC 300 requested (3.5.3.4.2), waiting 2");
         end if;
      end Run;
   begin
      Run (True, True, "level 2 pending at the End of Mission (39)");
      Run (True, False, "level 2 pending at the End of Mission (no 39)");
      Run (False, True, "level 2 pending, no End of Mission");
   end Scenario_Session_Level_2_Pending_EoM;

   procedure Scenario_SoM_VBC_Steps is
      --  MSG_DRIVER_DATA kind 8 (Set VBC) or 9 (Remove VBC) with Code
      function VBC_Entry (Kind : Byte; Code : Unsigned_32) return Byte_Array
      is (Frame (EVC_DMI_Port.MSG_DRIVER_DATA,
                 (Kind, Byte (Code and 255),
                  Byte (Shift_Right (Code, 8) and 255),
                  Byte (Shift_Right (Code, 16) and 255),
                  Byte (Shift_Right (Code, 24)))));
      --  NID_VBCMK 5, NID_C 123, T_VBC 3 (DMI 11.3.12.5, 11.3.13.5)
      Set_Code    : constant Unsigned_32 := 5 + 123 * 64 + 3 * 65_536;
      Remove_Code : constant Unsigned_32 := 123 + 5 * 1024;
      --  MSG_ONBOARD national bit 5 of the last cycle is Set (DMI
      --  Table 36 #5, #6: the VBC entries enabled on it), the frame sent
      function Entry_Bit (Set : Boolean) return Boolean is
        (Onboard_Byte (10) /= 16#FF#
         and then ((Onboard_Byte (10) / 32) mod 2 = 1) = Set);
   begin
      EVC_VBC.Clear;
      EVC_Test_Modes.Start_E4;
      Check (Entry_Bit (True),
             "som vbc: S1, the DMI told the VBC entries are taken "
             & "(MSG_ONBOARD national bit 5, 5.4.3.2 S1)");
      Send (Text_Entry (0, "1234"));
      Check (Entry_Bit (False),
             "som vbc: S2, national bit 5 cleared (the level not valid)");
      Send (VBC_Entry (8, Set_Code));
      Check (EVC_VBC.Count = 0,
             "som vbc: a Set VBC at S2 (the level not valid) refused "
             & "(5.4.5.3 i)");
      Check (JRU_Count (28) = 0,
             "som vbc: a refused Set VBC not recorded (SUBSET-027 4.3.1.1: "
             & "no VBC set), got" & JRU_Count (28)'Image);
      Send (Action (11, 4));
      Check (Entry_Bit (True), "som vbc: S10, national bit 5 set");
      Send (VBC_Entry (8, Set_Code));
      Check (EVC_VBC.Covers (123, 5),
             "som vbc: a Set VBC at S10 taken (5.4.5.3 i)");
      Check (JRU_Count (28) = 1,
             "som vbc: the Set VBC taken at S10 recorded (record 28)");
      Send (Action (21));
      Check (Entry_Bit (False),
             "som vbc: S12, national bit 5 cleared during the Train Data "
             & "entry");
      Send (VBC_Entry (9, Remove_Code));
      Check (EVC_VBC.Covers (123, 5),
             "som vbc: a Remove VBC during the Train Data entry (S12) "
             & "refused (5.4.5.3 i)");
      Check (JRU_Count (29) = 0,
             "som vbc: a refused Remove VBC not recorded (SUBSET-027 "
             & "4.3.1.1: no VBC removed), got" & JRU_Count (29)'Image);
      Send (Train_Entry);
      Check (Entry_Bit (False), "som vbc: S13, national bit 5 cleared");
      Send (VBC_Entry (9, Remove_Code));
      Check (EVC_VBC.Covers (123, 5),
             "som vbc: a Remove VBC at S13 (the train running number not "
             & "valid after the Train Data) refused (5.4.3.2 D12)");
      Send (Text_Entry (1, "5678"));
      Check (Entry_Bit (True), "som vbc: S20, national bit 5 set");
      Send (VBC_Entry (9, Remove_Code));
      Check (EVC_VBC.Count = 0,
             "som vbc: a Remove VBC at S20 taken (5.4.5.3 i)");
      Check (JRU_Count (29) = 1,
             "som vbc: the Remove VBC taken at S20 recorded (record 29)");
      Send (Action (5));
      Check (Entry_Bit (False),
             "som vbc: after 'Start' (S21 to S24) national bit 5 cleared");
      EVC_VBC.Clear;
   end Scenario_SoM_VBC_Steps;

   procedure Scenario_SoM_Level_Reentered is
   begin
      SoM_L2_At_S20;
      Check (R.Contact.Known and then R.Contact.Valid
             and then Onboard_Byte (6) / 16 mod 2 = 1,
             "level re-entered: at S20 the RBC contact valid, MSG_ONBOARD "
             & "data bit4");
      Send (Action (11, 5));
      Check (R.Contact.Known and then not R.Contact.Valid
             and then Onboard_Byte (6) / 16 mod 2 = 0,
             "level re-entered: the driver re-enters the level at S20 "
             & "(5.4.5.3 e): the RBC contact valid -> invalid (5.4.3.3 "
             & "Table), MSG_ONBOARD data bit4 cleared, got"
             & Onboard_Byte (6)'Image);
   end Scenario_SoM_Level_Reentered;

   procedure Scenario_Unknown_By_Version is
      Count, Error : Natural := 0;
      T : Unsigned_64;

      --  Two cycles, the error reports of each added up
      procedure Step is
         C, E : Natural;
      begin
         for K in 1 .. 2 loop
            Stand;
            Error_Reports (0, C, E);
            Count := Count + C;
            if C > 0 then
               Error := E;
            end if;
         end loop;
      end Step;

      --  A message K of time stamp Stamp followed by packet 155, a
      --  number chapter 7 does not define (skipped by its L_PACKET)
      procedure Give_Unknown_Packet (K : MCat.Known_Message_T;
                                     Stamp : Unsigned_64) is
         W : Writer_T;
         V : ETCS_Message.Value_Array := (others => 0);
      begin
         V (3) := Stamp;
         Start_Message (W, K, V);
         ETCS_Bits.Write (W, 8, 155);   -- NID_PACKET
         ETCS_Bits.Write (W, 2, 0);     -- Q_DIR
         ETCS_Bits.Write (W, 13, 31);   -- L_PACKET
         ETCS_Bits.Write (W, 8, 0);
         Give_Radio_Message (1, Message_Bytes (W));
      end Give_Unknown_Packet;

      --  A message of NID_MESSAGE 255, which 8.5.3 does not list
      procedure Give_Unknown_Message (Stamp : Unsigned_64) is
         M : Byte_Array := Msg (MCat.Track_M24, Stamp);
      begin
         M (M'First) := 255;
         Give_Radio_Message (1, M);
      end Give_Unknown_Message;
   begin
      Start_X;
      Order_Group (10, 100, Q_RBC => 1, NID_RBC => 300);
      Run_X (15_000);
      --  an RBC of 3.1: only differing by Y from the on-board's 3.0
      Establish (1, V => 49);
      T := Now_T (100);
      Give_Unknown_Packet (MCat.Track_M24, T);
      Step;
      Check (Count = 0,
             "unknown by version: RBC 3.1, packet 155 in message 24, which "
             & "takes optional packets (8.4.4.4.1): ignored, no report "
             & "(3.17.3.11 c)), got" & Img (Count));
      Give_Unknown_Packet (MCat.Track_M15, T + 10);
      Step;
      Check (Count = 1 and then Error = 3,
             "unknown by version: RBC 3.1, packet 155 in message 15, which "
             & "takes none (8.4.4.4.1): inconsistent, M_ERROR 3 (7.3.3.4, "
             & "3.16.3.1.1.2), got" & Img (Count) & Img (Error));
      Give_Unknown_Message (T + 20);
      Step;
      Check (Count = 1,
             "unknown by version: RBC 3.1, NID_MESSAGE 255 ignored, no "
             & "report (3.17.3.11 b), 8.4.4.1.1), got" & Img (Count));
      --  the same RBC of 3.0, the on-board's own version
      EVC_Radio.Set_Version (1, 48);
      Give_Unknown_Packet (MCat.Track_M24, T + 30);
      Step;
      Check (Count = 2 and then Error = 3,
             "unknown by version: RBC 3.0, packet 155 in message 24: "
             & "inconsistent, M_ERROR 3 (7.3.3.4), got" & Img (Count)
             & Img (Error));
      Give_Unknown_Packet (MCat.Track_M15, T + 40);
      Step;
      Check (Count = 3 and then Error = 3,
             "unknown by version: RBC 3.0, packet 155 in message 15: "
             & "inconsistent, M_ERROR 3 (7.3.3.4), got" & Img (Count)
             & Img (Error));
      Give_Unknown_Message (T + 50);
      Step;
      Check (Count = 4 and then Error = 3,
             "unknown by version: RBC 3.0, NID_MESSAGE 255 an invalid "
             & "value, M_ERROR 3 (8.4.4.1.1, 3.16.3.1.1.2), got"
             & Img (Count) & Img (Error));
   end Scenario_Unknown_By_Version;

   procedure Scenario_Order_Not_Executable is
      use type EVC_Config.Network_Type_T;
   begin
      --  both radio systems installed, the type FRMCS+GSM-R stored, the
      --  FRMCS on-board not registered (the port reports none)
      EVC_Config.Set_Radio_For_Test
        ((Sessions => 1, Engine_Id => 76_000,
          Systems => EVC_Config.Both_Systems,
          Default_Type => EVC_Config.FRMCS_GSMR,
          Default_MN => 16#262FFF#, Phones => <>));
      Start_X;
      Order_Group (10, 100, Q_RBC => 1, NID_RBC => 300);
      Order_Group (12, 400, Q_RBC => 1, NID_RBC => 300);
      Run_X (15_000);
      Check (not EVC_Sessions.Network_Ready
             and then R.Info (1).State = R.Idle
             and then R.Contact.Known and then R.Contact.RBC.NID_RBC = 300,
             "order not executable: a packet 42 while FRMCS is not "
             & "registered (3.5.6.7 b)): no session, no request; the RBC "
             & "contact stored (4.10.1.4.2 b))");
      --  the Radio Network transition order of a later group: GSM-R
      EVC_Sessions.Take_Network_Order (2, 16#262FFF#);
      Run_X (35_000);
      Check (R.Network.Net_Type = EVC_Config.GSMR
             and then EVC_Sessions.Network_Ready
             and then R.Info (1).State = R.Idle,
             "order not executable: the type GSM-R stored, the mobile "
             & "registered: the earlier order leads to no request (3.5.6.7)");
      Run_X (45_000);
      Check (R.Info (1).State /= R.Idle,
             "order not executable: the next packet 42 opens the session "
             & "(3.5.3.4 b))");
      EVC_Config.Set_Radio_For_Test (EVC_Config.Default_Radio);
   end Scenario_Order_Not_Executable;

   procedure Scenario_Session_TRN_Older_RBC is
      --  A level 2 start of mission with the Train Data and the train
      --  running number entered before the RBC contact, a session with
      --  an RBC of version V, the train accepted (41); then the driver
      --  enters a new number, then the RBC sends one (packet 140)
      procedure Run (V : Unsigned_64) is
         Tag  : constant String := " (RBC version" & V'Image & ")";
         X1   : constant Boolean := V < 32;
         Old  : constant Boolean := V < 34;
         M    : ETCS_Message.Message_T;
         St   : ETCS_Message.Status_T := ETCS_Message.Accepted;
         N    : Natural;
         N129 : Natural;
         P11  : Boolean := False;
         P5   : Boolean := False;
         W    : Writer_T;
         Vals : ETCS_Message.Value_Array := (others => 0);
         OK   : Boolean;
      begin
         EVC_Config.Set_Radio_For_Test
           ((Sessions => 1, Engine_Id => 76_000, others => <>));
         EVC_Test_Modes.Start_E4;
         Send (Text_Entry (0, "1234"));
         Send (Train_Entry);
         Send (Text_Entry (1, "5678"));
         Send (Action (11, 5));
         Send (RBC_Entry (0, 5 * 16_384 + 300, "0077"));
         Give_Radio_Event (1, Connection_Set_Up);
         Stand;
         Give_Radio_Message (1, Msg (MCat.Track_M32, Now_T, 0, 7, V));
         Stand;
         N := Output_Of (157);
         N129 := Output_Of (129);
         if N > 0 then
            Decode_Radio_Message (N, M, St, Natural (V));
            for I in 1 .. M.Count loop
               P11 := P11 or else M.Index (I).NID = 11;
               P5 := P5 or else M.Index (I).NID = 5;
            end loop;
         end if;
         Check (EVC_Train_Data.Valid
                and then EVC_Mission."=" (EVC_Mission.TRN_Status,
                                          EVC_Mission.Valid)
                and then N > 0 and then St = ETCS_Message.Accepted
                and then P11 = not Old and then P5 = not X1
                and then (if Old then N129 > N else N129 = 0),
                "TRN older RBC: the SoM position report with the Train "
                & "Data (packet 11) from 2.2, else a 129 after it "
                & "(6.6.3.4.3.1, 6.6.5.3.5, 6.6.5.4.4), the packet 5 but "
                & "to X = 1 (6.6.3.4.5 XXX5)" & Tag & ", got" & N'Image
                & N129'Image & P11'Image & P5'Image);
         if not Old then
            Give_Radio_Message (1, Msg (MCat.Track_M38, Now_T));
            Stand;
         end if;
         Give_Radio_Message (1, Msg (MCat.Track_M41, Now_T));
         Stand;
         Send (Text_Entry (1, "777"));
         N129 := Output_Of (129);
         Check ((if X1 then N129 > 0 and then TRN_In (136, Natural (V)) = 0
                 else N129 = 0 and then TRN_In (136, Natural (V)) = 16#777F_FFFF#),
                "TRN older RBC: the number entered sent as the Train Data "
                & "to X = 1 (6.6.3.4.2), as a packet 5 to the others "
                & "(3.18.4.5.4)" & Tag & ", got" & N129'Image
                & TRN_In (136, Natural (V))'Image);
         Vals (3) := Now_T;
         Vals (5) := 123;
         Vals (6) := 10;
         Start_Message (W, MCat.Track_M24, Vals);
         ETCS_Track_Packets.P140.Encode
           ((NID_PACKET => 140, Q_DIR => 2, L_PACKET => 0,
             NID_OPERATIONAL => 16#1234_FFFF#), W, OK);
         Give_Radio_Message (1, Message_Bytes (W));
         Stand;
         Check (OK and then EVC_Mission.TRN_From_RBC
                and then Output_Of (129) = 0 and then TRN_In (136, Natural (V)) = 0,
                "TRN older RBC: the RBC's number sends no Train Data and "
                & "no packet 5 (6.6.3.4.3, 3.18.4.5.4.1)" & Tag);
      end Run;
   begin
      Run (16);
      Run (17);
      Run (32);
      Run (33);
      Run (34);
      Run (48);
      EVC_Config.Set_Radio_For_Test (EVC_Config.Default_Radio);
   end Scenario_Session_TRN_Older_RBC;

   procedure Scenario_Text_Ack_Older_RBC is
      --  In level 1 a session with RBC 300 of version V ordered by the
      --  group 10; the group 20 at 300 m (of 3.0) gives a fixed text whose
      --  acknowledgement is to be reported to RBC 300; the driver
      --  acknowledges it
      procedure Run (V : Unsigned_64) is
         Tag : constant String := " (RBC version" & V'Image & ")";
         C   : Sim_Telegrams.Text_Conditions_T;
         P   : ETCS_Track_Packets.P74.Packet_T;
         W   : Writer_T;
         OK  : Boolean;
      begin
         Start_X;
         EVC_Core.Set_Mode_For_Test (Legacy_Mode, EVC_Modes.L1);
         Order_Group (10, 100, Q_RBC => 1, NID_RBC => 300);
         C.L_M := 1000;
         P := Sim_Telegrams.Fixed_Text (0, C);
         P.Q_TEXTCONFIRM := 1;
         P.Has_Q_CONFTEXTDISPLAY := True;
         P.Q_TEXTREPORT := 1;
         P.Has_NID_TEXTMESSAGE := True;
         P.NID_TEXTMESSAGE := 7;
         P.NID_C := 5;
         P.NID_RBC := 300;
         Add_Group (Group (20, 300));
         ETCS_Track_Packets.P74.Encode (P, W, OK);
         Finish_Carry (Track_N, 0, W, OK);
         Run_X (15_000);
         Establish (1, V);
         Run_X (35_000);
         Check (OK and then R.Info (1).State = R.Established
                and then EVC_Text_Messages.Displayed = 1,
                "text report older RBC: the session established, the text "
                & "shown" & Tag);
         Ack_Text (1);
         Check ((Output_Of (158) > 0) = (V >= 32),
                "text report older RBC: the acknowledgement reported to an "
                & "RBC from 2.0 on (3.12.3.5.2), not to one of X = 1 "
                & "(6.6.3.4.1.5)" & Tag);
      end Run;
   begin
      Run (16);
      Run (17);
      Run (32);
      Run (48);
   end Scenario_Text_Ack_Older_RBC;

   procedure Scenario_EoM_Older_RBC is
      use type EVC_Core.Time_Ms_T;

      --  stand for Ms, counting the messages 150 and 156 sent
      procedure Watch (Ms : EVC_Core.Time_Ms_T; N150, N156 : in out Natural)
      is
         Start : constant EVC_Core.Time_Ms_T := EVC_Core.Time_Ms;
      begin
         while EVC_Core.Time_Ms - Start < Ms loop
            Stand;
            for J in 1 .. Radio_Outputs loop
               if Is_Message (J, 150) then
                  N150 := N150 + 1;
               end if;
               if Is_Message (J, 156) then
                  N156 := N156 + 1;
               end if;
            end loop;
         end loop;
      end Watch;

      --  The level 2 start of mission with an RBC of version V to SR,
      --  then the desk closed (SB, 5.5.2.1.1); Order: the RBC's order to
      --  terminate after the first repetition, else no answer
      procedure Run (V : Unsigned_64; Order : Boolean) is
         Tag  : constant String :=
           " (RBC version" & V'Image & ", order " & Order'Image & ")";
         Old  : constant Boolean := V < 35;
         X    : constant Natural := Natural (V / 16);
         N150 : Natural := 0;
         N156 : Natural := 0;
      begin
         SoM_L2_At_S20 (V);
         Send (Action (5));
         Give_Radio_Message (1, SR_Authorisation (500));
         Stand;
         Send (Frame (EVC_DMI_Port.MSG_DRIVER_ACTION, (2, 1, 0, 0, 0)));
         Stand;
         Input (TIU, (Byte (TIU_Signal_T'Pos (Cab_A_Active) + 1), 0));
         Watch (1_000, N150, N156);
         Check (EVC_Core.Mode = EVC_Modes.M_SB
                and then Natural (EVC_System_Version.Operated) = X
                and then N150 = 1 and then N156 = 0,
                "EoM older RBC: the desk closed in SR, SB, the 150 "
                & "(5.5.3.1.3 step 2)" & Tag & ", got"
                & EVC_System_Version.Operated'Image & N150'Image
                & N156'Image);
         Watch (15_000, N150, N156);
         Check ((if Old then N150 = 2 else N150 = 1) and then N156 = 0
                and then R.Info (1).State = R.Established,
                "EoM older RBC: after the desk closure the 150 repeated "
                & "after 15 s with X = 1 or an RBC of 2.0 .. 2.2 (6.6.2.3.3, "
                & "6.6.2.3.5, 6.6.4.3.2), not with 3.0 (5.5.3.1.3 end of "
                & "procedure), the session kept" & Tag & ", got"
                & N150'Image & N156'Image);
         if Order then
            Give_Radio_Message (1, Terminate_Order (10));
            Watch (1_000, N150, N156);
            Check (N156 = 1 and then R.Info (1).State = R.Terminating,
                   "EoM older RBC: the RBC's request, the session "
                   & "terminated (step 3, step 4)" & Tag & ", got"
                   & N156'Image);
            Watch (45_000, N150, N156);
            Check ((if Old then N150 = 2 else N150 = 1),
                   "EoM older RBC: no 150 after the RBC's request" & Tag
                   & ", got" & N150'Image);
         else
            Watch (30_000, N150, N156);
            Check ((if Old then N150 = 4 else N150 = 1) and then N156 = 0,
                   "EoM older RBC: three repetitions 15 s apart (A.3.1) "
                   & Tag & ", got" & N150'Image & N156'Image);
            Watch (15_000, N150, N156);
            Check ((if Old then N156 = 1 and then N150 = 4
                    else N156 = 0 and then N150 = 1
                         and then R.Info (1).State = R.Established),
                   "EoM older RBC: no request 15 s after the last "
                   & "repetition, the session terminated by the on-board "
                   & "(5.5.4.1.1, kept by 6.6.2.3.5: decision), with 3.0 "
                   & "the session kept" & Tag & ", got" & N150'Image
                   & N156'Image);
         end if;
      end Run;
   begin
      Run (16, False);
      Run (16, True);
      Run (33, False);
      Run (48, False);
      Run (48, True);
      EVC_Config.Set_Radio_For_Test (EVC_Config.Default_Radio);
   end Scenario_EoM_Older_RBC;

   procedure Scenario_SoM_Report_Consist_Older_RBC is
      --  A level 2 start of mission without Train Data, the safe consist
      --  length available from the train interface and the train running
      --  number entered before the RBC contact, a session with an RBC of
      --  version V: the packets of the 157
      procedure Run (V : Unsigned_64) is
         Tag : constant String := " (RBC version" & V'Image & ")";
         M   : ETCS_Message.Message_T;
         St  : ETCS_Message.Status_T := ETCS_Message.Truncated;
         N   : Natural;
         P10 : Boolean := False;
         P11 : Boolean := False;
         P5  : Boolean := False;
      begin
         EVC_Config.Set_Radio_For_Test
           ((Sessions => 1, Engine_Id => 76_000, others => <>));
         EVC_Test_Modes.Start_E4;
         Send (Text_Entry (0, "1234"));
         EVC_Core.Handle_Input (TIU, Consist_Frame (20, 19, 21, 400, 398, 402));
         Stand;
         Send (Text_Entry (1, "5678"));
         Send (Action (11, 5));
         Send (RBC_Entry (0, 5 * 16_384 + 300, "0077"));
         Give_Radio_Event (1, Connection_Set_Up);
         Stand;
         Give_Radio_Message (1, Msg (MCat.Track_M32, Now_T, 0, 7, V));
         Stand;
         N := Output_Of (157);
         if N > 0 then
            Decode_Radio_Message (N, M, St, Natural (V));
            for I in 1 .. M.Count loop
               P10 := P10 or else M.Index (I).NID = 10;
               P11 := P11 or else M.Index (I).NID = 11;
               P5 := P5 or else M.Index (I).NID = 5;
            end loop;
         end if;
         Check (not EVC_Train_Data.Valid
                and then EVC_Train_Data.Consist_Available
                and then N > 0 and then St = ETCS_Message.Accepted
                and then P10 = (V >= 35) and then not P11
                and then P5 = (V >= 32),
                "SoM report older RBC: the safe consist length (packet 10) "
                & "from 2.3 on (A33, A34), deleted to 2.2 (6.6.5.5.4, "
                & "6.6.5.5.6 [3]), 2.1, 2.0 and X = 1 (6.6.3.4.5 [7]); the "
                & "train running number (packet 5) but to X = 1" & Tag
                & ", got" & N'Image & " " & St'Image & P10'Image
                & P11'Image & P5'Image);
      end Run;
   begin
      Run (16);
      Run (32);
      Run (33);
      Run (34);
      Run (35);
      Run (48);
      EVC_Config.Set_Radio_For_Test (EVC_Config.Default_Radio);
   end Scenario_SoM_Report_Consist_Older_RBC;

   procedure Scenario_Session_RIU_Peer is
      package Cat renames ETCS_Catalogue;
      use type Cat.Packet_Kind_T;
      use type Cat.Sender_T;
      T : Unsigned_64;

      --  Message K of time stamp T with the packets P1 and P2 (random
      --  valid ones; P2 none when it is P1) on session 1, one cycle;
      --  the status the codec gave it (by EVC_Received's counts)
      function Given (K      : MCat.Known_Message_T;
                      P1, P2 : Cat.Known_Kind_T) return ETCS_Message.Status_T
      is
         W  : Writer_T;
         V  : ETCS_Message.Value_Array := (others => 0);
         OK : Boolean;
         A  : constant Natural :=
           EVC_Received.Message_Count (ETCS_Message.Accepted);
         S  : constant Natural :=
           EVC_Received.Message_Count (ETCS_Message.Wrong_Sender);
      begin
         T := T + 10;
         V (3) := T;
         Start_Message (W, K, V);
         ETCS_Language_Random.Write_Random
           (P1, ETCS_Language_Random.Min_Values,
            ETCS_Language_Random.One_Item, W, OK);
         if P2 /= P1 then
            ETCS_Language_Random.Write_Random
              (P2, ETCS_Language_Random.Min_Values,
               ETCS_Language_Random.One_Item, W, OK);
         end if;
         Give_Radio_Message (1, Message_Bytes (W));
         Stand;
         return
           (if EVC_Received.Message_Count (ETCS_Message.Accepted) > A
            then ETCS_Message.Accepted
            elsif EVC_Received.Message_Count (ETCS_Message.Wrong_Sender) > S
            then ETCS_Message.Wrong_Sender
            else ETCS_Message.Invalid_Value);
      end Given;

      --  A message 24 with a packet 72 of 2.0, 2.1 whose two levels are
      --  M_LEVELTEXTDISPLAY 5 (6.5.1.5.27.4 "no level"; 7.5.1.66 spare)
      function Given_72 return ETCS_Message.Status_T is
         W  : Writer_T;
         V  : ETCS_Message.Value_Array := (others => 0);
         P  : ETCS_Track_Packets.P72_V2_0.Packet_T;
         OK : Boolean;
         A  : constant Natural :=
           EVC_Received.Message_Count (ETCS_Message.Accepted);
      begin
         T := T + 10;
         V (3) := T;
         Start_Message (W, MCat.Track_M24, V);
         P.M_LEVELTEXTDISPLAY := 5;
         P.M_LEVELTEXTDISPLAY_2 := 5;
         P.L_TEXT := 1;
         P.X_TEXT_List (P.X_TEXT_List'First) := 65;
         ETCS_Track_Packets.P72_V2_0.Encode (P, W, OK);
         Give_Radio_Message (1, Message_Bytes (W));
         Stand;
         return
           (if EVC_Received.Message_Count (ETCS_Message.Accepted) > A
            then ETCS_Message.Accepted else ETCS_Message.Wrong_Sender);
      end Given_72;

      St : ETCS_Message.Status_T;
   begin
      Start_X;
      Order_Group (10, 100, Q_RBC => 1, NID_RBC => 300);
      Run_X (15_000);
      --  the session being set up made an RIU's (the order of a packet
      --  133 is not taken yet), then established
      R.Set_Peer (1, R.Info (1).RBC, R.Info (1).Radio, Cat.RIU);
      Establish (1);
      T := Now_T (100);
      Check (R.Established (1) and then R.Info (1).Peer = Cat.RIU
             and then R.Supervising = R.No_Session,
             "RIU peer: the session with the RIU established, no role of "
             & "3.15.1 (it supervises nothing, 3.9.3.9)");
      St := Given (MCat.Track_M37, Cat.Track_P136, Cat.Track_P12);
      Check (St = ETCS_Message.Accepted,
             "RIU peer: message 37 (infill MA, 8.5.3 RIU) from the RIU "
             & "accepted by the codec, got " & St'Image);
      St := Given (MCat.Track_M3, Cat.Track_P15, Cat.Track_P15);
      Check (St = ETCS_Message.Wrong_Sender,
             "RIU peer: message 3 (8.5.3 RBC) from the RIU refused as "
             & "Wrong_Sender, got " & St'Image);
      St := Given (MCat.Track_M24, Cat.Track_P143, Cat.Track_P143);
      Check (St = ETCS_Message.Accepted,
             "RIU peer: packet 143 (7.4.2.37.1 RIU) in a message 24 from "
             & "the RIU accepted, got " & St'Image);
      --  an RIU of 2.1 (6.5.2.3.11.1)
      R.Set_Version (1, 33);
      St := Given_72;
      Check (St /= ETCS_Message.Accepted,
             "RIU peer: packet 72 of 2.1 with M_LEVELTEXTDISPLAY 5 from an "
             & "RIU of 2.1 refused (packet 72 by balise and RBC; no reader "
             & "of the old level coding for an RIU, 6.5.2.3.11.1), got "
             & St'Image);
      R.Set_Version (1, 48);
      --  the same session an RBC's
      R.Set_Peer (1, R.Info (1).RBC, R.Info (1).Radio, Cat.RBC);
      St := Given (MCat.Track_M37, Cat.Track_P136, Cat.Track_P12);
      Check (St = ETCS_Message.Wrong_Sender,
             "RIU peer: message 37 from an RBC refused as Wrong_Sender, got "
             & St'Image);
      St := Given (MCat.Track_M24, Cat.Track_P143, Cat.Track_P143);
      Check (St = ETCS_Message.Wrong_Sender,
             "RIU peer: packet 143 from an RBC refused as Wrong_Sender, got "
             & St'Image);
   end Scenario_Session_RIU_Peer;

   --  A group NID at At_M metres with a packet 133 (Q_RIU 1) for the RIU
   --  NID_RIU of country 5 on the number 16#0088# at D_M metres, after a
   --  packet 45 to the GSM-R network MN when Network; Q_RIU 0: the order
   --  to terminate the session with that RIU; the next main signal
   --  balise group of country 123 (Country) and identity 99, or NMBG
   --  when not 0, linked from this one at Link_M metres when Link_M > 0,
   --  and the group Then_BG linked Then_M metres after it when Then_M > 0
   procedure RIU_Group (NID     : Natural;
                        At_M    : Integer_64;
                        NID_RIU : Natural;
                        D_M     : Natural := 0;
                        Network : Boolean := False;
                        MN      : ETCS_Variables.NID_MN_T := 0;
                        Q_RIU   : ETCS_Variables.Q_RIU_T := 1;
                        NMBG    : Natural := 0;
                        Link_M  : Natural := 0;
                        Then_M  : Natural := 0;
                        Then_BG : Natural := 0)
   is
      W   : Writer_T;
      Got : Boolean := True;
      P   : ETCS_Track_Packets.P133.Packet_T;
      N   : ETCS_Track_Packets.P45.Packet_T;
   begin
      if Link_M > 0 and then Then_M > 0 then
         Add_Group (With_Links (Group (NID, At_M),
                                Link_To ((Link_M, Then_M), (NMBG, Then_BG))));
      elsif Link_M > 0 then
         Add_Group (With_Links (Group (NID, At_M),
                                Link_To ((1 => Link_M), (1 => NMBG))));
      else
         Add_Group (Group (NID, At_M));
      end if;
      if Network then
         N.Q_DIR := 2;
         N.Q_NETWORKTYPE := 2;
         N.Has_NID_MN := True;
         N.NID_MN := MN;
         ETCS_Track_Packets.P45.Encode (N, W, Got);
         Check (Got, "RIU order: packet 45 encoded");
      end if;
      P.Q_DIR := 2;
      P.Q_SCALE := 1;
      P.Q_RIU := Q_RIU;
      P.NID_C := 5;
      P.NID_RIU := ETCS_Variables.NID_RIU_T (NID_RIU);
      P.NID_RADIO := 16#0088#;
      P.D_INFILL := ETCS_Variables.D_INFILL_T (D_M);
      P.NID_C_2 := 123;
      P.NID_BG := ETCS_Variables.NID_BG_T (if NMBG = 0 then 99 else NMBG);
      ETCS_Track_Packets.P133.Encode (P, W, Got);
      Check (Got, "RIU order: packet 133 encoded");
      Finish_Carry (Track_N, 0, W, Got);
   end RIU_Group;

   --  Session S is set up with the RIU NID_RIU on 16#0088#
   function RIU_Connecting (S : R.Session_T; NID_RIU : Natural)
     return Boolean
   is (R.Info (S).State = R.Connecting
       and then ETCS_Catalogue."=" (R.Info (S).Peer, ETCS_Catalogue.RIU)
       and then R.Info (S).RBC
                  = (NID_C => 5, NID_RBC => ETCS_Variables.NID_RBC_T (NID_RIU))
       and then R.Info (S).Radio = 16#0088#);

   function No_Session return Boolean is
     (for all S in R.Session_T => R.Info (S).State = R.Idle);

   procedure Scenario_Session_RIU_Order is
      use type ETCS_Catalogue.Sender_T;
      use type EVC_Modes.Level_T;
      MN : ETCS_Variables.NID_MN_T;
   begin
      --  level 1 FS: the group at 100 m, the location at 150 m
      Start_X;
      RIU_Group (10, 100, 1616, D_M => 50);
      Run_X (14_000);
      Check (No_Session,
             "RIU order: no set-up before the location (3.9.3.5)");
      Run_X (17_000);
      Check (RIU_Connecting (1, 1616) and then R.Info (2).State = R.Idle,
             "RIU order: at the location the set-up to the RIU on its "
             & "number (3.9.3.5 b), 3.9.3.4)");
      Give_Radio_Event (1, Connection_Set_Up);
      Stand;
      Check (Radio_Outputs = 1 and then Is_Message (1, 155)
             and then R.Info (1).State = R.Initiating,
             "RIU order: connection set up, message 155 (3.5.3.7 b)");
      Give_Radio_Message (1, Msg (MCat.Track_M32, Now_T, 0, 7, 48));
      Stand;
      Check (Radio_Outputs = 2 and then Is_Message (1, 159)
             and then Is_Message (2, 153)
             and then R.Info (1).State = R.Established
             and then R.Supervising = R.No_Session,
             "RIU order: the 32 answered by the 159 and the 153 of the "
             & "area's entry alone, no role, no Train Data, no 136 "
             & "(3.5.3.7 d), 8.5.3)");
      Give_Radio_Message (1, Msg (MCat.Track_M38, Now_T));
      Stand;

      --  a second order naming another RIU: the first one's session
      --  terminated (a)), the second's set up in the free session (b))
      RIU_Group (20, 300, 1717);
      Run_X (31_000);
      Check (R.Info (1).State = R.Terminating
             and then RIU_Connecting (2, 1717),
             "RIU order: a second order, the session with the first RIU "
             & "terminated, the second requested (3.9.3.5 a), b))");

      --  no free session: the order held until one is
      Give_Radio_Event (2, Connection_Set_Up);
      Stand;
      Give_Radio_Message (2, Msg (MCat.Track_M32, Now_T, 0, 7, 48));
      Stand;
      Give_Radio_Message (2, Msg (MCat.Track_M38, Now_T));
      Stand;
      RIU_Group (30, 400, 1818);
      Run_X (41_000);
      Check (R.Info (1).State = R.Terminating
             and then R.Info (2).State = R.Terminating
             and then R.Info (2).Peer = ETCS_Catalogue.RIU,
             "RIU order: a third order with both sessions in use: the "
             & "second RIU's session terminated, nothing set up");
      Give_Radio_Message (1, Msg (MCat.Track_M39, Now_T (1)));
      Stand;
      Check (RIU_Connecting (1, 1818),
             "RIU order: held, the session with the third RIU set up as "
             & "soon as a session is free (3.9.3.5 b))");

      --  level 2: rejected (4.8.3)
      Start_X;
      EVC_Core.Set_Mode_For_Test (EVC_Modes.M_FS, EVC_Modes.L2);
      RIU_Group (10, 100, 1616);
      Run_X (15_000);
      Check (No_Session, "RIU order: rejected in level 2 (4.8.3)");

      --  level 2 with level 1 announced at 600 m: kept (4.8.3 [1]),
      --  executed at the transition
      Start_X;
      EVC_Core.Set_Mode_For_Test (EVC_Modes.M_FS, EVC_Modes.L2);
      Add_Group (Group (10, 100));
      Carry (Track_N, 0,
             EVC_Test_Levels.Order (ETCS_Variables.M_LEVELTR_Level_1, 500));
      RIU_Group (20, 200, 1616);
      Run_X (50_000);
      Check (No_Session and then EVC_Levels.Level = EVC_Modes.L2,
             "RIU order: in level 2 with level 1 announced, no set-up "
             & "before the transition (4.8.3 [1])");
      Run_X (65_000);
      Check (EVC_Levels.Level = EVC_Modes.L1
             and then RIU_Connecting (1, 1616),
             "RIU order: kept in the transition buffer, the set-up in "
             & "level 1 (4.8.3 [1], 4.8.5)");
      Run_X (90_000);
      Check (RIU_Connecting (1, 1616),
             "RIU order: the min safe rear end past the level 2 border does "
             & "not abort the RIU's session (3.5.3.8 d): an RBC's)");

      --  SH: rejected (4.8.4)
      Start_X;
      EVC_Core.Set_Mode_For_Test (EVC_Modes.M_SH, EVC_Modes.L1);
      RIU_Group (10, 100, 1616);
      Run_X (15_000);
      Check (No_Session, "RIU order: rejected in SH (4.8.4)");

      --  no mobile registered: no request, then or later (3.5.6.8)
      Start_X;
      Give_Radio_Event (1, Registration_Failed);
      Give_Radio_Event (2, Registration_Failed);
      Stand;
      RIU_Group (10, 100, 1616);
      Run_X (15_000);
      Check (No_Session,
             "RIU order: no request without a registered mobile (3.5.6.8)");
      Give_Radio_Event (1, Registered);
      Stand;
      Check (No_Session,
             "RIU order: and none after the registration (3.5.6.8)");

      --  with a packet 45 to a network not registered to: rejected
      --  (4.8.3 [15]); to the one registered to: taken
      Start_X;
      RIU_Group (10, 100, 1616, Network => True, MN => 16#999FFF#);
      Run_X (15_000);
      Check (No_Session,
             "RIU order: with a Radio Network transition order to a network "
             & "not registered to, rejected (4.8.3 [15])");
      Start_X;
      Stand;
      MN := R.Network.NID_MN;
      RIU_Group (10, 100, 1616, Network => True, MN => MN);
      Run_X (15_000);
      Check (RIU_Connecting (1, 1616),
             "RIU order: with one to the network registered to, taken "
             & "(4.8.3 [15])");
   end Scenario_Session_RIU_Order;

   procedure Scenario_Session_RIU_End is
      use type EVC_Modes.Level_T;

      --  the session with the RIU 1616 ordered by the group at 100 m,
      --  established there
      procedure Open_1616 is
      begin
         Start_X;
         RIU_Group (10, 100, 1616);
         Run_X (11_000);
         Give_Radio_Event (1, Connection_Set_Up);
         Stand;
         Give_Radio_Message (1, Msg (MCat.Track_M32, Now_T, 0, 7, 48));
         Stand;
         Give_Radio_Message (1, Msg (MCat.Track_M38, Now_T));
         Stand;
      end Open_1616;
   begin
      --  the order to terminate at 300 m from the group at 200 m
      Open_1616;
      RIU_Group (20, 200, 1616, D_M => 100, Q_RIU => 0);
      Run_X (28_000);
      Check (R.Info (1).State = R.Established,
             "RIU end: the session with the RIU established, no 156 before "
             & "the location of the order to terminate (3.9.3.16)");
      Run_X (31_000);
      Check (R.Info (1).State = R.Terminating,
             "RIU end: at the location of the order to terminate the 156 "
             & "(3.9.3.16)");
      Give_Radio_Message (1, Msg (MCat.Track_M39, Now_T (1)));
      Stand;
      Check (R.Info (1).State = R.Idle,
             "RIU end: the 39, the session over and its connection "
             & "released (3.5.5.3.2)");

      --  an order to establish and an order to terminate kept side by
      --  side: the set-up at 200 m, given up at 400 m
      Start_X;
      RIU_Group (10, 100, 1616, D_M => 100);
      RIU_Group (20, 150, 1616, D_M => 250, Q_RIU => 0);
      Run_X (21_000);
      Check (RIU_Connecting (1, 1616),
             "RIU end: the order to establish kept beside a later order to "
             & "terminate: the set-up at its location (3.9.3.5)");
      Run_X (41_000);
      Check (R.Info (1).State = R.Idle,
             "RIU end: the location of the order to terminate passed, the "
             & "set-up attempts stopped (3.5.4.3 third bullet, 3.5.3.8 c))");

      --  level 1 left: terminated
      Open_1616;
      Add_Group (Group (20, 200));
      Carry (Track_N, 0,
             EVC_Test_Levels.Order (ETCS_Variables.M_LEVELTR_Level_2, 100));
      Run_X (34_000);
      Check (EVC_Levels.Level = EVC_Modes.L2
             and then R.Info (1).State = R.Terminating,
             "RIU end: level 1 left, the session with the RIU terminated "
             & "(3.9.3.16, 3.5.3.8 h))");

      --  End of Mission: terminated
      Open_1616;
      Input (TIU, (Byte (TIU_Signal_T'Pos (Cab_A_Active) + 1), 0));
      Stand;
      Stand;
      Check (EVC_Core.Mode = EVC_Modes.M_SB
             and then R.Info (1).State = R.Terminating,
             "RIU end: the desk closed, End of Mission, the session with the "
             & "RIU terminated (5.5.3.1.2 step 2)");

      --  A.3.4.1.3 [1]: an order to establish at 600 m, the MA to 750 m
      --  shortened to 500 m: the order deleted
      Start_X;
      Add_Group (Group (5, 50));
      Carry (Track_N, 0, SSP ((1 => (0, 100, False))));
      Carry (Track_N, 0, Grad ((1 => (0, 0))));
      Carry (Track_N, 1, MA_Of ((300, 400)));
      RIU_Group (10, 100, 1616, D_M => 500);
      Add_Group (Group (20, 300));
      Carry (Track_N, 1, MA_Of ((1 => 200)));
      Run_X (20_000);
      Check (EVC_Sessions.RIU_Order_Placed,
             "RIU end: an order to establish at 600 m placed");
      Run_X (31_000);
      Check (not EVC_Sessions.RIU_Order_Placed,
             "RIU end: the MA shortened to 500 m, the order at 600 m deleted "
             & "(A.3.4.1.3, the row Radio Infill Area information, [1])");
   end Scenario_Session_RIU_End;

   procedure Scenario_Session_RIU_Report is
      --  the messages 153 of the outputs of the last step: on session
      --  S, read by the RIU's version V, with Q_INFILL Q, the target
      --  group 30 and a position report packet 0 or 1
      N_Any   : Natural := 0;   -- any 153 on a session other than S
      N_Q     : array (0 .. 1) of Natural := (others => 0);
      procedure Count_153 (S : Natural; V : Natural := 48) is
         M  : ETCS_Message.Message_T;
         St : ETCS_Message.Status_T;
      begin
         for N in 1 .. Radio_Outputs loop
            if Is_Message (N, 153, S) then
               Decode_Radio_Message (N, M, St, V, To_RIU => True);
               if St = ETCS_Message.Accepted
                 and then ETCS_Message.Value (M, ETCS_Variables.NID_BG) = 30
                 and then ETCS_Message.Value (M, ETCS_Variables.NID_C) = 123
                 and then M.Count = 1
                 and then Natural (M.Index (1).NID) in 0 | 1
               then
                  declare
                     Q : constant Natural := Natural
                       (ETCS_Message.Value (M, ETCS_Variables.Q_INFILL));
                  begin
                     N_Q (Q) := N_Q (Q) + 1;
                  end;
               end if;
            elsif not Radio_Output (N).Request
              and then Radio_Output (N).Kind = 153
            then
               N_Any := N_Any + 1;
            end if;
         end loop;
      end Count_153;
      --  driven to To_M in steps of a metre, every step's 153s counted
      procedure Drive (From_M, To_M : Integer_64; S : Natural := 1) is
      begin
         for D in From_M .. To_M loop
            Run_X (D * 100, 100);
            Count_153 (S);
         end loop;
      end Drive;
      procedure Establish_RIU (V : Unsigned_64 := 48) is
      begin
         Give_Radio_Event (1, Connection_Set_Up);
         Stand;
         Count_153 (1, Natural (V));
         Give_Radio_Message (1, Msg (MCat.Track_M32, Now_T, 0, 7, V));
         Stand;
         Count_153 (1, Natural (V));
         Give_Radio_Message (1, Msg (MCat.Track_M38, Now_T));
         Stand;
         Count_153 (1, Natural (V));
      end Establish_RIU;
   begin
      --  level 1 FS: the order at 100 m, its location at 150 m, the next
      --  main signal balise group 30 at 600 m, announced by linking
      Start_X;
      RIU_Group (10, 100, 1616, D_M => 50, NMBG => 30, Link_M => 500);
      Add_Group (Group (30, 600));
      Drive (1, 170);
      Check (RIU_Connecting (1, 1616) and then N_Q = (0, 0),
             "RIU report: no 153 before the session is established");
      Establish_RIU;
      Check (R.Info (1).State = R.Established and then N_Q = (1, 0),
             "RIU report: the entry of the infill area reported once the "
             & "session is established: 153 with Q_INFILL 0, the next main "
             & "signal balise group and the position report (3.9.3.10 a), "
             & "3.9.3.11)");
      Drive (171, 590);
      Check (N_Q = (1, 0),
             "RIU report: once only, nothing before the group is read");
      Drive (591, 620);
      Check (N_Q = (1, 1) and then N_Any = 0,
             "RIU report: the next main signal balise group read: 153 with "
             & "Q_INFILL 1, to the RIU's session only (3.9.3.10 b))");

      --  the group missed: its expectation window ended
      Start_X;
      N_Q := (0, 0);
      RIU_Group (10, 100, 1616, NMBG => 30, Link_M => 500);
      Drive (1, 110);
      Establish_RIU;
      Check (N_Q = (1, 0), "RIU report: entry at the group (D_INFILL 0)");
      Drive (111, 700);
      Check (N_Q = (1, 1) and then N_Any = 0,
             "RIU report: the next main signal balise group missed: 153 "
             & "with Q_INFILL 1 (3.9.3.10 b))");

      --  an RIU of 2.1: the 153 in the coding of its version
      Start_X;
      N_Q := (0, 0);
      RIU_Group (10, 100, 1616, NMBG => 30, Link_M => 500);
      Drive (1, 110);
      Establish_RIU (16#21#);
      Check (N_Q = (1, 0) and then N_Any = 0
             and then R.Info (1).Version_Known
             and then R.Info (1).Version = 16#21#,
             "RIU report: to an RIU of 2.1, read by its version "
             & "(6.6.5.4.6: message 153 unchanged)");
      Start_X;
      N_Q := (0, 0);
      RIU_Group (10, 100, 1616, NMBG => 30, Link_M => 500);
      Drive (1, 110);
      Establish_RIU (16#11#);
      Check (N_Q = (1, 0) and then N_Any = 0
             and then R.Info (1).Version = 16#11#,
             "RIU report: to an RIU of 1.1, read by its version "
             & "(6.6.3.4.5: message 153 unchanged)");
   end Scenario_Session_RIU_Report;

   procedure Scenario_Session_RIU_Version is
      package SV renames EVC_System_Version;

      --  the RIU 1616 contacted at 100 m answers with the version V
      procedure Contact (V : Unsigned_64) is
      begin
         Give_Radio_Event (1, Connection_Set_Up);
         Stand;
         Give_Radio_Message (1, Msg (MCat.Track_M32, Now_T, 0, 7, V));
         Stand;
         Give_Radio_Message (1, Msg (MCat.Track_M38, Now_T));
         Stand;
      end Contact;

      P  : ETCS_Track_Packets.P2.Packet_T;
      W  : Writer_T;
      OK : Boolean := True;
   begin
      --  level 1 FS: a group of 1.1 at 50 m orders 1.1, the group of 1.1
      --  at 100 m orders the session with the RIU 1616 of 2.0
      Start_X;
      Add_Group (Group (5, 50));
      Version (Track_N) := 16#11#;
      P.Q_DIR := 2;
      P.L_PACKET := 0;
      P.M_VERSION := 16#11#;
      ETCS_Track_Packets.P2.Encode (P, W, OK);
      Finish_Carry (Track_N, 0, W, OK);
      RIU_Group (10, 100, 1616);
      Version (Track_N) := 16#11#;
      Run_X (11_000);
      Check (OK and then SV.Operated_Version = 16#11#
             and then RIU_Connecting (1, 1616),
             "RIU version: X = 1 operated by the order of the group of 1.1, "
             & "the session with the RIU set up (3.17.2.5)");
      Contact (16#20#);
      Check (R.Info (1).State = R.Established
             and then SV.Operated_Version = 16#23#,
             "RIU version: the RIU's X 2 higher than the operated 1, X = 2 "
             & "operated, as 2.3 (3.17.2.3, 3.17.2.1.1), got"
             & SV.Operated_Version'Image);

      --  a group of 1.1 at 300 m, then the order to terminate at 400 m
      Add_Group (Group (20, 300));
      Version (Track_N) := 16#11#;
      RIU_Group (30, 400, 1616, Q_RIU => 0);
      Version (Track_N) := 16#11#;
      Run_X (31_000);
      Check (SV.Operated = 2,
             "RIU version: a group of 1.1 read after, X = 2 kept (3.17.2.3: "
             & "a higher X only), got" & SV.Operated'Image);
      Run_X (41_000);
      Give_Radio_Message (1, Msg (MCat.Track_M39, Now_T (1)));
      Stand;
      Check (R.Info (1).State = R.Idle and then SV.Operated = 2,
             "RIU version: the session with the RIU terminated, X = 2 kept "
             & "(3.17.2.3), got" & SV.Operated'Image);

      --  X = 3 operated: an RIU of 2.0 changes nothing
      Start_X;
      RIU_Group (10, 100, 1616);
      Run_X (11_000);
      Contact (16#20#);
      Check (R.Info (1).State = R.Established and then SV.Operated = 3,
             "RIU version: the RIU's X 2 lower than the operated 3, X = 3 "
             & "kept (3.17.2.3), got" & SV.Operated'Image);
   end Scenario_Session_RIU_Version;

   procedure Scenario_Session_RIU_Messages is
      --  the messages to session 1 that 8.5.3 does not send to an RIU;
      --  the last 159 to session 1 read by the version V with a packet 3
      Other   : Natural := 0;
      Errors  : Natural := 0;   -- the 136 with a packet 4 to session 1
      P3      : Boolean := False;
      G_St    : ETCS_Message.Status_T := ETCS_Message.Accepted;
      G_N     : Natural := 0;
      G_NID   : Natural := 0;
      procedure Count (V : Natural := 48) is
         M  : ETCS_Message.Message_T;
         St : ETCS_Message.Status_T;
      begin
         for N in 1 .. Radio_Outputs loop
            declare
               O : constant Radio_Output_T := Radio_Output (N);
            begin
               if not O.Request and then O.Session = 1 then
                  if O.Kind = 136 then
                     --  read as to an RBC: the catalogue's 136 (8.5.3)
                     --  goes to an RBC only
                     Decode_Radio_Message (N, M, St, V);
                     if St = ETCS_Message.Accepted and then M.Count = 2
                       and then Natural (M.Index (2).NID) = 4
                     then
                        Errors := Errors + 1;
                     else
                        Other := Other + 1;
                     end if;
                  elsif O.Kind not in 146 | 153 | 154 | 155 | 156 | 159 then
                     Other := Other + 1;
                  end if;
                  if O.Kind = 159 then
                     Decode_Radio_Message (N, M, St, V, To_RIU => True);
                     --  the packet 3 of 1.x is a layout of an older version
                     P3 := St = ETCS_Message.Old_Layout and then M.Count = 1
                       and then Natural (M.Index (1).NID) = 3;
                     G_St := St;
                     G_N := Natural (M.Count);
                     G_NID := (if M.Count > 0 then Natural (M.Index (1).NID)
                               else 0);
                  end if;
               end if;
            end;
         end loop;
      end Count;
      procedure Look (V : Natural := 48) is
      begin
         Stand;
         Count (V);
      end Look;
      T : Unsigned_64;
   begin
      --  an RIU of 1.1: the 159 with the packet 3 of X = 1 (6.6.3.4.1,
      --  6.6.3.4.5 [6])
      Start_X;
      RIU_Group (10, 100, 1616);
      Run_X (11_000);
      Give_Radio_Event (1, Connection_Set_Up);
      Look (17);
      Give_Radio_Message (1, Msg (MCat.Track_M32, Now_T, 0, 7, 17));
      Look (17);
      Check (R.Info (1).State = R.Established and then P3,
             "RIU messages: to an RIU of 1.1 the 159 with the packet 3, as "
             & "to an RBC of 1.1 (6.6.3.4.1, 6.6.3.4.5 [6]), got "
             & G_St'Image & G_N'Image & G_NID'Image);

      --  an RIU of 3.0: two inconsistent messages of the RIU, then on
      --  over the group 20 at 300 m to 400 m
      Start_X;
      Other := 0;
      RIU_Group (10, 100, 1616);
      Add_Group (Group (20, 300));
      Run_X (11_000);
      Give_Radio_Event (1, Connection_Set_Up);
      Look;
      Give_Radio_Message (1, Msg (MCat.Track_M32, Now_T, 0, 7, 48));
      Look;
      Give_Radio_Message (1, Msg (MCat.Track_M38, Now_T));
      Look;
      T := Now_T (100);
      Give_Radio_Message (1, Msg (MCat.Track_M24, T));
      Look;
      Give_Radio_Message (1, Msg (MCat.Track_M24, T));
      Look;
      declare
         M : Byte_Array := Msg (MCat.Track_M24, T + 5);
      begin
         M (M'First) := 255;
         Give_Radio_Message (1, M);
      end;
      Look;
      Check (R.Info (1).State = R.Established and then Other = 0
             and then Errors = 2,
             "RIU messages: a message of the RIU with a stamp not above the "
             & "last and one of an unknown NID_MESSAGE: each reported to the "
             & "RIU by a 136 with a packet 4 (3.9.3.14, 3.16.3.1.1.2; "
             & "SUBSET-076 3160300_02 step 68), got" & Other'Image
             & Errors'Image);
      for D in Integer_64 range 12 .. 40 loop
         Run_X (D * 1000, 1000);
         Count;
      end loop;
      Check (R.Info (1).State = R.Established and then Other = 0
             and then Errors = 2,
             "RIU messages: on to 400 m over a group, nothing to the RIU's "
             & "session but what 8.5.3 sends to an RIU (no position report "
             & "136, no 129, 132, 150, 157), got" & Other'Image
             & Errors'Image);
   end Scenario_Session_RIU_Messages;

   procedure Scenario_Session_RIU_Records is
      --  the JRU messages 5, 8, 9 and 10 of the outputs of the last step
      N : array (5 .. 10) of Natural := (others => 0);
      procedure Count is
      begin
         N := (others => 0);
         for I in 1 .. Rec_Count loop
            if Recs (I).Port = JRU and then JRU_NID (I) in N'Range then
               N (JRU_NID (I)) := N (JRU_NID (I)) + 1;
            end if;
         end loop;
      end Count;
      --  the identity NID_C, NID_RIU (or NID_RBC) of the last record whose
      --  view is the event Event (EVC_JRU_Messages.View)
      function Identity_Of (Event : Natural; NID_C, NID : Natural)
        return Boolean
      is (JRU_Field (Event, 0, 10) = NID_C
          and then JRU_Field (Event, 10, 14) = NID);
   begin
      --  level 1 FS: the order at 100 m to the RIU 1616 of NID_C 5
      Start_X;
      RIU_Group (10, 100, 1616);
      Run_X (11_000);
      Check (RIU_Connecting (1, 1616), "RIU records: the set-up to the RIU");
      Give_Radio_Event (1, Connection_Set_Up);
      Stand;
      Count;
      Check (Radio_Outputs = 1 and then Is_Message (1, 155)
             and then N (5) = 1 and then N (10) = 0
             and then Identity_Of (105, 5, 1616),
             "RIU records: the 155 to the RIU recorded as a message to an "
             & "RIU with its NID_C and NID_RIU (SUBSET-027 4.2.4.5)");
      Give_Radio_Message (1, Msg (MCat.Track_M32, Now_T, 0, 7, 48));
      Stand;
      Count;
      Check (N (8) = 1 and then N (9) = 0
             and then Identity_Of (108, 5, 1616),
             "RIU records: the 32 of the RIU recorded as a message from an "
             & "RIU with its NID_C and NID_RIU (SUBSET-027 4.2.4.8)");
      Check (Is_Message (1, 159) and then N (5) = Radio_Outputs
             and then N (10) = 0,
             "RIU records: the 159 and the 153 to the RIU recorded as "
             & "messages to an RIU (SUBSET-027 4.2.4.5)");

      --  the same exchange with an RBC: the messages 10 and 9
      Start_X;
      Order_Group (20, 100, 1, 45);
      Run_X (11_000);
      Give_Radio_Event (1, Connection_Set_Up);
      Stand;
      Count;
      Check (Is_Message (1, 155) and then N (10) = Radio_Outputs
             and then N (5) = 0,
             "RIU records: the 155 to an RBC recorded as a message to an "
             & "RBC (SUBSET-027 4.2.4.10)");
      Give_Radio_Message (1, Msg (MCat.Track_M32, Now_T, 0, 7, 48));
      Stand;
      Count;
      Check (N (9) = 1 and then N (8) = 0
             and then JRU_Field (3, 10, 14) = 45,
             "RIU records: the 32 of an RBC recorded as a message from an "
             & "RBC with its NID_RBC (SUBSET-027 4.2.4.9)");
   end Scenario_Session_RIU_Records;

   procedure Scenario_Session_RIU_Area is
      N_Q  : array (0 .. 1) of Natural := (others => 0);
      Late : Boolean := False;   -- a 153 after the 156 of its step
      --  the messages 153 on session 1 of the last step that name the
      --  group BG, by Q_INFILL
      procedure Count (BG : Natural) is
         M     : ETCS_Message.Message_T;
         St    : ETCS_Message.Status_T;
         Ended : Boolean := False;
      begin
         for N in 1 .. Radio_Outputs loop
            if Is_Message (N, 156, 1) then
               Ended := True;
            elsif Is_Message (N, 153, 1) then
               Decode_Radio_Message (N, M, St, 48, To_RIU => True);
               if St = ETCS_Message.Accepted
                 and then Natural
                   (ETCS_Message.Value (M, ETCS_Variables.NID_BG)) = BG
               then
                  declare
                     Q : constant Natural := Natural
                       (ETCS_Message.Value (M, ETCS_Variables.Q_INFILL));
                  begin
                     N_Q (Q) := N_Q (Q) + 1;
                     Late := Late or else Ended;
                  end;
               end if;
            end if;
         end loop;
      end Count;
      procedure Drive (From_M, To_M : Integer_64; BG : Natural) is
      begin
         for D in From_M .. To_M loop
            Run_X (D * 100, 100);
            Count (BG);
         end loop;
      end Drive;
      procedure Establish_RIU (BG : Natural) is
      begin
         Give_Radio_Event (1, Connection_Set_Up);
         Stand;
         Count (BG);
         Give_Radio_Message (1, Msg (MCat.Track_M32, Now_T, 0, 7, 48));
         Stand;
         Count (BG);
         Give_Radio_Message (1, Msg (MCat.Track_M38, Now_T));
         Stand;
         Count (BG);
      end Establish_RIU;
      --  the track from 50 m: the MA to 1650 m
      procedure Start_Area is
      begin
         Start_X;
         N_Q := (0, 0);
         Late := False;
         Add_Group (Group (5, 50));
         Carry (Track_N, 0, SSP ((1 => (0, 100, False))));
         Carry (Track_N, 0, Grad ((1 => (0, 0))));
         Carry (Track_N, 1, MA_Of ((1200, 400)));
      end Start_Area;
   begin
      --  the area of the group at 100 m ends at the group 30 at 600 m,
      --  which carries an order to the same RIU at 1000 m, its area ending
      --  at the group 40 at 1100 m
      Start_Area;
      RIU_Group (10, 100, 1616, NMBG => 30, Link_M => 500);
      RIU_Group (30, 600, 1616, D_M => 400, NMBG => 40, Link_M => 500);
      Add_Group (Group (40, 1100));
      Drive (51, 110, 30);
      Establish_RIU (30);
      Check (R.Info (1).State = R.Established and then N_Q = (1, 0),
             "RIU area: the entry of the first area");
      Drive (111, 620, 30);
      Check (N_Q = (1, 1),
             "RIU area: its next main signal balise group read, with a new "
             & "order to the same RIU: the exit of the first area reported, "
             & "not replaced by the new area (3.9.3.10 b))");
      N_Q := (0, 0);
      Drive (621, 1050, 40);
      Check (N_Q = (1, 0),
             "RIU area: the location of the new order passed, its session "
             & "established: the entry of the second area (3.9.3.10 a))");
      Drive (1051, 1120, 40);
      Check (N_Q = (1, 1), "RIU area: the exit of the second area");

      --  the group 30 carries the order to terminate the session at it
      Start_Area;
      RIU_Group (10, 100, 1616, NMBG => 30, Link_M => 500);
      RIU_Group (30, 600, 1616, Q_RIU => 0);
      Drive (51, 110, 30);
      Establish_RIU (30);
      Drive (111, 620, 30);
      Check (N_Q = (1, 1) and then not Late
             and then R.Info (1).State = R.Terminating,
             "RIU area: the next main signal balise group read with the "
             & "order to terminate the session at it: the exit reported, "
             & "before the 156 (3.9.3.10 b), 3.5.5.3)");

      --  an order to the same RIU at 600 m, its area ending at the group
      --  40, deleted by the MA shortened to 500 m while the session of an
      --  earlier order is established
      Start_Area;
      RIU_Group (10, 100, 1616, NMBG => 30);
      RIU_Group (20, 200, 1616, D_M => 400, NMBG => 40);
      Add_Group (Group (25, 300));
      Carry (Track_N, 1, MA_Of ((1 => 200)));
      Drive (51, 110, 30);
      Establish_RIU (30);
      Check (N_Q = (1, 0), "RIU area: the entry of the earlier area");
      N_Q := (0, 0);
      Drive (111, 250, 40);
      Check (EVC_Sessions.RIU_Order_Placed and then N_Q = (0, 0),
             "RIU area: the order to the same RIU at 600 m placed");
      Drive (251, 450, 40);
      Check (not EVC_Sessions.RIU_Order_Placed and then N_Q = (0, 0),
             "RIU area: the order deleted by the shortened MA (A.3.4.1.3, "
             & "[1]): its area dropped, no entry reported for it "
             & "(3.9.3.10 a))");

      --  the group 30 announced at 600 m is not there; the group 40,
      --  announced 3 m after it, is read inside its window
      Start_Area;
      RIU_Group (10, 100, 1616, NMBG => 30, Link_M => 500,
                 Then_M => 3, Then_BG => 40);
      Add_Group (Group (40, 603));
      Drive (51, 110, 30);
      Establish_RIU (30);
      Drive (111, 610, 30);
      Check (N_Q = (1, 1)
             and then Natural (EVC_Position.LRBG.Id.NID_BG) = 40,
             "RIU area: another announced group read inside the window of "
             & "the next main signal balise group: that group missed, the "
             & "exit reported (3.9.3.10 b), 3.16.2.3.1 c))");
   end Scenario_Session_RIU_Area;

   procedure Scenario_Session_RIU_143 is
      --  Message 24 referred to the group 10 of country 123 with a packet
      --  143 naming the RIU NID_RIU of country 5 on 16#0088#
      function Order_143 (NID_RIU : Natural;
                          Q_RIU   : ETCS_Variables.Q_RIU_T := 1)
                          return Byte_Array
      is
         P  : ETCS_Track_Packets.P143.Packet_T;
         W  : Writer_T;
         V  : ETCS_Message.Value_Array := (others => 0);
         OK : Boolean;
      begin
         V (3) := Now_T;
         V (5) := 123;
         V (6) := 10;
         Start_Message (W, MCat.Track_M24, V);
         P.Q_DIR := 2;
         P.Q_RIU := Q_RIU;
         P.NID_C := 5;
         P.NID_RIU := ETCS_Variables.NID_RIU_T (NID_RIU);
         P.NID_RADIO := 16#0088#;
         ETCS_Track_Packets.P143.Encode (P, W, OK);
         Check (OK, "RIU 143: packet 143 encoded");
         return Message_Bytes (W);
      end Order_143;
      function With_RIU (S : R.Session_T; NID_RIU : Natural)
        return Boolean
      is (R.Info (S).State = R.Established
          and then R.Info (S).RBC
                     = (NID_C   => 5,
                        NID_RBC => ETCS_Variables.NID_RBC_T (NID_RIU)));
      function Sent_156 (S : Natural) return Boolean is
        (for some N in 1 .. Radio_Outputs => Is_Message (N, 156, S));
      procedure Up (S : Positive) is
      begin
         Give_Radio_Event (S, Connection_Set_Up);
         Stand;
         Give_Radio_Message (S, Msg (MCat.Track_M32, Now_T, 0, 7, 48));
         Stand;
         Give_Radio_Message (S, Msg (MCat.Track_M38, Now_T));
         Stand;
      end Up;
      function Accepts (M : EVC_Modes.Mode_T; L : EVC_Modes.Level_T)
        return Boolean
      is (EVC_Acceptance.Accepted
            (EVC_Acceptance.RIU_Session_Order,
             (Mode => M, Level_Valid => True, Level => L, others => <>)));
      Ended : Boolean := False;
   begin
      --  the area of the group at 100 m to the RIU 1616 ends at the
      --  group 30 at 600 m; its session established at 110 m
      Start_X;
      Add_Group (Group (5, 50));
      Carry (Track_N, 0, SSP ((1 => (0, 100, False))));
      Carry (Track_N, 0, Grad ((1 => (0, 0))));
      Carry (Track_N, 1, MA_Of ((1200, 400)));
      RIU_Group (10, 100, 1616, NMBG => 30, Link_M => 500);
      Add_Group (Group (30, 600));
      for D in Integer_64 range 51 .. 110 loop
         Run_X (D * 100, 100);
      end loop;
      Up (1);
      Check (With_RIU (1, 1616),
             "RIU 143: the session with the RIU of the current area");
      Give_Radio_Message (1, Order_143 (1515));
      Stand;
      Check (With_RIU (1, 1616) and then not Sent_156 (1)
             and then RIU_Connecting (2, 1515),
             "RIU 143: one session with an RIU ongoing: it is kept and "
             & "one is set up with the RIU of the order at once "
             & "(3.9.3.6 a), 3.9.3.8.1)");
      Up (2);
      Check (With_RIU (2, 1515)
             and then ETCS_Catalogue."=" (R.Info (2).Peer,
                                          ETCS_Catalogue.RIU),
             "RIU 143: the session with that RIU established");
      Give_Radio_Message (2, Order_143 (1717));
      Stand;
      Ended := Sent_156 (2);
      Check (With_RIU (1, 1616) and then not Sent_156 (1) and then Ended
             and then R.Info (2).State = R.Terminating,
             "RIU 143: two sessions with RIUs ongoing: the one of the "
             & "current area kept, the other terminated (3.9.3.6 b))");
      Give_Radio_Message (2, Msg (MCat.Track_M39, Now_T));
      Stand;
      Stand;
      Check (With_RIU (1, 1616) and then RIU_Connecting (2, 1717),
             "RIU 143: its termination over, a session set up with the "
             & "RIU of the order (3.9.3.6 b))");
      Give_Radio_Message (1, Order_143 (1616, Q_RIU => 0));
      Stand;
      Check (R.Info (1).State = R.Terminating and then Sent_156 (1),
             "RIU 143: Q_RIU 0, the session with the RIU it names "
             & "terminated at once (3.9.3.16, 3.9.3.8.1)");
      Check (Accepts (EVC_Modes.M_FS, EVC_Modes.L1)
             and then Accepts (EVC_Modes.M_SR, EVC_Modes.L1)
             and then Accepts (EVC_Modes.M_OS, EVC_Modes.L1)
             and then not Accepts (EVC_Modes.M_FS, EVC_Modes.L2)
             and then not Accepts (EVC_Modes.M_FS, EVC_Modes.L0)
             and then not Accepts (EVC_Modes.M_SH, EVC_Modes.L1)
             and then not Accepts (EVC_Modes.M_SB, EVC_Modes.L1)
             and then not Accepts (EVC_Modes.M_SM, EVC_Modes.L1),
             "RIU 143: 4.8.3 R R A R by level, 4.8.4.2 A in FS, SR, OS, "
             & "R in SH, SB, SM");
   end Scenario_Session_RIU_143;

   --  3.9.3.10, 3.9.3.5 a): two orders for two RIUs read before the
   --  first location keep two areas, each entered at its own location
   --  and ended at its own next main signal balise group; a later order
   --  for the same RIU replaces that RIU's area only
   procedure Scenario_Session_RIU_Two_Areas is
      --  the messages 153 on the sessions 1 and 2, by Q_INFILL: their
      --  count and the group the last one names
      N : array (1 .. 2, 0 .. 1) of Natural := (others => (others => 0));
      G : array (1 .. 2, 0 .. 1) of Natural := (others => (others => 0));
      Ended : Boolean := False;   -- a 156 on the session 1
      procedure Count is
         M  : ETCS_Message.Message_T;
         St : ETCS_Message.Status_T;
      begin
         for O in 1 .. Radio_Outputs loop
            Ended := Ended or else Is_Message (O, 156, 1);
            for S in 1 .. 2 loop
               if Is_Message (O, 153, S) then
                  Decode_Radio_Message (O, M, St, 48, To_RIU => True);
                  if St = ETCS_Message.Accepted then
                     declare
                        Q : constant Natural := Natural
                          (ETCS_Message.Value (M, ETCS_Variables.Q_INFILL));
                     begin
                        N (S, Q) := N (S, Q) + 1;
                        G (S, Q) := Natural
                          (ETCS_Message.Value (M, ETCS_Variables.NID_BG));
                     end;
                  end if;
               end if;
            end loop;
         end loop;
      end Count;
      procedure Drive (From_M, To_M : Integer_64) is
      begin
         for D in From_M .. To_M loop
            Run_X (D * 100, 100);
            Count;
         end loop;
      end Drive;
      procedure Up (S : Positive) is
      begin
         Give_Radio_Event (S, Connection_Set_Up);
         Stand;
         Count;
         Give_Radio_Message (S, Msg (MCat.Track_M32, Now_T, 0, 7, 48));
         Stand;
         Count;
         Give_Radio_Message (S, Msg (MCat.Track_M38, Now_T));
         Stand;
         Count;
      end Up;
   begin
      --  RIU 1616 ordered at 300 m, its area ending at the group 30 at
      --  800 m; RIU 1717 ordered at 1200 m by the group 20 (area to the
      --  group 40 at 1650 m), the order replaced by the group 25 (area
      --  to the group 45 at 1700 m), all read before 300 m
      Start_X;
      Add_Group (Group (5, 50));
      Carry (Track_N, 0, SSP ((1 => (0, 100, False))));
      Carry (Track_N, 0, Grad ((1 => (0, 0))));
      Carry (Track_N, 1, MA_Of ((1800, 400)));
      RIU_Group (10, 100, 1616, D_M => 200, NMBG => 30);
      RIU_Group (20, 200, 1717, D_M => 1000, NMBG => 40);
      RIU_Group (25, 250, 1717, D_M => 950, NMBG => 45);
      Add_Group (Group (30, 800));
      Add_Group (Group (40, 1650));
      Add_Group (Group (45, 1700));
      Drive (51, 310);
      Check (RIU_Connecting (1, 1616),
             "RIU areas: the session with the first RIU set up at its "
             & "location (3.9.3.5 b))");
      Up (1);
      Check (N (1, 0) = 1 and then G (1, 0) = 30 and then N (1, 1) = 0,
             "RIU areas: the entry of the first RIU's area to it, the "
             & "later orders for another RIU replacing nothing of it "
             & "(3.9.3.10 a))");
      Drive (311, 810);
      Check (N (1, 1) = 1 and then G (1, 1) = 30,
             "RIU areas: the exit of the first area at its group "
             & "(3.9.3.10 b))");
      Drive (811, 1190);
      Check (not Ended, "RIU areas: the first session kept before the "
             & "second location");
      Drive (1191, 1210);
      Check (R.Info (1).State /= R.Established and then Ended
             and then RIU_Connecting (2, 1717),
             "RIU areas: at the second location the first session "
             & "terminated, the second RIU's set up (3.9.3.5 a), b))");
      Up (2);
      Check (N (2, 0) = 1 and then G (2, 0) = 45 and then N (2, 1) = 0,
             "RIU areas: the entry of the second RIU's area, the one of "
             & "its later order (3.9.3.10 a))");
      Drive (1211, 1710);
      Check (N (2, 1) = 1 and then G (2, 1) = 45
             and then N (1, 0) = 1 and then N (1, 1) = 1,
             "RIU areas: the exit of the second area at the group of its "
             & "later order, not at the replaced one's (3.9.3.10 b))");
   end Scenario_Session_RIU_Two_Areas;

   --  3.5.4.3 third bullet, 3.9.3.16: the location of the order to
   --  terminate the session with an RIU passed while its safe radio
   --  connection is lost: the attempts stop, the release requested in
   --  that cycle, the session over, no 156 repeated; with the connection
   --  up: the 156, its acknowledgement, then the release (3.5.5.2)
   procedure Scenario_Session_RIU_Terminate_Lost is
      Released, Sent_156, Asked : Boolean := False;
      procedure Note is
      begin
         for O in 1 .. Radio_Outputs loop
            Released := Released or else Is_Request (O, 2, 1);
            Asked := Asked or else Is_Request (O, 1, 1);
            Sent_156 := Sent_156 or else Is_Message (O, 156, 1);
         end loop;
      end Note;
      procedure Drive (From_M, To_M : Integer_64) is
      begin
         for D in From_M .. To_M loop
            Run_X (D * 100, 100);
            Note;
         end loop;
      end Drive;
      procedure Up is
      begin
         Give_Radio_Event (1, Connection_Set_Up);
         Stand;
         Give_Radio_Message (1, Msg (MCat.Track_M32, Now_T, 0, 7, 48));
         Stand;
         Give_Radio_Message (1, Msg (MCat.Track_M38, Now_T));
         Stand;
      end Up;
      --  the session with RIU 1616 set up at 100 m, the order to
      --  terminate it at 600 m read at 400 m
      procedure Start (Lost : Boolean) is
      begin
         Start_X;
         Add_Group (Group (5, 50));
         Carry (Track_N, 0, SSP ((1 => (0, 100, False))));
         Carry (Track_N, 0, Grad ((1 => (0, 0))));
         Carry (Track_N, 1, MA_Of ((1200, 400)));
         RIU_Group (10, 100, 1616, NMBG => 30);
         RIU_Group (20, 400, 1616, D_M => 200, Q_RIU => 0);
         Drive (51, 110);
         Up;
         if Lost then
            Give_Radio_Event (1, Connection_Lost);
            Stand;
         end if;
         Drive (111, 590);
         Released := False;
         Sent_156 := False;
         Asked := False;
      end Start;
   begin
      Start (Lost => True);
      Check (R.Info (1).State = R.Connection_Lost,
             "RIU terminate lost: the connection lost before the location");
      Drive (591, 610);
      Check (Released and then R.Info (1).State = R.Idle,
             "RIU terminate lost: at the location the attempts stop and "
             & "the release is requested, the session over (3.5.4.3, "
             & "3.9.3.16)");
      Released := False;
      for K in 1 .. 4 loop
         Sample (0);
         EVC_Core.Tick (15_000);
         Take;
         Note;
      end loop;
      Check (not Sent_156 and then not Asked and then not Released,
             "RIU terminate lost: no 156 repeated, no set-up requested "
             & "after it (3.5.4.3, 3.5.5.3)");

      Start (Lost => False);
      Drive (591, 610);
      Check (Sent_156 and then not Released
             and then R.Info (1).State = R.Terminating,
             "RIU terminate: the connection up, the 156 sent and its "
             & "acknowledgement awaited (3.5.5.2 a))");
      Give_Radio_Message (1, Msg (MCat.Track_M39, Now_T));
      Stand;
      Note;
      Check (Released and then R.Info (1).State = R.Idle,
             "RIU terminate: acknowledged, the release requested "
             & "(3.5.5.2 c))");
   end Scenario_Session_RIU_Terminate_Lost;

   --  Level 1 FS: the group 5 at 50 m gives an MA to 2000 m; the group
   --  10 at 100 m orders the session with the RIU 1616 at 800 m. Then a
   --  situation of A.3.4.1.2 brings the service brake and the train to a
   --  standstill short of 800 m: g) the unlinked group 20 at 300 m
   --  inconsistent (3.16.2.5.2), h) the group 20 announced at 300 m with
   --  the service brake as its linking reaction missing (3.16.2.6.2), l)
   --  the groups 20 (300 m) and 30 (550 m) announced without a reaction
   --  both missing, no balise between their windows (3.16.2.7.1.1), m)
   --  no linking stored and the linked group 20 at 300 m inconsistent
   --  (3.16.2.4.4.2). In each the MA is shortened to the train and the
   --  order, beyond the max safe front end, deleted (A.3.4.1.3, the row
   --  Radio Infill Area information, [10])
   procedure Scenario_Session_RIU_Standstill is
      type Situation_T is (G, H, L, M);

      procedure Lay (S : Situation_T) is
      begin
         Start_X;
         case S is
            when G =>
               Add_Group (With_Links (Group (5, 50),
                                      Link_To ((1 => 50), (1 => 10), 5, 2)));
            when H =>
               Add_Group (With_Links (Group (5, 50),
                                      Link_To ((50, 200), (10, 20), 5, 1)));
            when L =>
               Add_Group (With_Links (Group (5, 50),
                                      Link_To ((50, 200, 250), (10, 20, 30),
                                               5, 2)));
            when M =>
               Add_Group (Group (5, 50));
         end case;
         Carry (Track_N, 0, SSP ((1 => (0, 100, False))));
         Carry (Track_N, 0, Grad ((1 => (0, 0))));
         Carry (Track_N, 1, MA_Of ((1 => 1_950)));
         RIU_Group (10, 100, 1616, D_M => 700);
         if S in G | M then
            Add_Group (Group (20, 300));
            Track (Track_N).Skip := 1;
            Track (Track_N).Linked := S = M;
         end if;
         Run_X (15_000);
      end Lay;

      Stop_At : constant array (Situation_T) of Integer_64 :=
        (G | H | M => 34_000, L => 60_000);
   begin
      for S in Situation_T loop
         Lay (S);
         Check (EVC_Sessions.RIU_Order_Placed
                and then EVC_Core.Mode = EVC_Modes.M_FS,
                "RIU standstill " & S'Image & ": the order at 800 m placed, "
                & "in " & EVC_Core.Mode'Image);
         Run_X (Stop_At (S));
         Check (EVC_Sessions.RIU_Order_Placed
                and then not EVC_Movement_Authority.MA.Withdrawn,
                "RIU standstill " & S'Image & ": the order and the MA kept "
                & "while the train moves");
         Stand;
         Stand;
         Check (EVC_Movement_Authority.MA.Withdrawn,
                "RIU standstill " & S'Image & ": at standstill the MA "
                & "shortened to the train (A.3.4.1.2)");
         Check (not EVC_Sessions.RIU_Order_Placed,
                "RIU standstill " & S'Image & ": the order beyond the max "
                & "safe front end deleted (A.3.4.1.3, the row Radio Infill "
                & "Area information, [10])");
      end loop;
   end Scenario_Session_RIU_Standstill;

   --  3.5.7.7 with 3.5.7.1, 3.5.7.5: the safe radio connection indicated
   --  with sessions with RIUs is the one of the current infill area: one
   --  RIU: none while it is set up, up, lost after the connection status
   --  timer, none once terminated; two RIUs, the first terminating at the
   --  second RIU's location: the second's; an RBC session set up in level
   --  1 beside the RIU's: the RIU's while its area is current
   procedure Scenario_Session_RIU_Shown is
      use type EVC_Sessions.Indication_T;
      function Shown_Is (I : EVC_Sessions.Indication_T) return Boolean is
        (EVC_Sessions.Indication = I);
      procedure Drive (From_M, To_M : Integer_64) is
      begin
         for D in From_M .. To_M loop
            Run_X (D * 100, 100);
         end loop;
      end Drive;
      procedure Up (S : Positive) is
      begin
         Give_Radio_Event (S, Connection_Set_Up);
         Stand;
         Give_Radio_Message (S, Msg (MCat.Track_M32, Now_T, 0, 7, 48));
         Stand;
         Give_Radio_Message (S, Msg (MCat.Track_M38, Now_T));
         Stand;
      end Up;
      --  a minute standing: the connection status timer (45 s) expires
      procedure Wait is
      begin
         for K in 1 .. 4 loop
            Sample (0);
            EVC_Core.Tick (15_000);
            Take;
         end loop;
      end Wait;
      procedure Track is
      begin
         Start_X;
         Add_Group (Group (5, 50));
         Carry (Track_N, 0, SSP ((1 => (0, 100, False))));
         Carry (Track_N, 0, Grad ((1 => (0, 0))));
         Carry (Track_N, 1, MA_Of ((1800, 400)));
      end Track;
   begin
      --  one RIU: 1616 ordered at 100 m, the order to terminate it at
      --  600 m read at 400 m
      Track;
      RIU_Group (10, 100, 1616, NMBG => 30);
      RIU_Group (20, 400, 1616, D_M => 200, Q_RIU => 0);
      Drive (51, 110);
      Check (RIU_Connecting (1, 1616)
             and then Shown_Is (EVC_Sessions.No_Connection),
             "RIU shown: no symbol while the session is set up (Table 2 "
             & "[3] not reached before the timer)");
      Up (1);
      Check (Shown_Is (EVC_Sessions.Connection_Up),
             "RIU shown: the session with the RIU set up: ""Connection "
             & "Up"" (3.5.7.7, Table 2 [4])");
      Give_Radio_Event (1, Connection_Lost);
      Stand;
      Wait;
      Check (Shown_Is (EVC_Sessions.Connection_Lost),
             "RIU shown: its connection lost, the timer expired: "
             & """Connection Lost/Set-Up failed"" (Table 2 [2])");
      Give_Radio_Event (1, Connection_Set_Up);
      Stand;
      Check (Shown_Is (EVC_Sessions.Connection_Up),
             "RIU shown: set up again: ""Connection Up"" (Table 2 [4])");
      Drive (111, 610);
      Give_Radio_Message (1, Msg (MCat.Track_M39, Now_T));
      Stand;
      Stand;
      Check (R.Info (1).State = R.Idle
             and then Shown_Is (EVC_Sessions.No_Connection),
             "RIU shown: the session terminated: ""No Connection"" "
             & "(Table 2 [6])");

      --  two RIUs: 1616 ordered at 300 m (its area to the group 30 at
      --  800 m), 1717 at 1200 m (its area to the group 40 at 1650 m)
      Track;
      RIU_Group (10, 100, 1616, D_M => 200, NMBG => 30);
      RIU_Group (20, 200, 1717, D_M => 1000, NMBG => 40);
      Add_Group (Group (30, 800));
      Add_Group (Group (40, 1650));
      Drive (51, 310);
      Up (1);
      Check (Shown_Is (EVC_Sessions.Connection_Up),
             "RIU shown: the first RIU's session up in its area");
      Drive (311, 1210);
      Check (R.Info (1).State /= R.Idle and then RIU_Connecting (2, 1717)
             and then Shown_Is (EVC_Sessions.No_Connection),
             "RIU shown: at the second location, the first session not "
             & "over, the second set up: the second RIU's, the one of the "
             & "current infill area (3.5.7.7)");
      Up (2);
      Give_Radio_Event (2, Connection_Lost);
      Stand;
      Wait;
      Check (Shown_Is (EVC_Sessions.Connection_Lost),
             "RIU shown: the second RIU's connection lost: ""Connection "
             & "Lost/Set-Up failed"" (3.5.7.7)");

      --  an RBC session ordered at 200 m in level 1 beside the session
      --  with the RIU 1616 of the area from 100 m to the group 30 at 600 m
      Track;
      RIU_Group (10, 100, 1616, NMBG => 30);
      Order_Group (20, 200, 1, 45);
      Add_Group (Group (30, 600));
      Drive (51, 110);
      Up (1);
      Drive (111, 210);
      Up (2);
      Check (R.Info (2).State = R.Established
             and then ETCS_Catalogue."=" (R.Info (2).Peer,
                                          ETCS_Catalogue.RBC)
             and then Shown_Is (EVC_Sessions.Connection_Up),
             "RIU shown: an RBC session established in level 1 beside the "
             & "RIU's");
      Give_Radio_Event (1, Connection_Lost);
      Stand;
      Wait;
      Check (Shown_Is (EVC_Sessions.Connection_Lost),
             "RIU shown: in level 1 the RIU's of the current infill area, "
             & "not the RBC's (3.5.7.7)");

      --  8.4.4.4.1, 3.5.6.5, 4.8.3 (Radio Network transition order, A
      --  in every level): a packet 45 in a message 24 of the RIU taken
      Give_Radio_Event (1, Connection_Set_Up);
      Stand;
      declare
         W  : Writer_T;
         V  : ETCS_Message.Value_Array := (others => 0);
         N  : ETCS_Track_Packets.P45.Packet_T;
         OK : Boolean;
         MN : constant ETCS_Variables.NID_MN_T := 16#456FFF#;
      begin
         V (3) := Now_T;
         V (5) := 123;
         V (6) := 10;
         Start_Message (W, MCat.Track_M24, V);
         N.Q_DIR := 2;
         N.Q_NETWORKTYPE := 2;
         N.Has_NID_MN := True;
         N.NID_MN := MN;
         ETCS_Track_Packets.P45.Encode (N, W, OK);
         Check (OK, "RIU shown: packet 45 encoded");
         Give_Radio_Message (1, Message_Bytes (W));
         Stand;
         Check (ETCS_Variables."=" (R.Network.NID_MN, MN),
                "RIU network: the Radio Network transition order of a "
                & "message 24 of an RIU stored (3.5.6.5, 8.4.4.4.1)");
      end;
   end Scenario_Session_RIU_Shown;

   procedure Scenario_Session_RIU_Reverse is
      --  on the session 1: the set-up requests, the 156, the entries 153
      Asked, Sent_156 : Natural := 0;
      Entries         : Natural := 0;
      procedure Note is
         M  : ETCS_Message.Message_T;
         St : ETCS_Message.Status_T;
      begin
         for O in 1 .. Radio_Outputs loop
            Asked := Asked + (if Is_Request (O, 1, 1) then 1 else 0);
            Sent_156 := Sent_156 + (if Is_Message (O, 156, 1) then 1 else 0);
            if Is_Message (O, 153, 1) then
               Decode_Radio_Message (O, M, St, 48, To_RIU => True);
               if St = ETCS_Message.Accepted
                 and then ETCS_Message.Value (M, ETCS_Variables.Q_INFILL) = 0
               then
                  Entries := Entries + 1;
               end if;
            end if;
         end loop;
      end Note;
      procedure Drive (From_M, To_M : Integer_64) is
      begin
         for D in From_M .. To_M loop
            Run_X (D * 100, 100);
            Note;
         end loop;
      end Drive;
      procedure Back (From_M, To_M : Integer_64) is
      begin
         for D in reverse To_M .. From_M loop
            Run_X (D * 100, 100);
            Note;
         end loop;
      end Back;
      procedure Up is
      begin
         Give_Radio_Event (1, Connection_Set_Up);
         Stand;
         Note;
         Give_Radio_Message (1, Msg (MCat.Track_M32, Now_T, 0, 7, 48));
         Stand;
         Note;
         Give_Radio_Message (1, Msg (MCat.Track_M38, Now_T));
         Stand;
         Note;
      end Up;
      procedure Start is
      begin
         Start_X;
         Add_Group (Group (5, 50));
         Carry (Track_N, 0, SSP ((1 => (0, 100, False))));
         Carry (Track_N, 0, Grad ((1 => (0, 0))));
         Carry (Track_N, 1, MA_Of ((1500, 400)));
      end Start;
   begin
      --  RIU 1616 ordered at 300 m by the group 10 at 100 m
      Start;
      RIU_Group (10, 100, 1616, D_M => 200, NMBG => 30);
      Drive (51, 320);
      Up;
      Check (Asked = 1 and then Entries = 1
             and then R.Info (1).State = R.Established,
             "RIU reverse: the session set up once at the location, its "
             & "entry 153 sent (3.9.3.5 b), 3.9.3.10 a))");
      Back (319, 280);
      Drive (281, 340);
      Check (Asked = 1 and then Entries = 1
             and then R.Info (1).State = R.Established
             and then R.Info (2).State = R.Idle,
             "RIU reverse: run over the location again after a reverse "
             & "movement, no second set-up, no second entry 153 "
             & "(A.3.5.1 fifth bullet)");

      --  the session with RIU 1616 set up at 100 m, the order to
      --  terminate it at 600 m read at 400 m
      Start;
      RIU_Group (10, 100, 1616, NMBG => 30);
      RIU_Group (20, 400, 1616, D_M => 200, Q_RIU => 0);
      Drive (51, 110);
      Up;
      Drive (111, 610);
      Give_Radio_Message (1, Msg (MCat.Track_M39, Now_T));
      Stand;
      Note;
      Check (Asked = 2 and then Sent_156 = 1
             and then R.Info (1).State = R.Idle,
             "RIU reverse: the session terminated once at the location of "
             & "the order to terminate (3.9.3.16)");
      Back (609, 590);
      Drive (591, 630);
      Check (Asked = 2 and then Sent_156 = 1
             and then (for all S in R.Session_T => R.Info (S).State = R.Idle),
             "RIU reverse: run over the location to terminate again after "
             & "a reverse movement, no 156, no set-up (A.3.5.1 fifth "
             & "bullet)");
   end Scenario_Session_RIU_Reverse;

   procedure Scenario_Session_RIU_GSMR is
      Asked : Boolean := False;
      procedure Drive (From_M, To_M : Integer_64) is
      begin
         for D in From_M .. To_M loop
            Run_X (D * 100, 100);
            for O in 1 .. Radio_Outputs loop
               Asked := Asked or else Is_Request (O, 1, 1)
                 or else Is_Request (O, 1, 2);
            end loop;
         end loop;
      end Drive;
      --  RIU 1616 ordered at 300 m by the group 10 at 100 m, the radio
      --  systems Systems, the type FRMCS stored, FRMCS registered, the
      --  GSM-R mobiles reported registered when GSMR
      procedure Run (Systems : EVC_Config.Radio_Systems_T; GSMR : Boolean)
      is
      begin
         Auto_Register := GSMR;
         EVC_Config.Set_Radio_For_Test
           ((Systems => Systems, Default_Type => EVC_Config.FRMCS,
             others  => <>));
         Start_X;
         Give_Radio_Event (1, FRMCS_Registered);
         for S in 1 .. 2 loop
            Give_Radio_Event
              (S, (if GSMR then Registered else Registration_Failed));
         end loop;
         Stand;
         Add_Group (Group (5, 50));
         Carry (Track_N, 0, SSP ((1 => (0, 100, False))));
         Carry (Track_N, 0, Grad ((1 => (0, 0))));
         Carry (Track_N, 1, MA_Of ((1500, 400)));
         RIU_Group (10, 100, 1616, D_M => 200, NMBG => 30);
         Asked := False;
         Drive (51, 320);
      end Run;
   begin
      Run (EVC_Config.FRMCS_Only, GSMR => False);
      Check (not Asked and then not EVC_Sessions.RIU_Order_Placed
             and then (for all S in R.Session_T => R.Info (S).State = R.Idle),
             "RIU GSM-R: FRMCS the only radio system, FRMCS registered: "
             & "the order to establish a session with the RIU ignored, no "
             & "set-up (3.9.3.3 b))");
      Run (EVC_Config.Both_Systems, GSMR => False);
      Check (not Asked
             and then (for all S in R.Session_T => R.Info (S).State = R.Idle),
             "RIU GSM-R: both systems, FRMCS registered, no GSM-R mobile "
             & "registered: no set-up at the location (3.5.6.8)");
      Run (EVC_Config.Both_Systems, GSMR => True);
      Check (Asked and then RIU_Connecting (1, 1616),
             "RIU GSM-R: both systems, a GSM-R mobile registered: the "
             & "session with the RIU set up at the location (3.9.3.4, "
             & "3.9.3.5 b))");
      Auto_Register := True;
      EVC_Config.Set_Radio_For_Test (EVC_Config.Default_Radio);
   end Scenario_Session_RIU_GSMR;

   procedure Scenario_Session_RIU_LSSMA is
      W  : Writer_T;
      V  : ETCS_Message.Value_Array := (others => 0);
      OK : Boolean;
   begin
      --  in LS (an LS section from the group 5 at 50 m to 1050 m), the
      --  session with RIU 1616 set up at 300 m (the group 10 at 100 m)
      EVC_LS_Display.Clear;
      Start_X;
      EVC_Core.Set_Mode_For_Test (EVC_Modes.M_LS, EVC_Modes.L1);
      Add_Group (Group (5, 50));
      Carry (Track_N, 0, SSP ((1 => (0, 100, False))));
      Carry (Track_N, 0, Grad ((1 => (0, 0))));
      Carry (Track_N, 0, ETCS_Track_Packets.P80.Packet_T'
               (Q_DIR       => 1, Q_SCALE => 1, D_MAMODE => 0,
                M_MAMODE    => ETCS_Variables.M_MAMODE_Limited_Supervision,
                V_MAMODE    => 8, L_MAMODE => 1000, L_ACKMAMODE => 100,
                Q_MAMODE    => 0, N_ITER => 0, others => <>));
      Carry (Track_N, 1, MA_Of ((1500, 400)));
      RIU_Group (10, 100, 1616, D_M => 200, NMBG => 30);
      for D in Integer_64 range 51 .. 320 loop
         Run_X (D * 100, 100);
      end loop;
      Give_Radio_Event (1, Connection_Set_Up);
      Stand;
      Give_Radio_Message (1, Msg (MCat.Track_M32, Now_T, 0, 7, 48));
      Stand;
      Give_Radio_Message (1, Msg (MCat.Track_M38, Now_T));
      Stand;
      V (3) := Now_T;
      V (5) := 123;
      V (6) := 10;
      Start_Message (W, MCat.Track_M24, V);
      ETCS_Track_Packets.P180.Encode
        ((Q_DIR => 2, Q_LSSMA => 1, Has_T_LSSMA => True, T_LSSMA => 0,
          others => <>), W, OK);
      Check (OK, "RIU LSSMA: packet 180 encoded");
      Give_Radio_Message (1, Message_Bytes (W));
      Stand;
      Check (EVC_Modes."=" (EVC_Core.Mode, EVC_Modes.M_LS)
             and then R.Info (1).State = R.Established,
             "RIU LSSMA: in LS, the session with the RIU established, got "
             & EVC_Core.Mode'Image & " " & R.Info (1).State'Image);
      Check (EVC_LS_Display.Toggled_On or else EVC_LS_Display.Order_Pending,
             "RIU LSSMA: in level 1 LS the toggle on order of an RIU's "
             & "message 24 taken as a balise group's (4.8.3.1.1, From RBC: "
             & "No, A in level 1; 8.4.4.4.1)");
   end Scenario_Session_RIU_LSSMA;

   procedure Scenario_Session_RIU_Overwritten is
      --  the entries 153 (Q_INFILL 0) on the sessions 1 and 2
      N : array (1 .. 2) of Natural := (others => 0);
      procedure Count is
         M  : ETCS_Message.Message_T;
         St : ETCS_Message.Status_T;
      begin
         for O in 1 .. Radio_Outputs loop
            for S in 1 .. 2 loop
               if Is_Message (O, 153, S) then
                  Decode_Radio_Message (O, M, St, 48, To_RIU => True);
                  if St = ETCS_Message.Accepted
                    and then ETCS_Message.Value (M, ETCS_Variables.Q_INFILL)
                             = 0
                  then
                     N (S) := N (S) + 1;
                  end if;
               end if;
            end loop;
         end loop;
      end Count;
      procedure Drive (From_M, To_M : Integer_64) is
      begin
         for D in From_M .. To_M loop
            Run_X (D * 100, 100);
            Count;
         end loop;
      end Drive;
      procedure Up (S : Positive) is
      begin
         Give_Radio_Event (S, Connection_Set_Up);
         Stand;
         Count;
         Give_Radio_Message (S, Msg (MCat.Track_M32, Now_T, 0, 7, 48));
         Stand;
         Count;
         Give_Radio_Message (S, Msg (MCat.Track_M38, Now_T));
         Stand;
         Count;
      end Up;
      --  a message 24 on session 1 (LRBG the group 10) with a packet 143
      --  naming the RIU NID_RIU
      procedure Order_143 (NID_RIU : Natural) is
         P  : ETCS_Track_Packets.P143.Packet_T;
         W  : Writer_T;
         V  : ETCS_Message.Value_Array := (others => 0);
         OK : Boolean;
      begin
         V (3) := Now_T;
         V (5) := 123;
         V (6) := 10;
         Start_Message (W, MCat.Track_M24, V);
         P.Q_DIR := 2;
         P.Q_RIU := 1;
         P.NID_C := 5;
         P.NID_RIU := ETCS_Variables.NID_RIU_T (NID_RIU);
         P.NID_RADIO := 16#0088#;
         ETCS_Track_Packets.P143.Encode (P, W, OK);
         Check (OK, "RIU overwritten: packet 143 encoded");
         Give_Radio_Message (1, Message_Bytes (W));
         Stand;
         Count;
      end Order_143;
      --  the session 2 terminated by 3.9.3.6 b), acknowledged, and set up
      --  again with the RIU NID_RIU
      procedure Replace_2 (NID_RIU : Natural) is
      begin
         Order_143 (NID_RIU);
         Give_Radio_Message (2, Msg (MCat.Track_M39, Now_T));
         Stand;
         Stand;
         Count;
         Check (RIU_Connecting (2, NID_RIU),
                "RIU overwritten: the session 2 set up with the RIU"
                & NID_RIU'Image & " of a packet 143 (3.9.3.6 b))");
      end Replace_2;
   begin
      --  five orders to establish for the RIUs 1601 to 1605 read before
      --  the first location (300 m): the fifth takes the last of the
      --  four places, 1604's; the area of 1601 ends at the group 30 at
      --  1700 m, so it stays the current area
      Start_X;
      Add_Group (Group (5, 50));
      Carry (Track_N, 0, SSP ((1 => (0, 100, False))));
      Carry (Track_N, 0, Grad ((1 => (0, 0))));
      Carry (Track_N, 1, MA_Of ((1800, 400)));
      RIU_Group (10, 100, 1601, D_M => 200, NMBG => 30);
      RIU_Group (11, 150, 1602, D_M => 1000, NMBG => 31);
      RIU_Group (12, 200, 1603, D_M => 1000, NMBG => 32);
      RIU_Group (13, 250, 1604, D_M => 1000, NMBG => 33);
      RIU_Group (14, 280, 1605, D_M => 1000, NMBG => 34);
      RIU_Group (15, 320, 1606, D_M => 1000, NMBG => 35);
      Add_Group (Group (30, 1700));
      Drive (51, 310);
      Check (RIU_Connecting (1, 1601),
             "RIU overwritten: the session with 1601 set up at its "
             & "location (3.9.3.5 b))");
      Up (1);
      Check (N (1) = 1, "RIU overwritten: the entry of 1601's area");
      --  a packet 143 naming 1604, whose order was overwritten: a place
      --  is free (1601's executed)
      Order_143 (1604);
      Check (RIU_Connecting (2, 1604),
             "RIU overwritten: the session 2 set up with 1604 (3.9.3.6 a))");
      Up (2);
      Check (N (2) = 0,
             "RIU overwritten: no entry 153 to 1604, its order (and its "
             & "area) overwritten by a packet 133 before its location "
             & "(3.9.3.10 a), 3.9.3.8 a)); got" & N (2)'Image);
      --  the group 15 takes the free place; a packet 143 naming 1607
      --  then takes the last, 1605's; then a packet 143 naming 1605
      Drive (311, 330);
      Replace_2 (1607);
      Up (2);
      N (2) := 0;
      Replace_2 (1605);
      Up (2);
      Check (N (2) = 0,
             "RIU overwritten: no entry 153 to 1605, its order (and its "
             & "area) overwritten by a packet 143 (3.9.3.10 a), 3.9.3.8 a)); "
             & "got" & N (2)'Image);
      Check (N (1) = 1, "RIU overwritten: 1601's entry sent once");
   end Scenario_Session_RIU_Overwritten;

   procedure Scenario_Session_RIU_Held_Given_Up is
      procedure Up (S : Positive) is
      begin
         Give_Radio_Event (S, Connection_Set_Up);
         Stand;
         Give_Radio_Message (S, Msg (MCat.Track_M32, Now_T, 0, 7, 48));
         Stand;
         Give_Radio_Message (S, Msg (MCat.Track_M38, Now_T));
         Stand;
      end Up;
   begin
      --  level 1 FS: 1616 at 150 m, 1717 at 300 m, both sessions then
      --  established; 1919's order (500 m) read at 350 m before 1818's
      --  (400 m) at 380 m, so it holds the lower place; at 400 m both
      --  sessions terminated (3.9.3.5 a)), 1818's order held; 1919's
      --  location reached while both still terminate
      Start_X;
      RIU_Group (10, 100, 1616, D_M => 50);
      Run_X (17_000);
      Up (1);
      RIU_Group (20, 300, 1717);
      Run_X (31_000);
      Up (2);
      RIU_Group (30, 350, 1919, D_M => 150);
      RIU_Group (35, 380, 1818, D_M => 20);
      Run_X (41_000);
      Check (R.Info (1).State = R.Terminating
             and then R.Info (2).State = R.Terminating,
             "RIU held: at 410 m both sessions terminating, 1818 held");
      Run_X (51_000);
      Check (R.Info (1).State = R.Terminating
             and then R.Info (2).State = R.Terminating,
             "RIU held: at 510 m both sessions still terminating, got "
             & R.Info (1).State'Image & " " & R.Info (2).State'Image);
      Give_Radio_Message (1, Msg (MCat.Track_M39, Now_T (1)));
      Stand;
      Stand;
      Check (RIU_Connecting (1, 1919),
             "RIU held: the first session freed set up with 1919, the "
             & "order for 1818 given up at 1919's location (3.9.3.5 a), "
             & "b)); got " & R.Info (1).State'Image & " to"
             & R.Info (1).RBC.NID_RBC'Image);
      Give_Radio_Message (2, Msg (MCat.Track_M39, Now_T (1)));
      Stand;
      Stand;
      Check (R.Info (2).State = R.Idle and then RIU_Connecting (1, 1919),
             "RIU held: the second session freed stays idle, no set-up "
             & "with 1818; got " & R.Info (2).State'Image);
   end Scenario_Session_RIU_Held_Given_Up;

   function Standstill return Boolean is (EVC_Odometry.Standstill);

   --  The service brake of T_NVCONTACT (5 s, M_NVCONTACT 1) applied at
   --  72 km/h: the session ordered at 100 m with RBC 300, established
   --  at 150 m, the train at 320 m. Hole: an announced radio hole from
   --  400 m to 600 m (packet 68 of a group at 200 m); End_At: a group
   --  there orders the termination of the session (0: none); Again_At:
   --  a group there orders a session with RBC 300 again (0: none);
   --  EOA_M: a group at 50 m gives an MA to there (0: none); SBTSMPERM
   --  the Q_NVSBTSMPERM of the national values; Contact_S T_NVCONTACT
   --  (5 s: the brake from 250 m, 8 s: from 310 m). The train runs in
   --  level 1 to 210 m (the groups at 50 m and 200 m read there), in
   --  level 2 in FS to 230 m, then in Mode and Level; Reaction the
   --  M_NVCONTACT. Override: the train running number entered and the
   --  V_NVALLOWOVTRP 100 km/h, so that the driver may select the
   --  override running (5.8.2.1); L1_At: a group there orders level 1
   --  now with level 1 information (an MA to 2000 m, its gradient and
   --  SSP) (0: none). Checked: the
   --  reaction applied in level 2 in FS (4.5.2 Figure 1)
   procedure Contact_Brake_Running (Hole      : Boolean;
                                    End_At    : Integer_64;
                                    Again_At  : Integer_64 := 0;
                                    EOA_M     : Integer_64 := 0;
                                    SBTSMPERM : Natural := 1;
                                    Contact_S : Natural := 5;
                                    Mode      : EVC_Modes.Mode_T :=
                                      EVC_Modes.M_FS;
                                    Level     : EVC_Modes.Level_T :=
                                      EVC_Modes.L2;
                                    Reaction  : Natural := 1;
                                    Override  : Boolean := False;
                                    L1_At     : Integer_64 := 0)
   is
      use EVC_Modes;
      NV : Sim_Telegrams.T3.Packet_T := Sim_Telegrams.National_Values (123);
      C  : T68.Packet_T;
   begin
      Start_X;
      if Override then
         --  the train running number (5.8.2.1 c)
         Input (DMI, (16#41#, 6, 0, 0, 0, 1, 4, 49, 50, 51, 52));
         Stand_X (100);
         NV.V_NVALLOWOVTRP := 20;
      end if;
      NV.T_NVCONTACT := ETCS_Variables.T_NVCONTACT_T (Contact_S);
      NV.M_NVCONTACT := ETCS_Variables.M_NVCONTACT_T (Reaction);
      NV.Q_NVSBTSMPERM := ETCS_Variables.Q_NVSBTSMPERM_T (SBTSMPERM);
      if EOA_M > 0 then
         Add_Group (Group (5, 50));
         Carry (Track_N, 0, SSP ((1 => (0, 100, True))));
         Carry (Track_N, 0, Grad ((1 => (0, 0))));
         Carry (Track_N, 1, MA_Of ((1 => Natural (EOA_M - 50))));
      end if;
      Order_Group (10, 100, Q_RBC => 1, NID_RBC => 300);
      Carry (Track_N, 1, NV);
      if Hole then
         Add_Group (Group (20, 200));
         C.Q_DIR := 2;
         C.Q_SCALE := 1;
         C.Q_TRACKINIT := 0;
         C.Has_D_TRACKCOND := True;
         C.D_TRACKCOND := 200;
         C.L_TRACKCOND := 200;
         C.M_TRACKCOND := 4;
         Carry (Track_N, 0, C);
      end if;
      if End_At > 0 then
         Order_Group (30, End_At, Q_RBC => 0, NID_RBC => 300);
      end if;
      if Again_At > 0 then
         Order_Group (40, Again_At, Q_RBC => 1, NID_RBC => 300);
      end if;
      if L1_At > 0 then
         Add_Group (Group (50, L1_At));
         Carry (Track_N, 0, EVC_Test_Levels.Order
                              (ETCS_Variables.M_LEVELTR_Level_1, -1));
         Carry (Track_N, 0, MA_Of ((1 => 2_000)));
         Carry (Track_N, 1, Grad ((1 => (0, 0), 2 => (2_500, End_Mark))));
         Carry (Track_N, 1, SSP ((1 => (0, 100, False),
                                  2 => (2_500, End_Mark, False))));
      end if;
      Run_X (15_000);
      Establish (1);
      Run_X (21_000, 200);
      EVC_Core.Set_Mode_For_Test (M_FS, L2);
      Run_X (23_000, 200);
      if Mode /= M_FS or else Level /= L2 then
         EVC_Core.Set_Mode_For_Test (Mode, Level);
      end if;
      Run_X (32_000, 200);
      if Mode = M_FS and then Level = L2 and then Reaction = 1 then
         Check (EVC_Sessions.Service_Brake and then not Standstill,
                "contact brake: T_NVCONTACT passed while running in level "
                & "2 in FS, reaction service brake (3.16.3.4.2 b)");
      end if;
   end Contact_Brake_Running;

   --  Cycles at standstill until the service brake of T_NVCONTACT ends
   procedure Stand_Until_Contact_Released is
   begin
      for K in 1 .. 30 loop
         Stand;
         exit when not EVC_Sessions.Service_Brake;
      end loop;
   end Stand_Until_Contact_Released;

   procedure Scenario_Contact_Brake_Session_Ended is
   begin
      Contact_Brake_Running (Hole => False, End_At => 400);
      Run_X (45_000, 200);
      Check (not R.Established (1) and then not Standstill
             and then EVC_Sessions.Service_Brake,
             "contact brake ended: the session terminated by order while "
             & "running (3.5.5.1 a): the service brake of T_NVCONTACT "
             & "kept (3.14.1.7); state "
             & R.Info (1).State'Image);
      Stand_Until_Contact_Released;
      Check (not EVC_Sessions.Service_Brake and then Standstill,
             "contact brake ended: released at standstill (3.14.1.7, "
             & "3.16.3.4.5 a)");
   end Scenario_Contact_Brake_Session_Ended;

   procedure Scenario_Contact_Brake_Radio_Hole is
   begin
      Contact_Brake_Running (Hole => True, End_At => 0);
      Run_X (45_000, 200);
      Check (EVC_Track_Conditions.Engine_In_Radio_Hole
             and then not Standstill and then EVC_Sessions.Service_Brake,
             "contact brake hole: the engine enters an announced radio "
             & "hole while running, the supervision stopped "
             & "(3.16.3.4.1.3): the service brake of T_NVCONTACT kept "
             & "(3.14.1.7); hole "
             & EVC_Track_Conditions.Engine_In_Radio_Hole'Image
             & " standstill " & Boolean'Image (Standstill) & " brake "
             & EVC_Sessions.Service_Brake'Image & " mode "
             & EVC_Core.Mode'Image);
      Stand_Until_Contact_Released;
      Check (not EVC_Sessions.Service_Brake and then Standstill,
             "contact brake hole: released at standstill (3.14.1.7, "
             & "3.16.3.4.5 a)");
   end Scenario_Contact_Brake_Radio_Hole;

   procedure Scenario_Contact_Brake_New_Session is
   begin
      Contact_Brake_Running (Hole => False, End_At => 400,
                             Again_At => 1_700);
      --  no 39: the termination after the repetitions of 156
      Run_X (165_000, 200);
      Check (R.Supervising = R.No_Session and then not Standstill
             and then EVC_Sessions.Service_Brake,
             "contact brake again: the session terminated (3.5.5.3.2), "
             & "the train running: the service brake kept (3.14.1.7); "
             & "state " & R.Info (1).State'Image);
      Run_X (171_000, 200);
      Give_Radio_Event (1, Connection_Set_Up);
      Step_X (200);
      Check (EVC_Sessions.Service_Brake,
             "contact brake again: the connection set up again, no "
             & "message yet: kept; state " & R.Info (1).State'Image);
      Give_Radio_Message (1, Msg (MCat.Track_M32, Now_T, 0, 7, 48));
      Step_X (200);
      Give_Radio_Message (1, Msg (MCat.Track_M38, Now_T));
      Step_X (200);
      Check (R.Established (1) and then not Standstill
             and then not EVC_Sessions.Service_Brake,
             "contact brake again: a message from the RBC of the session "
             & "established again releases the service brake, the train "
             & "running (3.14.1.7); state " & R.Info (1).State'Image);
   end Scenario_Contact_Brake_New_Session;

   procedure Scenario_Contact_Brake_Termination_Ack is
   begin
      Contact_Brake_Running (Hole => False, End_At => 400);
      Run_X (45_000, 200);
      Check (R.Info (1).State = R.Terminating
             and then EVC_Sessions.Service_Brake,
             "contact brake 39: the termination ordered, 156 sent "
             & "(3.5.5.2 a): the service brake kept (3.14.1.7)");
      Give_Radio_Message (1, Msg (MCat.Track_M39, Now_T (1)));
      Step_X (200);
      Check (R.Supervising = R.No_Session and then not Standstill
             and then not EVC_Sessions.Service_Brake,
             "contact brake 39: the 39 of the RBC whose contact applied "
             & "it, received while running, releases the service brake "
             & "(3.14.1.7), the session terminated (3.5.5.2 c)");
   end Scenario_Contact_Brake_Termination_Ack;

   --  The command byte of the train interface last given and what the
   --  speed and distance monitoring is in
   function TIU_Command return Natural is (Last_TIU mod 256);
   function Monitoring_Image return String is
     (EVC_Core.Supervision.Active'Image & " "
      & EVC_Core.Supervision.Monitoring'Image & " "
      & EVC_Core.Supervision.Status'Image & " V_Perm"
      & EVC_Core.Supervision.V_Perm'Image & " TIU"
      & TIU_Command'Image);
   --  The monitoring commands no brake of its own
   function Monitoring_Quiet return Boolean is
     (not EVC_Core.Supervision.EB and then not EVC_Core.Supervision.SB);
   function In_TSM return Boolean is
     (EVC_Core.Supervision.Active
      and then EVC_Core.Supervision.Monitoring in EVC_SDM.TSM);

   procedure Scenario_Contact_Brake_SB_Not_Allowed is
      EBC : constant Natural := Natural (EVC_Ports.TIU_EBC);
      SBC : constant Natural := Natural (EVC_Ports.TIU_SBC);
   begin
      --  in target speed monitoring, the use of the service brake not
      --  allowed: the emergency brake instead
      Contact_Brake_Running (Hole => False, End_At => 0, EOA_M => 530,
                             SBTSMPERM => 0, Contact_S => 8);
      Check (In_TSM and then Monitoring_Quiet and then TIU_Command = EBC,
             "contact brake not allowed: in target speed monitoring with "
             & "Q_NVSBTSMPERM No, the emergency brake instead of the "
             & "service brake of T_NVCONTACT (3.13.10.2.3); "
             & Monitoring_Image);
      --  an MA to 5000 m: ceiling speed monitoring, the emergency brake
      --  kept until its own release (3.13.10.2.2, 3.14.1.7); the group
      --  read in level 1, the brake kept there
      EVC_Core.Set_Mode_For_Test (EVC_Modes.M_FS, EVC_Modes.L1);
      Add_Group (Group (6, 340));
      Carry (Track_N, 0, SSP ((1 => (0, 100, True))));
      Carry (Track_N, 0, Grad ((1 => (0, 0))));
      Carry (Track_N, 1, MA_Of ((1 => 4_660)));
      Run_X (36_000, 200);
      Check (not In_TSM and then Monitoring_Quiet and then not Standstill
             and then EVC_Sessions.Service_Brake and then TIU_Command = EBC,
             "contact brake not allowed: out of target speed monitoring "
             & "the emergency brake triggered instead stays until the "
             & "release of T_NVCONTACT's brake (3.13.10.2.2); "
             & Monitoring_Image);
      Stand_Until_Contact_Released;
      Stand_X (100);
      Check (not EVC_Sessions.Service_Brake and then Standstill
             and then TIU_Command = 0,
             "contact brake not allowed: released at standstill as the "
             & "service brake would be (3.14.1.7); " & Monitoring_Image);
      --  in ceiling speed monitoring the national value has no effect
      Contact_Brake_Running (Hole => False, End_At => 0, EOA_M => 5_000,
                             SBTSMPERM => 0);
      Check (not In_TSM and then Monitoring_Quiet and then TIU_Command = SBC,
             "contact brake not allowed: in ceiling speed monitoring the "
             & "service brake of T_NVCONTACT (3.13.10.2.3: only in target "
             & "speed monitoring); " & Monitoring_Image);
      --  triggered in ceiling speed monitoring, then target speed
      --  monitoring: triggered as the service brake, it stays one
      --  (3.13.10.2.2)
      Contact_Brake_Running (Hole => False, End_At => 0, EOA_M => 530,
                             SBTSMPERM => 0);
      Check (In_TSM and then Monitoring_Quiet and then TIU_Command = SBC,
             "contact brake not allowed: triggered as the service brake "
             & "before target speed monitoring, the service brake still "
             & "(3.13.10.2.2); " & Monitoring_Image);
   end Scenario_Contact_Brake_SB_Not_Allowed;

   --  T_NVCONTACT passed in Mode and Level, the session established:
   --  4.5.2 Figure 1 gives the supervision (3.16.3.4) to level 2 in SM,
   --  FS, AD, LS and OS only, so neither reaction is applied elsewhere
   --  (4.5.2.1); [41] fires from those five modes only (4.6.2)
   procedure Contact_Inactive (Mode  : EVC_Modes.Mode_T;
                               Level : EVC_Modes.Level_T;
                               What  : String) is
      use EVC_Modes;
   begin
      Contact_Brake_Running (Hole => False, End_At => 0, Mode => Mode,
                             Level => Level);
      Check (R.Established (1) and then not EVC_Sessions.Service_Brake,
             "contact level: T_NVCONTACT passed " & What & ", the session "
             & "established: no service brake (4.5.2 Figure 1, 4.5.2.1); "
             & "state " & R.Info (1).State'Image & " mode "
             & EVC_Core.Mode'Image);
      Contact_Brake_Running (Hole => False, End_At => 0, Mode => Mode,
                             Level => Level, Reaction => 0);
      Check (not EVC_Sessions.T_NVCONTACT_Trip
             and then EVC_Core.Mode /= M_TR,
             "contact level: T_NVCONTACT passed " & What & ", reaction "
             & "train trip: no [41] (4.5.2 Figure 1, 4.6.2); mode "
             & EVC_Core.Mode'Image);
   end Contact_Inactive;

   procedure Scenario_Contact_Level_Modes is
      use EVC_Modes;
   begin
      --  (a) level 1 after level 2, the session still established
      Contact_Inactive (M_FS, L1, "in level 1 in FS after level 2");
      --  (b), (c) level 2 in SR, SH and SB
      Contact_Inactive (M_SR, L2, "in level 2 in SR");
      Contact_Inactive (M_SH, L2, "in level 2 in SH");
      Contact_Inactive (M_SB, L2, "in level 2 in SB");
      --  (d) level 2 in FS: the reaction, as before (the helper checks
      --  the service brake)
      Contact_Brake_Running (Hole => False, End_At => 0);
      Contact_Brake_Running (Hole => False, End_At => 0, Reaction => 0);
      Check (EVC_Sessions.T_NVCONTACT_Trip or else EVC_Core.Mode = M_TR,
             "contact level: T_NVCONTACT passed in level 2 in FS, reaction "
             & "train trip: [41] (3.16.3.4.2 a)); mode "
             & EVC_Core.Mode'Image);
      --  (e) applied in FS, then SR by the override selected running
      --  ([37]): revoked on entering SR (4.12.1.2 Table: R under SR)
      Contact_Brake_Running (Hole => False, End_At => 0, Override => True);
      Check (EVC_Sessions.Service_Brake and then not Standstill,
             "contact level: applied in FS before the override");
      Input (DMI, (16#40#, 3, 0, 0, 0, 6, 0, 0));
      Run_X (33_000, 200);
      Check (EVC_Core.Mode = M_SR and then not Standstill
             and then not EVC_Sessions.Service_Brake,
             "contact level: the service brake of T_NVCONTACT applied in "
             & "FS revoked on entering SR by [37], the train running "
             & "(4.12.1.2 Table); mode " & EVC_Core.Mode'Image);
      --  (f) applied in level 2 in FS, then level 1 by a transition
      --  order, the mode staying FS: kept running, released at
      --  standstill (3.14.1.7)
      Contact_Brake_Running (Hole => False, End_At => 0, L1_At => 340);
      Run_X (36_000, 200);
      Check (EVC_Core.Mode = M_FS and then EVC_Core.Level = L1
             and then not Standstill and then EVC_Sessions.Service_Brake,
             "contact level: applied in level 2 in FS, kept in level 1 in "
             & "FS, the train running (3.14.1.7); mode "
             & EVC_Core.Mode'Image & ", level " & EVC_Core.Level'Image);
      Stand_Until_Contact_Released;
      Check (not EVC_Sessions.Service_Brake and then Standstill,
             "contact level: released in level 1 at standstill "
             & "(3.14.1.7)");
      --  (g) the same, released running by a new message of the RBC
      Contact_Brake_Running (Hole => False, End_At => 0, L1_At => 340);
      Run_X (36_000, 200);
      Give_Radio_Message (1, Msg (MCat.Track_M24, Now_T));
      Step_X (200);
      Check (EVC_Core.Level = L1 and then not Standstill
             and then not EVC_Sessions.Service_Brake,
             "contact level: released in level 1 running by a new message "
             & "of the RBC (3.14.1.7); level " & EVC_Core.Level'Image);
   end Scenario_Contact_Level_Modes;

   --  After Contact_Brake_Running in ceiling speed monitoring (an MA to
   --  5000 m, Q_NVSBTSMPERM 0, no T_NVCONTACT reaction), in level 1: a
   --  group at 330 m gives an MA to EOA_M and links a group 99 at 350 m
   --  that is not there, linking reaction the service brake
   procedure Linked_Short_MA (EOA_M : Integer_64) is
   begin
      EVC_Core.Set_Mode_For_Test (EVC_Modes.M_FS, EVC_Modes.L1);
      Add_Group (With_Links (Group (6, 330),
                             Link_To ((1 => 20), (1 => 99), 5, 1)));
      Carry (Track_N, 0, SSP ((1 => (0, 100, True))));
      Carry (Track_N, 0, Grad ((1 => (0, 0))));
      Carry (Track_N, 1, MA_Of ((1 => Natural (EOA_M - 330))));
   end Linked_Short_MA;

   --  Runs on until the linking reaction's service brake is specified
   procedure Run_Until_Linking_Brake is
   begin
      while Train_Cm < 45_000
        and then not EVC_Procedures.Brake_Demand.SB (EVC_Procedures.Linking)
      loop
         Step_X (200);
      end loop;
   end Run_Until_Linking_Brake;

   function Procedures_SB_Image return String is
     ("Train Data "
      & EVC_Procedures.Brake_Demand.SB (EVC_Procedures.Train_Data)'Image
      & " linking "
      & EVC_Procedures.Brake_Demand.SB (EVC_Procedures.Linking)'Image
      & " at" & Integer_64'Image (Train_Cm / 100) & " m; "
      & Monitoring_Image);

   procedure Scenario_Procedures_SB_Per_Source is
      EBC : constant Natural := Natural (EVC_Ports.TIU_EBC);
      SBC : constant Natural := Natural (EVC_Ports.TIU_SBC);
   begin
      --  (a) the Train Data changed by the train interface while running
      --  in ceiling speed monitoring: the service brake (5.17.2.2 S2)
      Contact_Brake_Running (Hole => False, End_At => 0, EOA_M => 5_000,
                             SBTSMPERM => 0, Reaction => 2);
      Linked_Short_MA (600);
      EVC_Core.Handle_Input (TIU, (13, 0));
      Run_X (32_200, 200);
      EVC_Core.Handle_Input (TIU, (13, 128 + 1));
      Run_X (32_400, 200);
      Check (not In_TSM and then Monitoring_Quiet and then TIU_Command = SBC,
             "per source: the Train Data brake in ceiling speed monitoring, "
             & "the service brake (5.17.2.2 S2, 3.13.10.2.3); "
             & Procedures_SB_Image);
      --  the group at 330 m: the MA to 600 m, target speed monitoring;
      --  triggered as the service brake, the Train Data brake stays one
      Run_X (33_600, 200);
      Check (In_TSM and then Monitoring_Quiet and then TIU_Command = SBC,
             "per source: the Train Data brake triggered before target "
             & "speed monitoring stays the service brake (3.13.10.2.2); "
             & Procedures_SB_Image);
      --  the linked group missed: the linking reaction newly specified in
      --  target speed monitoring, the emergency brake instead
      Run_Until_Linking_Brake;
      Check (In_TSM and then Monitoring_Quiet
             and then TIU_Command = EBC + SBC,
             "per source: the linking reaction specified in target speed "
             & "monitoring while the Train Data brake is on, the emergency "
             & "brake instead (3.13.10.2.3), the Train Data's service brake "
             & "kept (3.13.10.2.2); " & Procedures_SB_Image);

      --  (b) the linking reaction first, in target speed monitoring: the
      --  emergency brake instead
      Contact_Brake_Running (Hole => False, End_At => 0, EOA_M => 5_000,
                             SBTSMPERM => 0, Reaction => 2);
      Linked_Short_MA (600);
      EVC_Core.Handle_Input (TIU, (13, 0));
      Run_Until_Linking_Brake;
      Check (In_TSM and then Monitoring_Quiet and then TIU_Command = EBC,
             "per source: the linking reaction in target speed monitoring, "
             & "the emergency brake instead (3.13.10.2.3); "
             & Procedures_SB_Image);
      --  an MA to 5000 m: ceiling speed monitoring, the emergency brake
      --  kept until the linking reaction's own release (3.13.10.2.2)
      Add_Group (Group (7, 390));
      Carry (Track_N, 0, SSP ((1 => (0, 100, True))));
      Carry (Track_N, 0, Grad ((1 => (0, 0))));
      Carry (Track_N, 1, MA_Of ((1 => 4_610)));
      Run_X (40_000, 200);
      Check (not In_TSM and then Monitoring_Quiet and then TIU_Command = EBC,
             "per source: out of target speed monitoring the linking "
             & "reaction's emergency brake stays (3.13.10.2.2); "
             & Procedures_SB_Image);
      --  the Train Data brake newly specified in ceiling speed monitoring:
      --  the service brake beside the emergency brake
      EVC_Core.Handle_Input (TIU, (13, 128 + 1));
      Run_X (40_400, 200);
      Check (not In_TSM and then Monitoring_Quiet
             and then TIU_Command = EBC + SBC,
             "per source: the Train Data brake specified in ceiling speed "
             & "monitoring, the service brake (3.13.10.2.3), the linking "
             & "reaction's emergency brake kept; " & Procedures_SB_Image);
      --  at standstill the linking reaction is released (3.14.1.6) and its
      --  emergency brake with it; the Train Data brake waits for the
      --  driver's acknowledgement (3.14.1.7.2), the service brake
      Stand_X (500);
      Check (Standstill
             and then not EVC_Procedures.Brake_Demand.SB
                            (EVC_Procedures.Linking)
             and then EVC_Procedures.Brake_Demand.SB
                        (EVC_Procedures.Train_Data)
             and then TIU_Command = SBC,
             "per source: the linking reaction released at standstill "
             & "(3.14.1.6) ends its emergency brake although the Train "
             & "Data brake still specifies its service brake, which stays "
             & "one (3.13.10.2.2, 3.14.1.7.2); " & Procedures_SB_Image);
   end Scenario_Procedures_SB_Per_Source;

   --  After Contact_Brake_Running (no T_NVCONTACT reaction), in level 1:
   --  a group at 330 m gives a text to be acknowledged, the service brake
   --  if it is not (Q_TEXTCONFIRM 2), displayed for 12 m
   procedure Text_To_Acknowledge is
      C  : Sim_Telegrams.Text_Conditions_T;
      P  : ETCS_Track_Packets.P74.Packet_T;
      W  : Writer_T;
      OK : Boolean;
   begin
      EVC_Core.Set_Mode_For_Test (EVC_Modes.M_FS, EVC_Modes.L1);
      C.L_M := 12;
      C.Confirm := 2;
      P := Sim_Telegrams.Fixed_Text (0, C);
      P.Q_TEXTCONFIRM := 2;
      P.Has_Q_CONFTEXTDISPLAY := True;
      Add_Group (Group (21, 330));
      ETCS_Track_Packets.P74.Encode (P, W, OK);
      Finish_Carry (Track_N, 0, W, OK);
      Run_X (35_400, 200);
   end Text_To_Acknowledge;

   function Text_Image return String is
     ("texts" & EVC_Text_Messages.Displayed'Image & " brake "
      & EVC_Text_Messages.Service_Brake'Image
      & " at" & Integer_64'Image (Train_Cm / 100) & " m; "
      & Monitoring_Image);

   procedure Scenario_Text_Brake_SB_Not_Allowed is
      EBC : constant Natural := Natural (EVC_Ports.TIU_EBC);
      SBC : constant Natural := Natural (EVC_Ports.TIU_SBC);
   begin
      Contact_Brake_Running (Hole => False, End_At => 0, EOA_M => 600,
                             SBTSMPERM => 0, Reaction => 2);
      Text_To_Acknowledge;
      Check (In_TSM and then Monitoring_Quiet
             and then EVC_Text_Messages.Service_Brake
             and then TIU_Command = EBC,
             "text brake not allowed: a text not acknowledged by its end in "
             & "target speed monitoring with Q_NVSBTSMPERM No, the emergency "
             & "brake instead of its service brake (3.13.10.2.3, "
             & "3.12.3.4.7); " & Text_Image);
      Contact_Brake_Running (Hole => False, End_At => 0, EOA_M => 5_000,
                             SBTSMPERM => 0, Reaction => 2);
      Text_To_Acknowledge;
      Check (not In_TSM and then Monitoring_Quiet
             and then EVC_Text_Messages.Service_Brake
             and then TIU_Command = SBC,
             "text brake not allowed: in ceiling speed monitoring the "
             & "service brake of the text not acknowledged (3.13.10.2.3: "
             & "only in target speed monitoring); " & Text_Image);
   end Scenario_Text_Brake_SB_Not_Allowed;

   --  A group at 360 m gives an MA to EOA_M, a group at 370 m a second
   --  text to be acknowledged, the service brake if it is not, displayed
   --  for 12 m: read while the first is displayed, it is held behind it
   --  and its end comes at 382 m; the train runs on to 390 m
   procedure Second_Text_To_Acknowledge (EOA_M : Integer_64) is
      C  : Sim_Telegrams.Text_Conditions_T;
      P  : ETCS_Track_Packets.P74.Packet_T;
      W  : Writer_T;
      OK : Boolean;
   begin
      Add_Group (Group (22, 360));
      Carry (Track_N, 0, SSP ((1 => (0, 100, True))));
      Carry (Track_N, 0, Grad ((1 => (0, 0))));
      Carry (Track_N, 1, MA_Of ((1 => Natural (EOA_M - 360))));
      C.L_M := 12;
      C.Confirm := 2;
      P := Sim_Telegrams.Fixed_Text (0, C);
      P.Q_TEXTCONFIRM := 2;
      P.Has_Q_CONFTEXTDISPLAY := True;
      Add_Group (Group (23, 370));
      ETCS_Track_Packets.P74.Encode (P, W, OK);
      Finish_Carry (Track_N, 0, W, OK);
      Run_X (39_000, 200);
   end Second_Text_To_Acknowledge;

   function Two_Texts_Image return String is
     ("EB " & EVC_Text_Messages.Emergency_Brake'Image & " "
      & Text_Image);

   --  Two texts to be acknowledged with the service brake, the brake of
   --  each triggered when its own end comes before its acknowledgement
   --  and released by its own acknowledgement (3.12.3.4.7, 3.14.1.7.5,
   --  3.13.10.2.2, 3.13.10.2.3 for every source): First_TSM whether the
   --  first one's comes in target speed monitoring with Q_NVSBTSMPERM
   --  No (the second's then in ceiling speed monitoring), else the reverse
   procedure Two_Texts_Brake (First_TSM : Boolean) is
      EBC   : constant Natural := Natural (EVC_Ports.TIU_EBC);
      SBC   : constant Natural := Natural (EVC_Ports.TIU_SBC);
      First : constant Natural := (if First_TSM then EBC else SBC);
      Later : constant Natural := (if First_TSM then SBC else EBC);
      Name  : constant String :=
        "two texts (first in " & (if First_TSM then "TSM" else "CSM")
        & "): ";
   begin
      Contact_Brake_Running (Hole => False, End_At => 0,
                             EOA_M => (if First_TSM then 600 else 5_000),
                             SBTSMPERM => 0, Reaction => 2);
      Text_To_Acknowledge;
      Check (In_TSM = First_TSM and then Monitoring_Quiet
             and then TIU_Command = First,
             Name & "the first text's brake; " & Two_Texts_Image);
      Second_Text_To_Acknowledge (if First_TSM then 5_000 else 640);
      Check (In_TSM /= First_TSM and then Monitoring_Quiet
             and then TIU_Command = EBC + SBC,
             Name & "the second text's brake triggered of its own, both "
             & "commands (3.13.10.2.2, 3.13.10.2.3); " & Two_Texts_Image);
      Ack_Text (1);
      Run_X (39_400, 200);
      Check (TIU_Command = Later,
             Name & "the first acknowledged, its command released, the "
             & "second's kept (3.14.1.7.5); " & Two_Texts_Image);
      Stand_X (1_200);
      Ack_Text (2);
      Stand_X (200);
      Check (TIU_Command = 0 and then not EVC_Text_Messages.Service_Brake,
             Name & "the second acknowledged, no text brake; "
             & Two_Texts_Image);
   end Two_Texts_Brake;

   procedure Scenario_Two_Texts_Brake is
   begin
      Two_Texts_Brake (First_TSM => False);
      Two_Texts_Brake (First_TSM => True);
   end Scenario_Two_Texts_Brake;

   --  The request for shunting of Scenario_SH_Request_Failed sent (130,
   --  5.6.2.2 A045, S050: MSG_ONBOARD waiting 4) in SR at standstill
   procedure SH_Request_In_SR (D : Unsigned_64) is
      N : Natural;
   begin
      SoM_L2_At_S20;
      Send (Action (5));
      Give_Radio_Message (1, SR_Authorisation (D));
      Stand;
      Send (Frame (EVC_DMI_Port.MSG_DRIVER_ACTION, (2, 1, 0, 0, 0)));
      Stand;
      N := EVC_Radio_Authority.SH_Requests_Sent;
      Send (Action (7));
      Stand;
      Check (EVC_Modes."=" (EVC_Core.Mode, EVC_Modes.M_SR)
             and then EVC_Radio_Authority.SH_Requests_Sent = N + 1
             and then EVC_Radio_Authority.SH_Waiting
             and then Onboard_Byte (12) = 4,
             "SH request: 130 sent, the RBC's reply awaited (5.6.2.2 A045, "
             & "S050), got" & EVC_Radio_Authority.SH_Requests_Sent'Image
             & Onboard_Byte (12)'Image);
   end SH_Request_In_SR;

   procedure Scenario_SH_Request_Session_Lost is
      N : Natural;

      --  message 28 answering the latest request for shunting, LRBG 10
      function SH_Authorised return Byte_Array is
         W : Writer_T;
         V : ETCS_Message.Value_Array := (others => 0);
      begin
         V (3) := Now_T;
         V (5) := 123;
         V (6) := 10;
         V (7) := Unsigned_64 (EVC_Radio_Authority.SH_Request_Stamp);
         Start_Message (W, MCat.Track_M28, V);
         return Message_Bytes (W);
      end SH_Authorised;
   begin
      --  the RBC orders the termination while the reply is awaited:
      --  the time-outs of 5.6.4.1.1 run on without a session, the
      --  repetitions not sent, and after the count the request fails
      --  (5.6.4.1.2), no 130 of it to the next session
      SH_Request_In_SR (500);
      N := EVC_Radio_Authority.SH_Requests_Sent;
      Order_Group (20, 200, Q_RBC => 1, NID_RBC => 300);
      Give_Radio_Message (1, Terminate_Order (10));
      Stand;
      Check (Output_Of (156) > 0,
             "SH request, session lost: the termination ordered, 156 "
             & "(3.5.5.1 a)");
      Give_Radio_Message (1, Msg (MCat.Track_M39, Now_T (1)));
      Stand_X (20_000);
      Check (not R.In_Communication
             and then EVC_Radio_Authority.SH_Waiting
             and then EVC_Radio_Authority.SH_Requests_Sent = N
             and then Onboard_Byte (12) = 4,
             "SH request, session lost: no repetition without a session "
             & "(5.6.4.1.1), the reply still awaited, got"
             & R.In_Communication'Image
             & EVC_Radio_Authority.SH_Requests_Sent'Image & N'Image);
      Stand_X (45_000);
      Check (not EVC_Radio_Authority.SH_Waiting
             and then EVC_Radio_Authority.SH_Request_Failed
             and then EVC_Radio_Authority.SH_Requests_Sent = N
             and then Onboard_Byte (12) /= 4,
             "SH request, session lost: failed after the count (5.6.4.1.2), "
             & "got" & EVC_Radio_Authority.SH_Waiting'Image
             & EVC_Radio_Authority.SH_Request_Failed'Image
             & Onboard_Byte (12)'Image);
      Run_X (25_000, 80);
      Establish (1);
      Stand_X (2_000);
      Check (R.In_Communication
             and then EVC_Radio_Authority.SH_Requests_Sent = N,
             "SH request, session lost: no 130 of the failed request to the "
             & "next session (5.6.4.1.2), got" & R.In_Communication'Image
             & EVC_Radio_Authority.SH_Requests_Sent'Image & N'Image);
      Send (Action (7));
      Stand;
      Check (EVC_Radio_Authority.SH_Requests_Sent = N + 1
             and then EVC_Radio_Authority.SH_Waiting,
             "SH request, session lost: a new selection taken after the "
             & "failure (5.6.2.2 A045), got"
             & EVC_Radio_Authority.SH_Requests_Sent'Image);

      --  the session back within the count: the next repetition goes
      --  out on it at its time-out (5.6.4.1.1), not at the session's
      --  establishment; the count ends the request (5.6.4.1.2)
      SH_Request_In_SR (500);
      N := EVC_Radio_Authority.SH_Requests_Sent;
      Order_Group (20, 100, Q_RBC => 1, NID_RBC => 300);
      Give_Radio_Message (1, Terminate_Order (10));
      Stand;
      Give_Radio_Message (1, Msg (MCat.Track_M39, Now_T (1)));
      Stand_X (20_000);
      Run_X (15_000, 80);
      Establish (1);
      Stand;
      Check (R.In_Communication
             and then EVC_Radio_Authority.SH_Requests_Sent = N
             and then EVC_Radio_Authority.SH_Waiting,
             "SH request, session back within the count: no 130 at the "
             & "establishment (5.6.4.1.1), got" & R.In_Communication'Image
             & EVC_Radio_Authority.SH_Requests_Sent'Image & N'Image);
      Stand_X (12_000);
      Check (EVC_Radio_Authority.SH_Requests_Sent = N + 1
             and then EVC_Radio_Authority.SH_Waiting,
             "SH request, session back within the count: the third "
             & "repetition on it (5.6.4.1.1), got"
             & EVC_Radio_Authority.SH_Requests_Sent'Image & N'Image);
      Stand_X (15_000);
      Check (not EVC_Radio_Authority.SH_Waiting
             and then EVC_Radio_Authority.SH_Request_Failed
             and then EVC_Radio_Authority.SH_Requests_Sent = N + 1,
             "SH request, session back within the count: failed after the "
             & "count (5.6.4.1.2), got" & EVC_Radio_Authority.SH_Waiting'Image
             & EVC_Radio_Authority.SH_Requests_Sent'Image & N'Image);

      --  the mode changes while the reply is awaited: SR to TR at the
      --  end of the SR distance; "SH authorised" naming the request is
      --  rejected in TR (4.8.4.2), the mode stays
      SH_Request_In_SR (100);
      Run_X (20_000, 100);
      Stand_X (3_000);
      Give_Radio_Message (1, SH_Authorised);
      Stand_X (500);
      Check (EVC_Modes."=" (EVC_Core.Mode, EVC_Modes.M_TR)
             and then EVC_Radio_Authority.SH_Answer = 0
             and then EVC_Radio_Authority.SH_Waiting,
             "SH request, mode changed to TR: SH authorised rejected "
             & "(4.8.4.2), the reply still awaited (4.8.4.2 [1]: taken in "
             & "PT after the recognition of the exit from TR), got "
             & EVC_Core.Mode'Image & EVC_Radio_Authority.SH_Answer'Image
             & EVC_Radio_Authority.SH_Waiting'Image);
      EVC_Config.Set_Radio_For_Test (EVC_Config.Default_Radio);
   end Scenario_SH_Request_Session_Lost;

   --  The session with RBC 300 terminated by 3.5.3.7.4.1 in FS level 2,
   --  then, while message 156 is repeated, the desk closed (End of
   --  Mission) or, By_Level, an immediate order to level 1 taken from
   --  the group at 160 m
   procedure Session_Pending_End (By_Level : Boolean) is
      Opened : Boolean := False;
      P41    : TP41.Packet_T;
   begin
      Start_X;
      Order_Group (10, 100, Q_RBC => 1, NID_RBC => 300);
      if By_Level then
         P41.Q_DIR := 1;
         P41.Q_SCALE := 1;
         P41.D_LEVELTR := ETCS_Variables.D_LEVELTR_Now_The_Level_Transition;
         P41.M_LEVELTR := ETCS_Variables.M_LEVELTR_Level_1;
         Add_Group (Group (20, 160));
         Carry (Track_N, 0, P41);
      end if;
      EVC_Core.Set_Mode_For_Test (EVC_Modes.M_FS, EVC_Modes.L2);
      Run_X (15_000);
      Give_Radio_Event (1, Connection_Set_Up);
      Stand;
      Give_Radio_Message (1, Msg (MCat.Track_M32, Now_T, 0, 7, 48));
      Stand;
      Check (R.Info (1).State = R.Established,
             "pending EoM: established, 159 sent (3.5.3.7 d)");
      for I in 1 .. 2 loop
         Sample (0);
         EVC_Core.Tick (15_000);
         Take;
      end loop;
      Check (R.Info (1).State = R.Terminating,
             "pending EoM: 159 repeated and still unacknowledged: the "
             & "session terminated (3.5.3.7.4.1)");
      if By_Level then
         Run_X (17_000);
         Check (EVC_Modes."=" (EVC_Core.Level, EVC_Modes.L1)
                and then R.Info (1).State = R.Terminating,
                "pending level 1: the order to level 1 taken, 156 still "
                & "repeated (3.5.5.3.1)");
      else
         --  the TIU input Cab_A_Active (EVC_Ports) off: SB, End of
         --  Mission
         Input (TIU, (Byte (TIU_Signal_T'Pos (Cab_A_Active) + 1), 0));
         Stand;
         Check (EVC_Core.Mode = EVC_Modes.M_SB,
                "pending EoM: the desk closed, SB (End of Mission)");
      end if;
      for I in 1 .. 8 loop
         Sample (0);
         EVC_Core.Tick (15_000);
         Take;
         Opened := Opened or else R.Info (1).State = R.Connecting
           or else R.Info (2).State /= R.Idle;
      end loop;
      if By_Level then
         Check (not Opened and then R.Info (1).State = R.Idle
                and then R.Info (2).State = R.Idle,
                "pending level 1: after the termination no session set up "
                & "again out of level 2 (3.5.3.8 d), h))");
      else
         Check (not Opened and then R.Info (1).State = R.Idle
                and then R.Info (2).State = R.Idle,
                "pending EoM: after the termination no session set up "
                & "again in SB after the End of Mission (5.5.4.1.2, "
                & "3.5.3.8 b))");
      end if;
   end Session_Pending_End;

   procedure Scenario_Session_Pending_EoM is
   begin
      Session_Pending_End (By_Level => False);
      Session_Pending_End (By_Level => True);
   end Scenario_Session_Pending_EoM;

   --  A packet 41 ordering level M now, in the nominal direction
   function Level_Now (M : ETCS_Variables.M_LEVELTR_T) return TP41.Packet_T
   is
      P41 : TP41.Packet_T;
   begin
      P41.Q_DIR := 1;
      P41.Q_SCALE := 1;
      P41.D_LEVELTR := ETCS_Variables.D_LEVELTR_Now_The_Level_Transition;
      P41.M_LEVELTR := M;
      return P41;
   end Level_Now;

   --  The three conditions of 3.5.3.8 met while 156 of the session of
   --  3.5.3.7.4.1 is repeated
   type Pending_Cond_T is (Desk_In_SoM, Order_From_Group, L2_Passed);

   --  The session with RBC 300 terminated by 3.5.3.7.4.1, then Cond met
   --  while message 156 is repeated: Desk_In_SoM, the desk closed during
   --  a level 2 start of mission (3.5.3.8 a)); Order_From_Group, a
   --  balise group ordering the termination of the session with RBC 300
   --  (c)); L2_Passed, the termination begun in level 1 (the session
   --  ordered ahead of level 2), then level 2 and level 1 again (d))
   procedure Session_Pending_Cond (Cond : Pending_Cond_T) is
      Opened : Boolean := False;
   begin
      if Cond = Desk_In_SoM then
         SoM_To_S3;
      else
         Start_X;
         Order_Group (10, 100, Q_RBC => 1, NID_RBC => 300);
         if Cond = Order_From_Group then
            Order_Group (20, 160, Q_RBC => 0, NID_RBC => 300);
            EVC_Core.Set_Mode_For_Test (EVC_Modes.M_FS, EVC_Modes.L2);
         else
            Add_Group (Group (20, 160));
            Carry (Track_N, 0, Level_Now (ETCS_Variables.M_LEVELTR_Level_2));
            Add_Group (Group (30, 180));
            Carry (Track_N, 0, Level_Now (ETCS_Variables.M_LEVELTR_Level_1));
            EVC_Core.Set_Mode_For_Test (EVC_Modes.M_FS, EVC_Modes.L1);
         end if;
         Run_X (15_000);
      end if;
      Give_Radio_Event (1, Connection_Set_Up);
      Stand;
      Give_Radio_Message (1, Msg (MCat.Track_M32, Now_T, 0, 7, 48));
      Stand;
      Check (R.Info (1).State = R.Established,
             "pending " & Cond'Image & ": established, 159 sent "
             & "(3.5.3.7 d)");
      for I in 1 .. 2 loop
         Sample (0);
         EVC_Core.Tick (15_000);
         Take;
      end loop;
      Check (R.Info (1).State = R.Terminating,
             "pending " & Cond'Image & ": 159 repeated and still "
             & "unacknowledged: the session terminated (3.5.3.7.4.1)");
      case Cond is
         when Desk_In_SoM =>
            Input (TIU, (Byte (TIU_Signal_T'Pos (Cab_A_Active) + 1), 0));
            Stand;
            Check (EVC_Core.Mode = EVC_Modes.M_SB
                   and then R.Info (1).State = R.Terminating,
                   "pending desk: the desk closed during the start of "
                   & "mission, 156 still repeated (3.5.5.3.1)");
         when Order_From_Group =>
            Run_X (17_000);
            Check (R.Info (1).State = R.Terminating,
                   "pending order: the group's order to terminate the "
                   & "session with RBC 300 passed, 156 still repeated "
                   & "(3.5.5.3.1)");
         when L2_Passed =>
            Run_X (17_000);
            Check (EVC_Modes."=" (EVC_Core.Level, EVC_Modes.L2)
                   and then R.Info (1).State = R.Terminating,
                   "pending L2 passed: level 2 taken during the "
                   & "termination begun in level 1");
            Run_X (19_000);
            Check (EVC_Modes."=" (EVC_Core.Level, EVC_Modes.L1)
                   and then R.Info (1).State = R.Terminating,
                   "pending L2 passed: level 1 again, 156 still repeated "
                   & "(3.5.5.3.1)");
      end case;
      for I in 1 .. 8 loop
         Sample (0);
         EVC_Core.Tick (15_000);
         Take;
         Opened := Opened or else R.Info (1).State = R.Connecting
           or else (R.Sessions > 1 and then R.Info (2).State /= R.Idle);
      end loop;
      Check (not Opened and then R.Info (1).State = R.Idle,
             "pending " & Cond'Image & ": after the termination no "
             & "session set up again (3.5.3.8 "
             & (case Cond is
                   when Desk_In_SoM      => "a)",
                   when Order_From_Group => "c)",
                   when L2_Passed        => "d)")
             & ", 3.5.3.7.4.1)");
      EVC_Config.Set_Radio_For_Test (EVC_Config.Default_Radio);
   end Session_Pending_Cond;

   procedure Scenario_Session_Pending_Conditions is
   begin
      for Cond in Pending_Cond_T loop
         Session_Pending_Cond (Cond);
      end loop;
   end Scenario_Session_Pending_Conditions;

   --  FS level 2, the session with RBC 300 ordered at 100 m and
   --  established at 150 m, an immediate order to level 1 at 160 m: the
   --  session terminated by 3.5.3.7.4.1 in level 1 with the border
   --  behind the front, then the train run until its min safe rear end
   --  has passed the border while 156 is repeated
   procedure Scenario_Session_Pending_Border is
      package LS renames EVC_Level_Sessions;
      use type LS.Exit_Phase_T;
      Opened : Boolean := False;
   begin
      Start_X;
      Order_Group (10, 100, Q_RBC => 1, NID_RBC => 300);
      Add_Group (Group (20, 160));
      Carry (Track_N, 0, Level_Now (ETCS_Variables.M_LEVELTR_Level_1));
      EVC_Core.Set_Mode_For_Test (EVC_Modes.M_FS, EVC_Modes.L2);
      Run_X (15_000);
      Give_Radio_Event (1, Connection_Set_Up);
      Stand;
      Give_Radio_Message (1, Msg (MCat.Track_M32, Now_T, 0, 7, 48));
      Stand;
      Run_X (17_000);
      Check (EVC_Modes."=" (EVC_Core.Level, EVC_Modes.L1)
             and then LS.Exit_Phase = LS.Border_Ahead
             and then R.Info (1).State = R.Established,
             "pending border: the order to level 1 executed, the min safe "
             & "rear end not past the border, 159 unacknowledged");
      for I in 1 .. 2 loop
         Sample (0);
         EVC_Core.Tick (15_000);
         Take;
      end loop;
      Check (R.Info (1).State = R.Terminating
             and then LS.Exit_Phase = LS.Border_Ahead,
             "pending border: 159 repeated and still unacknowledged: the "
             & "session terminated (3.5.3.7.4.1) before the rear end "
             & "passed the border");
      Run_X (60_000);
      Check (LS.Exit_Phase /= LS.Border_Ahead
             and then R.Info (1).State = R.Terminating,
             "pending border: the min safe rear end past the border out "
             & "of level 2, 156 still repeated (3.5.5.3.1)");
      for I in 1 .. 8 loop
         Sample (0);
         EVC_Core.Tick (15_000);
         Take;
         Opened := Opened or else R.Info (1).State = R.Connecting
           or else (R.Sessions > 1 and then R.Info (2).State /= R.Idle);
      end loop;
      Check (not Opened and then R.Info (1).State = R.Idle,
             "pending border: after the termination no session set up "
             & "again (3.5.3.8 d), 3.5.3.7.4.1)");
   end Scenario_Session_Pending_Border;

   --  FS level 1, the session with RBC 300 ordered at 100 m and
   --  established at 150 m, an announced radio hole from 300 m to 500 m:
   --  the session terminated by 3.5.3.7.4.1 before the hole, the engine
   --  front end at its start while 156 is repeated, the termination
   --  ended inside it
   procedure Scenario_Session_Pending_Hole is
      C      : T68.Packet_T;
      Opened : Boolean := False;
   begin
      Start_X;
      Order_Group (10, 100, Q_RBC => 1, NID_RBC => 300);
      Add_Group (Group (20, 200));
      C.Q_DIR := 2;
      C.Q_SCALE := 1;
      C.Q_TRACKINIT := 0;
      C.Has_D_TRACKCOND := True;
      C.D_TRACKCOND := 100;
      C.L_TRACKCOND := 200;
      C.M_TRACKCOND := 4;
      Carry (Track_N, 0, C);
      Run_X (15_000);
      Give_Radio_Event (1, Connection_Set_Up);
      Stand;
      Give_Radio_Message (1, Msg (MCat.Track_M32, Now_T, 0, 7, 48));
      Stand;
      for I in 1 .. 2 loop
         Sample (0);
         EVC_Core.Tick (15_000);
         Take;
      end loop;
      Check (R.Info (1).State = R.Terminating,
             "pending hole: 159 repeated and still unacknowledged: the "
             & "session terminated (3.5.3.7.4.1)");
      for I in 1 .. 30 loop
         Step_X (1000);
         exit when EVC_Track_Conditions.Engine_In_Radio_Hole;
      end loop;
      Check (EVC_Track_Conditions.Engine_In_Radio_Hole
             and then R.Info (1).State = R.Terminating,
             "pending hole: the engine front end at the start of the "
             & "announced radio hole, 156 still repeated (3.5.5.3.1)");
      for I in 1 .. 8 loop
         Sample (0);
         EVC_Core.Tick (15_000);
         Take;
         Opened := Opened or else R.Info (1).State = R.Connecting
           or else (R.Sessions > 1 and then R.Info (2).State /= R.Idle);
      end loop;
      Check (EVC_Track_Conditions.Engine_In_Radio_Hole
             and then not Opened and then R.Info (1).State = R.Idle,
             "pending hole: after the termination inside the radio hole "
             & "no session set up again (3.5.3.8 g), 3.5.4.4, "
             & "3.5.3.7.4.1)");
   end Scenario_Session_Pending_Hole;

   --  Level 1: the session with RBC 300 ordered at 50 m and established;
   --  the session with the RIU 1616 ordered by the packet 133 at 100 m,
   --  its session established report unacknowledged after the
   --  repetition; Leave: level 2 ordered now at 200 m, passed while
   --  message 156 to the RIU is repeated. Order_Before, Tie: an order to
   --  establish a session with RBC 400 at 150 m, passed before (no
   --  session free: it waits), then RBC 300's 156 acknowledged first
   --  (Order_Before) or the RIU's (Tie: one session free, both waiting);
   --  Order_After: that order passed once the RIU's session is
   --  terminating, RBC 300's 156 acknowledged first; RIU_Ended: the
   --  order of a packet 133 with Q_RIU 0 for the RIU at 150 m, passed
   --  while 156 to the RIU is repeated; RBC_Ended: an order to terminate
   --  the session with RBC 500 (none in session) at 150 m, passed then;
   --  Lost: the RIU's session acknowledged, then its safe radio
   --  connection lost and not set up again within the defined time;
   --  Lost_Order: the same, the order to establish a session with RBC
   --  400 at 150 m passed before that time is over (no session free)
   type RIU_Pending_T is (Plain, Level_Left, Order_Before, Tie, Order_After,
                          RIU_Ended, RBC_Ended, Lost, Lost_Order);

   procedure Session_RIU_Pending (V : RIU_Pending_T) is
      Leave : constant Boolean := V = Level_Left;
      Order : constant Boolean :=
        V in Order_Before | Tie | Order_After | Lost_Order;
      Name : constant String :=
        (case V is
            when Plain        => "RIU pending: ",
            when Level_Left   => "RIU pending level: ",
            when Order_Before => "RIU slot, order before: ",
            when Tie          => "RIU slot, tie: ",
            when Order_After  => "RIU slot, order after: ",
            when RIU_Ended    => "RIU pending, RIU's order to terminate: ",
            when RBC_Ended    => "RIU pending, RBC's order to terminate: ",
            when Lost         => "RIU lost: ",
            when Lost_Order   => "RIU lost, order waiting: ");
      --  the clauses that set the RIU's session up again
      Again : constant String :=
        (if V in Lost | Lost_Order then "3.5.4.3.1, 3.5.3.4 f)"
         else "3.5.3.7.4.1");
      Again_RIU : Boolean := False;
      As_RBC    : Boolean := False;
      RBC_Kept  : Boolean := True;

      function RBC_300_Up return Boolean is
        (R.Info (1).State = R.Established
         and then ETCS_Catalogue."=" (R.Info (1).Peer, ETCS_Catalogue.RBC)
         and then Natural (R.Info (1).RBC.NID_RBC) = 300);
      function RBC_400_Connecting (S : R.Session_T) return Boolean is
        (R.Info (S).State = R.Connecting
         and then ETCS_Catalogue."=" (R.Info (S).Peer, ETCS_Catalogue.RBC)
         and then Natural (R.Info (S).RBC.NID_RBC) = 400);

      --  The order to establish a session with RBC 400 passed: RBC
      --  300's session terminated, no session free for RBC 400's
      procedure Pass_Order is
      begin
         Run_X (16_000);
         Check (R.Info (1).State = R.Terminating
                and then not RBC_400_Connecting (1)
                and then not RBC_400_Connecting (2),
                Name & "the order to establish a session with RBC 400 "
                & "terminates RBC 300's (3.5.3.5.2), no session free for "
                & "the new one (3.5.2.4: two)");
      end Pass_Order;

      --  The RIU's session acknowledged, its safe radio connection lost,
      --  then kept for the defined time and terminated (Lost_Order: the
      --  order to establish a session with RBC 400 passed before its end)
      procedure Lose_RIU is
      begin
         Give_Radio_Message (2, Msg (MCat.Track_M38, Now_T));
         Stand;
         Give_Radio_Event (2, Connection_Lost);
         Stand;
         for I in 1 .. 19 loop
            Sample (0);
            EVC_Core.Tick (15_000);
            Take;
         end loop;
         Check (R.Info (2).State = R.Connection_Lost and then RBC_300_Up,
                Name & "the session with the RIU still considered "
                & "established for the defined time (3.5.4.1, A.3.1)");
         if V = Lost_Order then
            Pass_Order;
         end if;
         for I in 1 .. 2 loop
            Sample (0);
            EVC_Core.Tick (15_000);
            Take;
         end loop;
         Check (R.Info (2).State /= R.Connection_Lost
                and then R.Info (2).State /= R.Established,
                Name & "the connection not set up again after the defined "
                & "time: the session with the RIU terminated (3.5.4.2.1)");
      end Lose_RIU;
   begin
      Start_X;
      Order_Group (5, 50, Q_RBC => 1, NID_RBC => 300);
      RIU_Group (10, 100, 1616);
      if Leave then
         Add_Group (Group (20, 200));
         Carry (Track_N, 0, Level_Now (ETCS_Variables.M_LEVELTR_Level_2));
      elsif Order then
         Order_Group (15, 150, Q_RBC => 1, NID_RBC => 400);
      elsif V = RIU_Ended then
         RIU_Group (15, 150, 1616, Q_RIU => 0);
      elsif V = RBC_Ended then
         Order_Group (15, 150, Q_RBC => 0, NID_RBC => 500);
      end if;
      Run_X (6_000);
      Give_Radio_Event (1, Connection_Set_Up);
      Stand;
      Give_Radio_Message (1, Msg (MCat.Track_M32, Now_T, 0, 7, 48));
      Stand;
      Give_Radio_Message (1, Msg (MCat.Track_M38, Now_T));
      Stand;
      Check (RBC_300_Up,
             Name & "the session with RBC 300 established in level 1 "
             & "(3.5.3.4 b))");
      Run_X (11_000);
      Check (RIU_Connecting (2, 1616),
             Name & "the session with the RIU 1616 set up beside it "
             & "(3.9.3.5 b))");
      Give_Radio_Event (2, Connection_Set_Up);
      Stand;
      Give_Radio_Message (2, Msg (MCat.Track_M32, Now_T, 0, 7, 48));
      Stand;
      Check (R.Info (2).State = R.Established,
             Name & "the session with the RIU established, 159 sent "
             & "(3.5.3.7 d))");
      if V in Lost | Lost_Order then
         Lose_RIU;
      else
         if V in Order_Before | Tie then
            Pass_Order;
         end if;
         for I in 1 .. 2 loop
            Sample (0);
            EVC_Core.Tick (15_000);
            Take;
         end loop;
         Check (R.Info (2).State = R.Terminating,
                Name & "159 repeated and still unacknowledged by the RIU "
                & "(3.5.3.7 e), 8.5.3: message 38 from an RIU too): its "
                & "session terminated (3.5.3.7.4.1)");
      end if;
      if V = Order_After then
         Pass_Order;
      elsif V = RIU_Ended then
         Run_X (16_000);
         Check (R.Info (2).State = R.Terminating and then RBC_300_Up,
                Name & "the order to terminate the session with the RIU "
                & "reached while 156 is repeated (3.9.3.16)");
      elsif V = RBC_Ended then
         Run_X (16_000);
         Check (R.Info (1).State = R.Terminating
                and then R.Info (2).State = R.Terminating,
                Name & "the order to terminate the session with an RBC "
                & "not in session ends RBC 300's (3.5.5.1 a)), not the "
                & "RIU's (3.9.3.16)");
      end if;
      if Order then
         --  the first session free: RBC 300's (Order_Before,
         --  Order_After) or the RIU's (Tie, Lost_Order: over by itself)
         if V /= Lost_Order then
            Give_Radio_Message ((if V = Tie then 2 else 1),
                                Msg (MCat.Track_M39, Now_T (1)));
            Stand;
         end if;
         Check (RBC_400_Connecting (if V in Tie | Lost_Order then 2 else 1),
                Name & "the session with RBC 400 set up in the first "
                & "session free (3.5.3.5.2, 3.5.3.4 b)), the RIU's "
                & "waiting kept beside it (3.5.3.7.4.1, 3.5.4.3.1, "
                & "3.5.2.4)");
         Check (not RIU_Connecting (1, 1616)
                and then not RIU_Connecting (2, 1616),
                Name & "the RIU's session not set up before RBC 400's "
                & "(decision of the user: the RBC's first)");
         Give_Radio_Message ((if V in Tie | Lost_Order then 1 else 2),
                             Msg (MCat.Track_M39, Now_T (2)));
         Stand;
         Check (RIU_Connecting ((if V in Tie | Lost_Order then 1 else 2),
                                1616)
                and then RBC_400_Connecting
                  (if V in Tie | Lost_Order then 2 else 1),
                Name & "the next session free: the RIU's set up again "
                & "with the RIU as its peer (" & Again & "), RBC 400's "
                & "kept");
         return;
      end if;
      Check (RBC_300_Up or else V = RBC_Ended,
             Name & "the session with RBC 300 kept at that termination "
             & "(" & Again & ": the RIU's session is the one ended)");
      if Leave then
         Run_X (21_000);
         Check (EVC_Modes."=" (EVC_Core.Level, EVC_Modes.L2)
                and then R.Info (2).State = R.Terminating,
                Name & "level 1 left while 156 is repeated (3.5.5.3.1)");
      end if;
      for I in 1 .. 8 loop
         Sample (0);
         EVC_Core.Tick (15_000);
         Take;
         Again_RIU := Again_RIU or else RIU_Connecting (1, 1616)
           or else RIU_Connecting (2, 1616);
         for S in R.Session_T loop
            As_RBC := As_RBC
              or else (R.Info (S).State /= R.Idle
                       and then ETCS_Catalogue."=" (R.Info (S).Peer,
                                                    ETCS_Catalogue.RBC)
                       and then Natural (R.Info (S).RBC.NID_RBC) = 1616);
         end loop;
         RBC_Kept := RBC_Kept and then RBC_300_Up;
      end loop;
      Check (not As_RBC,
             Name & "the RIU never called as an RBC of its identity "
             & "(3.9.3.5 b), " & Again & ")");
      Check (RBC_Kept or else V = RBC_Ended,
             Name & "the session with RBC 300 untouched (" & Again
             & ": the RIU's session is the one terminated)");
      if V = RIU_Ended then
         Check (not Again_RIU and then R.Info (2).State = R.Idle,
                Name & "after the termination no session with the RIU set "
                & "up again (3.5.3.8 c), 3.5.3.7.4.1)");
      elsif V = RBC_Ended then
         Check (Again_RIU,
                Name & "the session with the RIU set up again after its "
                & "termination, an RBC's order to terminate not its "
                & "(3.5.3.7.4.1, 3.9.3.16)");
      elsif Leave then
         Check (not Again_RIU and then R.Info (2).State = R.Idle,
                Name & "after the termination no session with the RIU set "
                & "up again (3.5.3.8 h), 3.5.3.7.4.1)");
      else
         Check (Again_RIU,
                Name & "after the termination the session set up again "
                & "with the RIU 1616 as its peer (" & Again & ")");
      end if;
   end Session_RIU_Pending;

   procedure Scenario_Session_RIU_Pending is
   begin
      Session_RIU_Pending (Plain);
   end Scenario_Session_RIU_Pending;

   procedure Scenario_Session_RIU_Pending_Level is
   begin
      Session_RIU_Pending (Level_Left);
   end Scenario_Session_RIU_Pending_Level;

   procedure Scenario_Session_RIU_Slot is
   begin
      Session_RIU_Pending (Order_Before);
      Session_RIU_Pending (Order_After);
   end Scenario_Session_RIU_Slot;

   procedure Scenario_Session_RIU_Slot_Tie is
   begin
      Session_RIU_Pending (Tie);
   end Scenario_Session_RIU_Slot_Tie;

   procedure Scenario_Session_RIU_Pending_Ended is
   begin
      Session_RIU_Pending (RIU_Ended);
      Session_RIU_Pending (RBC_Ended);
   end Scenario_Session_RIU_Pending_Ended;

   procedure Scenario_Session_RIU_Lost is
   begin
      Session_RIU_Pending (Lost);
      Session_RIU_Pending (Lost_Order);
   end Scenario_Session_RIU_Lost;

   procedure Scenario_Session_RIU_143_Before_133 is
      --  the entries 153 (Q_INFILL 0) on the sessions 1 and 2
      N : array (1 .. 2) of Natural := (others => 0);
      procedure Count is
         M  : ETCS_Message.Message_T;
         St : ETCS_Message.Status_T;
      begin
         for O in 1 .. Radio_Outputs loop
            for S in 1 .. 2 loop
               if Is_Message (O, 153, S) then
                  Decode_Radio_Message (O, M, St, 48, To_RIU => True);
                  if St = ETCS_Message.Accepted
                    and then ETCS_Message.Value (M, ETCS_Variables.Q_INFILL)
                             = 0
                  then
                     N (S) := N (S) + 1;
                  end if;
               end if;
            end loop;
         end loop;
      end Count;
      procedure Drive (From_M, To_M : Integer_64) is
      begin
         for D in From_M .. To_M loop
            Run_X (D * 100, 100);
            Count;
         end loop;
      end Drive;
      procedure Up (S : Positive) is
      begin
         Give_Radio_Event (S, Connection_Set_Up);
         Stand;
         Count;
         Give_Radio_Message (S, Msg (MCat.Track_M32, Now_T, 0, 7, 48));
         Stand;
         Count;
         Give_Radio_Message (S, Msg (MCat.Track_M38, Now_T));
         Stand;
         Count;
      end Up;
      --  a message 24 of the RIU 1601 on session 1 (LRBG the group 11)
      --  with a packet 143 naming the RIU 1602
      procedure Order_143 is
         P  : ETCS_Track_Packets.P143.Packet_T;
         W  : Writer_T;
         V  : ETCS_Message.Value_Array := (others => 0);
         OK : Boolean;
      begin
         V (3) := Now_T;
         V (5) := 123;
         V (6) := 11;
         Start_Message (W, MCat.Track_M24, V);
         P.Q_DIR := 2;
         P.Q_RIU := 1;
         P.NID_C := 5;
         P.NID_RIU := 1602;
         P.NID_RADIO := 16#0088#;
         ETCS_Track_Packets.P143.Encode (P, W, OK);
         Check (OK, "RIU 143 before 133: packet 143 encoded");
         Give_Radio_Message (1, Message_Bytes (W));
         Stand;
         Count;
      end Order_143;
   begin
      --  1601's order at 300 m (its area to the group 30 at 1700 m);
      --  the group 11 at 400 m orders a session with 1602 at 900 m
      Start_X;
      Add_Group (Group (5, 50));
      Carry (Track_N, 0, SSP ((1 => (0, 100, False))));
      Carry (Track_N, 0, Grad ((1 => (0, 0))));
      Carry (Track_N, 1, MA_Of ((1800, 400)));
      RIU_Group (10, 100, 1601, D_M => 200, NMBG => 30);
      RIU_Group (11, 400, 1602, D_M => 500, NMBG => 31);
      Add_Group (Group (30, 1700));
      Drive (51, 310);
      Check (RIU_Connecting (1, 1601),
             "RIU 143 before 133: the session with 1601 set up at its "
             & "location (3.9.3.5 b))");
      Up (1);
      Drive (311, 450);
      Order_143;
      Check (RIU_Connecting (2, 1602),
             "RIU 143 before 133: the session 2 set up with 1602 by the "
             & "packet 143 (3.9.3.6 a))");
      Up (2);
      Drive (451, 880);
      Check (N (2) = 0,
             "RIU 143 before 133: no entry 153 to 1602 before the location "
             & "of its packet 133 (3.9.3.10 a)); got" & N (2)'Image);
      Drive (881, 920);
      Check (N (2) = 1,
             "RIU 143 before 133: the entry 153 to 1602 once the location "
             & "of its packet 133 is passed (3.9.3.10 a)); got"
             & N (2)'Image);
      Check (R.Info (2).State = R.Established
             and then R.Info (2).RBC
                      = (NID_C => 5, NID_RBC => 1602),
             "RIU 143 before 133: at the location the session with 1602 "
             & "found ongoing, kept (3.9.3.5 b)), got "
             & R.Info (2).State'Image);
   end Scenario_Session_RIU_143_Before_133;

end EVC_Test_Sessions;
