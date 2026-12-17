with ETCS_Track_Packets.P140;
with ETCS_Track_Packets.P45;
--  ETCS on-board (EVC)
--  Phase E5, the authority by radio half (see the specification).

with ETCS_Message;
with ETCS_Message_Catalogue;
with ETCS_Track_Packets.P12;
with ETCS_Track_Packets.P15;
with ETCS_Track_Packets.P49;
with ETCS_Track_Packets.P57;
with ETCS_Track_Packets.P63;
with ETCS_Track_Packets.P68;
with ETCS_Track_Packets.P64;
with ETCS_Track_Packets.P65;
with ETCS_Track_Packets.P71;
with ETCS_Track_Packets.P90;
with ETCS_Train_Packets.P9;
with ETCS_Track_Packets.P5;
with ETCS_Bits;
with ETCS_Catalogue;
with ETCS_Variables;
with EVC_Core;
with EVC_Distances;
with EVC_DMI_Port;
with EVC_Ports;              use EVC_Ports;
with EVC_Modes;              use EVC_Modes;
with EVC_Levels;
with EVC_Linking;
with EVC_Procedures;
with EVC_Radio;
with EVC_Radio_Info;
with EVC_Radio_Acceptance;
with EVC_Radio_Authority;
with EVC_SDM;
with EVC_Stored_Information;
with EVC_Track_Description;
with EVC_Train_Data;
with EVC_Track_Conditions;
with EVC_Text_Messages;
with EVC_Position;
with ETCS_Track_Packets.P74;
with ETCS_Track_Packets.P79;
with ETCS_Track_Packets.P131;
with ETCS_Track_Packets.P136;
with ETCS_Track_Packets.P137;
with ETCS_Track_Packets.P80;
with ETCS_Track_Packets.P180;
with EVC_LS_Display;
with EVC_Movement_Authority;
with EVC_Sessions;
with EVC_System_Version;
with EVC_Test_Support;       use EVC_Test_Support;
with Sim_Telegrams;
with Interfaces;             use Interfaces;

package body EVC_Test_Authority is

   package MCat renames ETCS_Message_Catalogue;
   package SI renames EVC_Stored_Information;
   package T15 renames ETCS_Track_Packets.P15;
   package T57 renames ETCS_Track_Packets.P57;
   package T63 renames ETCS_Track_Packets.P63;
   package T49 renames ETCS_Track_Packets.P49;
   package T68 renames ETCS_Track_Packets.P68;
   package T71 renames ETCS_Track_Packets.P71;
   package T64 renames ETCS_Track_Packets.P64;
   package T65 renames ETCS_Track_Packets.P65;
   package RA renames EVC_Radio_Authority;
   use type MCat.Message_Kind_T;
   use type EVC_SDM.Status_T;
   use type SIn.Release_Speed_Kind_T;
   use type EVC_Distances.Cm_T;
   use type Byte_Array;

   ---------------------------------------------------------------------
   --  Helpers
   ---------------------------------------------------------------------

   --  The RBC acknowledges (message 8) the Train Data the session half
   --  sends (129, 3.18.3.4, repeated every 15 s): 4.8.3 [3] rejects the
   --  authorisations of the RBC before
   procedure Ack_Train_Data is
      M  : ETCS_Message.Message_T;
      St : ETCS_Message.Status_T;
      V  : ETCS_Message.Value_Array := (others => 0);
      use type ETCS_Message.Status_T;
   begin
      for C in 1 .. 160 loop
         Stand_X (100);
         for N in 1 .. Radio_Outputs loop
            Decode_Radio_Message (N, M, St);
            if St = ETCS_Message.Accepted
              and then M.Kind = MCat.Train_M129
            then
               V (3) := Unsigned_64 (EVC_Radio.T_Train_At
                                       (Unsigned_64 (EVC_Core.Time_Ms)));
               --  the second T_TRAIN is the seventh value (NID_LRBG is two)
               V (7) := M.Values (3);
               Give_Radio_Message (1, Message_Of (MCat.Track_M8, V));
               Stand_X (100);
               return;
            end if;
         end loop;
      end loop;
   end Ack_Train_Data;

   --  The session half's part, put through the writers of EVC_Radio: an
   --  established session 1 with the Supervising RBC (3.5.3.7 d, 3.15.1),
   --  the Train Data acknowledged
   procedure Establish is
   begin
      EVC_Radio.Set_Peer (1, (NID_C => 123, NID_RBC => 1), 0);
      EVC_Radio.Set_State (1, EVC_Radio.Established);
      EVC_Radio.Set_Version (1, 48);
      EVC_Radio.Set_Roles (1, EVC_Radio.No_Session);
      Ack_Train_Data;
   end Establish;

   --  The on-board's T_TRAIN Ago_Ms before now (a time stamp, 3.16.3.1)
   function Stamp (Ago_Ms : Natural := 0) return ETCS_Variables.T_TRAIN_T is
     (EVC_Radio.T_Train_At
        (Unsigned_64 (EVC_Core.Time_Ms) - Unsigned_64 (Ago_Ms)));

   --  Packet 15 with the variables of a packet 12 (7.4.2.4, 7.4.2.5)
   function To_P15 (X : T12.Packet_T) return T15.Packet_T is
      Y : T15.Packet_T;
   begin
      Y.Q_DIR := X.Q_DIR;
      Y.Q_SCALE := X.Q_SCALE;
      Y.V_EMA := X.V_EMA;
      Y.T_EMA := X.T_EMA;
      Y.N_ITER := X.N_ITER;
      for I in Y.L_SECTION_List'Range loop
         Y.L_SECTION_List (I) :=
           (L_SECTION             => X.L_SECTION_List (I).L_SECTION,
            Q_SECTIONTIMER        => X.L_SECTION_List (I).Q_SECTIONTIMER,
            Has_T_SECTIONTIMER    =>
              X.L_SECTION_List (I).Has_T_SECTIONTIMER,
            T_SECTIONTIMER        => X.L_SECTION_List (I).T_SECTIONTIMER,
            D_SECTIONTIMERSTOPLOC =>
              X.L_SECTION_List (I).D_SECTIONTIMERSTOPLOC);
      end loop;
      Y.L_ENDSECTION := X.L_ENDSECTION;
      Y.Q_SECTIONTIMER := X.Q_SECTIONTIMER;
      Y.Has_T_SECTIONTIMER := X.Has_T_SECTIONTIMER;
      Y.T_SECTIONTIMER := X.T_SECTIONTIMER;
      Y.D_SECTIONTIMERSTOPLOC := X.D_SECTIONTIMERSTOPLOC;
      Y.Q_ENDTIMER := X.Q_ENDTIMER;
      Y.Has_T_ENDTIMER := X.Has_T_ENDTIMER;
      Y.T_ENDTIMER := X.T_ENDTIMER;
      Y.D_ENDTIMERSTARTLOC := X.D_ENDTIMERSTARTLOC;
      Y.Q_DANGERPOINT := X.Q_DANGERPOINT;
      Y.Has_D_DP := X.Has_D_DP;
      Y.D_DP := X.D_DP;
      Y.V_RELEASEDP := X.V_RELEASEDP;
      Y.Q_OVERLAP := X.Q_OVERLAP;
      Y.Has_D_STARTOL := X.Has_D_STARTOL;
      Y.D_STARTOL := X.D_STARTOL;
      Y.T_OL := X.T_OL;
      Y.D_OL := X.D_OL;
      Y.V_RELEASEOL := X.V_RELEASEOL;
      return Y;
   end To_P15;

   --  Message 3 (or 33, shifted by Shift_M metres) referring to the
   --  group NID_BG of country 123, with the MA X, an SSP and a gradient
   --  (Kind 9: the MA alone), the three packets valid for Q_DIR
   function MA_Message (NID_BG  : Natural;
                        X       : T12.Packet_T;
                        T_Train : ETCS_Variables.T_TRAIN_T;
                        Shift_M : Integer := 0;
                        Kind    : MCat.Known_Message_T := MCat.Track_M3;
                        With_57 : Boolean := False;
                        P57     : T57.Packet_T := (others => <>);
                        Q_DIR   : ETCS_Variables.Q_DIR_T := 1;
                        Profiles_To : Natural := 0;
                        TRN     : Unsigned_64 := 0;
                        Link_Id : Natural := 0;
                        Link_D  : Natural := 0)
     return Byte_Array
   is
      W  : Writer_T;
      V  : ETCS_Message.Value_Array := (others => 0);
      OK : Boolean;
      S  : T27.Packet_T := SSP ((1 => (0, 100, False)));
      G  : T21.Packet_T := Grad ((1 => (0, 0)));
      A  : T15.Packet_T := To_P15 (X);
   begin
      S.Q_DIR := Q_DIR;
      G.Q_DIR := Q_DIR;
      A.Q_DIR := Q_DIR;
      V (3) := Unsigned_64 (T_Train);
      V (5) := 123;
      V (6) := Unsigned_64 (NID_BG);
      if Kind = MCat.Track_M33 then
         V (7) := 1;
         V (8) := ETCS_Variables.Code (ETCS_Variables.D_REF_T (Shift_M));
      end if;
      Start_Message (W, Kind, V);
      T15.Encode (A, W, OK);
      Check (OK, "authority: packet 15 encoded");
      if Profiles_To > 0 then
         --  B210: the SSP and gradients of the message end at
         --  Profiles_To (m) from the LRBG
         G := Grad ((1 => (0, 0), 2 => (Profiles_To, End_Mark)));
         S := SSP ((1 => (0, 100, False), 2 => (Profiles_To, End_Mark, False)));
         G.Q_DIR := Q_DIR;
         S.Q_DIR := Q_DIR;
      end if;
      if Kind /= MCat.Track_M9 then
         T21.Encode (G, W, OK);
         Check (OK, "authority: packet 21 encoded");
         T27.Encode (S, W, OK);
         Check (OK, "authority: packet 27 encoded");
      end if;
      if With_57 then
         T57.Encode (P57, W, OK);
         Check (OK, "authority: packet 57 encoded");
      end if;
      if TRN /= 0 then
         ETCS_Track_Packets.P140.Encode
           ((NID_PACKET => 140, Q_DIR => 2, L_PACKET => 0,
             NID_OPERATIONAL => ETCS_Variables.NID_OPERATIONAL_T (TRN)),
            W, OK);
         Check (OK, "authority: packet 140 encoded");
      end if;
      if Link_Id /= 0 then
         declare
            P : ETCS_Track_Packets.P5.Packet_T;
         begin
            P.Q_DIR := Q_DIR;
            P.Q_SCALE := 1;
            P.D_LINK := ETCS_Variables.D_LINK_T (Link_D);
            P.NID_BG := ETCS_Variables.NID_BG_T (Link_Id);
            P.Q_LINKORIENTATION := 1;
            P.Q_LINKREACTION := 2;
            P.Q_LOCACC := 10;
            ETCS_Track_Packets.P5.Encode (P, W, OK);
            Check (OK, "authority: packet 5 encoded");
         end;
      end if;
      return Message_Bytes (W);
   end MA_Message;

   --  A level 2 start: the track of EVC_Test_Support, level 2 and FS by
   --  the test entry of the core, a group 10 at 100 m (the LRBG once
   --  passed), the session established
   procedure Start_L2 is
   begin
      Start_X;
      EVC_Core.Set_Mode_For_Test (Legacy_Mode, L2);
      Add_Group (Group (10, 100));
      Establish;
   end Start_L2;

   procedure Establish_Session renames Establish;

   function Radio_MA (NID_BG  : Natural;
                      Lengths : EVC_Test_Support.Nat_List)
     return EVC_Bytes.Byte_Array is
     (MA_Message (NID_BG, MA_Of (Lengths), Stamp));

   function Radio_MA_TRN (NID_BG  : Natural;
                          Lengths : EVC_Test_Support.Nat_List;
                          TRN     : Unsigned_64)
     return EVC_Bytes.Byte_Array is
     (MA_Message (NID_BG, MA_Of (Lengths), Stamp, TRN => TRN));

   function Radio_MA_Linked (NID_BG  : Natural;
                             Lengths : EVC_Test_Support.Nat_List;
                             Id, D_Link : Natural;
                             Ago_Ms  : Natural := 0)
     return EVC_Bytes.Byte_Array is
     (MA_Message (NID_BG, MA_Of (Lengths), Stamp (Ago_Ms),
                  Link_Id => Id, Link_D => D_Link));

   ---------------------------------------------------------------------
   --  Scenarios
   ---------------------------------------------------------------------

   --  3.8 by radio: message 3 with the level 2 MA (packet 15), its SSP and
   --  gradient, referred to the LRBG it names (3.6.2.2.2 c), supervised to
   --  its EOA like the same MA given in level 1 by packet 12 with the same
   --  SSP and gradient from the same group (the supervision results
   --  agree); [31] holds in level 2 with the MA on-board. An MA referring
   --  to a group the on-board did not report is refused. The section
   --  timer of a radio MA starts at the time stamp of the message
   --  (3.8.4.2.1 a).
   procedure Scenario_Radio_MA is
      M        : constant T12.Packet_T := MA_Of ((300, 400), 600);
      EOA_1    : Integer_64;
      SvL_1    : Integer_64;
      R_1      : EVC_SDM.Result_T;
      R_2      : EVC_SDM.Result_T;
      Timed    : T12.Packet_T := MA_Of ((300, 400), 600);
   begin
      --  level 1, packet 12 from the group
      Start_X;
      Add_Group (Group (10, 100));
      Carry (1, 0, SSP ((1 => (0, 100, False))));
      Carry (1, 0, Grad ((1 => (0, 0))));
      Carry (1, 1, M);
      Run_X (11_000);
      Run_X (30_000);
      EOA_1 := Integer_64 (SI.Current.MA.EOA);
      SvL_1 := Integer_64 (SI.Current.MA.SvL);
      R_1 := EVC_Core.Supervision;
      Check (SI.Current.MA.Present and then EOA_1 = 80_000,
             "authority: level 1 reference, the MA of packet 12");

      --  level 2, message 3 once the group is passed
      Start_L2;
      Run_X (11_000);
      Check (not SI.Current.MA.Present
             and then not RA.MA_On_Board_Level_2,
             "authority: level 2, no MA yet, [31] does not hold");
      Give_Radio_Message (1, MA_Message (10, M, Stamp));
      Run_X (30_000);
      R_2 := EVC_Core.Supervision;
      Check (SI.Current.MA.Present
             and then Integer_64 (SI.Current.MA.EOA) = EOA_1
             and then Integer_64 (SI.Current.MA.SvL) = SvL_1
             and then RA.Radio_MAs_Accepted = 1,
             "authority: the MA of message 3 has the EOA and SvL of the "
             & "same MA by packet 12 (3.8.3, 3.6.2.2.2 c)");
      Check (R_2.V_Perm = R_1.V_Perm and then R_2.D_Target = R_1.D_Target
             and then R_2.Status = R_1.Status
             and then R_2.V_SBI = R_1.V_SBI,
             "authority: the supervision of the radio MA agrees with the "
             & "level 1 one (3.13)");
      Check (RA.MA_On_Board_Level_2,
             "authority: [31] MA, SSP and gradient on-board, level 2");
      Run_X (79_000, 500);
      Stand_X (2_000);
      Check (EVC_Core.Supervision.EOA_Passed = False
             and then Integer_64 (SI.Current.MA.EOA) = EOA_1,
             "authority: the train stops before the EOA of the radio MA");

      --  an LRBG the on-board does not know (3.6.2.2.2 c)
      Start_L2;
      Run_X (11_000);
      Give_Radio_Message (1, MA_Message (99, M, Stamp));
      Run_X (12_000);
      Check (not SI.Current.MA.Present and then RA.Radio_MAs_Accepted = 0,
             "authority: an MA referring to a group not reported is "
             & "refused (3.6.2.2.2 c)");

      --  3.8.4.2.1 a): the section timer from the time stamp, 5 s old
      Timed.Q_SECTIONTIMER := 1;
      Timed.Has_T_SECTIONTIMER := True;
      Timed.T_SECTIONTIMER := 20;
      Timed.D_SECTIONTIMERSTOPLOC := 50;
      Start_L2;
      Run_X (11_000);
      Stand_X (6_000);
      Give_Radio_Message (1, MA_Message (10, Timed, Stamp (5_000)));
      Stand_X (14_000);
      Check (SI.Current.MA.Present and then SI.Current.MA.EOA = 80_000,
             "authority: the section timer of the radio MA running");
      Stand_X (1_500);
      Check (SI.Current.MA.EOA = 40_000
             and then SI.Current.MA.Release_Speed.Kind = SIn.Fixed,
             "authority: the section timer started at the time stamp of "
             & "the message, expired 5 s before 20 s after its reception "
             & "(3.8.4.2.1 a)");
   end Scenario_Radio_MA;

   --  Message 33: the location reference shifted by D_REF from the LRBG
   --  along its nominal direction (7.5.1.17, 3.6.4.2.3)
   procedure Scenario_Radio_MA_Shifted is
      M : constant T12.Packet_T := MA_Of ((300, 400), 600);
   begin
      Start_L2;
      Run_X (11_000);
      Give_Radio_Message
        (1, MA_Message (10, M, Stamp, 5, MCat.Track_M33));
      Run_X (12_000);
      Check (SI.Current.MA.Present and then SI.Current.MA.EOA = 80_500,
             "authority: message 33, the MA 5 m further (D_REF; its SSP and "
             & "gradient from the shifted reference cover the train, 3.7.2.3)");
      Give_Radio_Message
        (1, MA_Message (10, M, Stamp, -20, MCat.Track_M33));
      Run_X (13_000);
      Check (SI.Current.MA.Present and then SI.Current.MA.EOA = 78_000
             and then RA.Radio_MAs_Accepted = 2,
             "authority: message 33 with a negative D_REF, the MA "
             & "replaced and shortened (3.8.5.1, 3.8.5.1.3)");
   end Scenario_Radio_MA_Shifted;

   --  3.6.3.1.1 a), 3.6.3.1.3: the direction of radio data refers to the
   --  LRBG orientation, and only data valid for the train orientation is
   --  taken: message 33 whose packets are valid for the reverse
   --  direction of the LRBG (the train runs in its nominal direction)
   --  gives no MA; valid for both directions it does. SUBSET-076
   --  3040200_03 (S0ebd65fd): after a change of cab the train is reverse
   --  to its LRBG and the RBC's message 33 is for the nominal direction
   procedure Scenario_Radio_MA_Direction is
      M : constant T12.Packet_T := MA_Of ((300, 400), 600);
   begin
      Start_L2;
      Run_X (11_000);
      Give_Radio_Message
        (1, MA_Message (10, M, Stamp, 5, MCat.Track_M33, Q_DIR => 0));
      Run_X (12_000);
      Check (not SI.Current.MA.Present and then RA.Radio_MAs_Accepted = 0,
             "authority: message 33 for the reverse direction of the LRBG, "
             & "the train nominal: no MA (3.6.3.1.3)");
      Give_Radio_Message
        (1, MA_Message (10, M, Stamp, 5, MCat.Track_M33, Q_DIR => 2));
      Run_X (13_000);
      Check (SI.Current.MA.Present and then SI.Current.MA.EOA = 80_500,
             "authority: message 33 for both directions of the LRBG, the "
             & "MA taken (3.6.3.1.2 a), 3.6.3.1.3)");
   end Scenario_Radio_MA_Direction;

   --  The NID_MESSAGE of the first train to track message among the RTM
   --  outputs of the last Take whose NID_MESSAGE is 137 or 138, with its
   --  T_TRAIN_2 (the request's time stamp); 0 when there is none
   procedure Shortening_Answer (NID : out Natural; Stamp : out Unsigned_64)
   is
      M : ETCS_Message.Message_T;
      S : ETCS_Message.Status_T;
      use type ETCS_Message.Status_T;
   begin
      NID := 0;
      Stamp := 0;
      for N in 1 .. Radio_Outputs loop
         Decode_Radio_Message (N, M, S);
         if S = ETCS_Message.Accepted
           and then M.Kind in MCat.Train_M137 | MCat.Train_M138
         then
            NID := (if M.Kind = MCat.Train_M137 then 137 else 138);
            Stamp := M.Values (5);
            return;
         end if;
      end loop;
   end Shortening_Answer;

   --  Stand until the on-board sends an MA request (at most Max_Ms);
   --  True when one was sent: the last Take holds it
   function Wait_Request (Max_Ms : Natural) return Boolean is
      N : constant Natural := RA.MA_Requests_Sent;
   begin
      for I in 1 .. Max_Ms / 100 loop
         Stand_X (100);
         if RA.MA_Requests_Sent > N then
            return True;
         end if;
      end loop;
      return False;
   end Wait_Request;

   --  Q_MARQSTREASON of the message 132 among the RTM outputs of the
   --  last Take, -1 when there is none
   function Request_Reason return Integer is
      M : ETCS_Message.Message_T;
      S : ETCS_Message.Status_T;
      use type ETCS_Message.Status_T;
   begin
      for N in 1 .. Radio_Outputs loop
         Decode_Radio_Message (N, M, S);
         if S = ETCS_Message.Accepted and then M.Kind = MCat.Train_M132
         then
            return Integer (ETCS_Message.Value
                              (M, ETCS_Variables.Q_MARQSTREASON));
         end if;
      end loop;
      return -1;
   end Request_Reason;

   --  3.16.3.4.5 b): T_NVCONTACT passes while the train runs, its reaction
   --  the service brake (M_NVCONTACT 1, 3.16.3.4.2 b); no new message
   --  until standstill: the MA withdrawn to the train (A.3.4.1.2 i, [11]),
   --  and the deletion of A.3.4 is a reason for an MA request (3.8.2.5.1,
   --  reason 8, Q_MARQSTREASON 7.5.1.106)
   procedure Scenario_Contact_Shortening is
      NV : Sim_Telegrams.T3.Packet_T := Sim_Telegrams.National_Values (123);
      P57 : T57.Packet_T;
   begin
      NV.T_NVCONTACT := 10;   -- s
      NV.M_NVCONTACT := 1;    -- the service brake
      P57.Q_DIR := 1;
      P57.T_MAR := 255;
      P57.T_TIMEOUTRQST := 1023;
      P57.T_CYCRQST := 4;
      Start_L2;
      Carry (Track_N, 1, NV);
      Run_X (11_000);
      Give_Radio_Message
        (1, MA_Message (10, MA_Of ((300, 400), 600), Stamp,
                        With_57 => True, P57 => P57));
      Stand_X (200);
      Check (EVC_Movement_Authority.MA.Present
             and then not EVC_Movement_Authority.MA.Withdrawn
             and then not EVC_Sessions.Service_Brake,
             "contact: an MA by radio, the connection supervised");
      --  14 s at 10 m/s without a message
      Run_X (25_000, Step_Cm => 100);
      Check (EVC_Sessions.Service_Brake
             and then not EVC_Movement_Authority.MA.Withdrawn,
             "contact: T_NVCONTACT passed while running, the service brake "
             & "(3.16.3.4.2 b), the MA kept until standstill");
      Check (Wait_Request (2_000) and then Request_Reason = 8
             and then EVC_Movement_Authority.MA.Withdrawn,
             "contact: at standstill without a new message the MA "
             & "shortened to the train (3.16.3.4.5 b, A.3.4.1.2 i) and "
             & "requested with reason 8 (3.8.2.5.1)");
   end Scenario_Contact_Shortening;

   --  3.8.2: the MA request (message 132 with its position report) by
   --  its triggers in level 2 with the session established: the driver's
   --  Start (3.8.2.3, reason 1), the time before a section timer expires
   --  with the parameters of packet 57 (3.8.2.2.1 b, reason 4), the
   --  repetition every T_CYCRQST while a reason holds (3.8.2.1.5), the
   --  track description deleted by the section time-out (3.8.2.5,
   --  reason 8, which resets the cycle, 3.8.2.1.6); nothing in level 1
   procedure Scenario_MA_Request is
      Timed : T12.Packet_T := MA_Of ((300, 400), 600);
      P57   : T57.Packet_T;
   begin
      --  Start, without parameters: the reason holds until an MA
      Start_L2;
      Input (DMI, (16#40#, 3, 0, 0, 0, 5, 0, 0));
      Check (Wait_Request (500) and then Request_Reason = 1
             and then RA.MA_Request_Reasons = 1,
             "MA request: 'Start' selected, message 132 with reason 1 "
             & "(3.8.2.3.1, 3.8.2.1.7)");
      Run_X (11_000);
      Give_Radio_Message (1, MA_Message (10, Timed, Stamp));
      Stand_X (200);
      Check (RA.MA_Request_Reasons = 0,
             "MA request: the reason 'Start' ends with the MA "
             & "(3.8.2.3.2 a)");

      --  a section timer of 30 s (not the End Section's), T_TIMEOUTRQST
      --  10 s, T_CYCRQST 4 s
      Timed.L_SECTION_List (1).Q_SECTIONTIMER := 1;
      Timed.L_SECTION_List (1).Has_T_SECTIONTIMER := True;
      Timed.L_SECTION_List (1).T_SECTIONTIMER := 30;
      Timed.L_SECTION_List (1).D_SECTIONTIMERSTOPLOC := 250;
      P57.Q_DIR := 1;
      P57.T_MAR := 255;
      P57.T_TIMEOUTRQST := 10;
      P57.T_CYCRQST := 4;
      Start_L2;
      Run_X (11_000);
      Give_Radio_Message
        (1, MA_Message (10, Timed, Stamp, With_57 => True, P57 => P57));
      Check (not Wait_Request (19_000),
             "MA request: none before the time before the section timer");
      Check (Wait_Request (1_500) and then Request_Reason = 4,
             "MA request: 10 s before the section time-out, reason 4 "
             & "(3.8.2.2.1 b, 3.8.2.2.2)");
      Check (not Wait_Request (3_500) and then Wait_Request (1_000)
             and then Request_Reason = 4,
             "MA request: repeated every T_CYCRQST (3.8.2.1.5)");
      Stand_X (4_500);
      Check (Wait_Request (2_500) and then Request_Reason = 8,
             "MA request: the section time-out deleted track description, "
             & "reason 8 at once (3.8.2.5.1, 3.8.2.1.6)");

      --  3.8.2.2.1 b): the End Section's own Section timer counts, the
      --  timer excluded there is the End Section timer (T_ENDTIMER)
      Timed := MA_Of ((300, 400), 600);
      Timed.Q_SECTIONTIMER := 1;
      Timed.Has_T_SECTIONTIMER := True;
      Timed.T_SECTIONTIMER := 30;
      Timed.D_SECTIONTIMERSTOPLOC := 250;
      Start_L2;
      Run_X (11_000);
      Give_Radio_Message
        (1, MA_Message (10, Timed, Stamp, With_57 => True, P57 => P57));
      Check (not Wait_Request (19_000),
             "MA request: none before the time before the End Section's "
             & "Section timer");
      Check (Wait_Request (1_500) and then Request_Reason = 4,
             "MA request: 10 s before the End Section's Section time-out, "
             & "reason 4 (3.8.2.2.1 b: not the End Section timer)");

      --  3.8.2.3.2 c): the reason "Start" ends when the desk is closed
      Start_L2;
      Input (DMI, (16#40#, 3, 0, 0, 0, 5, 0, 0));
      Check (Wait_Request (500) and then RA.MA_Request_Reasons = 1,
             "MA request: 'Start' selected again, reason 1");
      for C in TIU_Signal_T range Cab_A_Active .. Cab_B_Active loop
         Input (TIU, (Byte (TIU_Signal_T'Pos (C) + 1), 0));
      end loop;
      Stand_X (200);
      Check (RA.MA_Request_Reasons = 0
             and then not Wait_Request (5_000),
             "MA request: the reason 'Start' ends when the desk is closed, "
             & "no request after (3.8.2.3.2 c)");

      --  4.9.1.3: the parameters of packet 57 taken in level 2 (T_MAR
      --  20 s), deleted on entering level 1, not back in level 2
      P57.T_MAR := 20;
      Start_L2;
      Run_X (11_000);
      Give_Radio_Message
        (1, MA_Message (10, MA_Of ((300, 400), 600), Stamp,
                        With_57 => True, P57 => P57));
      Stand_X (200);
      Check (EVC_Radio_Info.MAR_Known
             and then EVC_Radio_Info.T_MAR_Ms = 20_000,
             "MA request: packet 57 taken in level 2, T_MAR 20 s "
             & "(3.8.2.1.2)");
      EVC_Core.Set_Mode_For_Test (Legacy_Mode, L1);
      Stand_X (200);
      Check (not EVC_Radio_Info.MAR_Known
             and then EVC_Radio_Info.T_MAR_Ms = 0,
             "MA request: the parameters deleted on entering level 1 "
             & "(4.9.1.3)");
      EVC_Core.Set_Mode_For_Test (Legacy_Mode, L2);
      Stand_X (200);
      Check (not EVC_Radio_Info.MAR_Known,
             "MA request: level 2 entered again, the parameters stay "
             & "deleted (4.9.1.3)");

      --  level 1: none
      Start_X;
      Establish;
      Input (DMI, (16#40#, 3, 0, 0, 0, 5, 0, 0));
      Check (not Wait_Request (500) and then RA.MA_Request_Reasons = 0,
             "MA request: only in level 2 (3.8.2.1.1)");
   end Scenario_MA_Request;

   --  3.8.2.2.3: once the train front passed the location of 3.8.2.2.1
   --  a) (T_MAR before the perturbation location, the EOA here), the
   --  reason "Time before reaching the perturbation location reached"
   --  (2) stays applicable, at standstill too, with its repetition
   --  every T_CYCRQST (3.8.2.1.5), until the criterion is not fulfilled
   --  anymore: a new MA that extends the EOA ends it
   procedure Scenario_MA_Request_Perturbation is
      P57 : T57.Packet_T;
      X   : Integer_64 := 11_000;
      Got : Boolean := False;
   begin
      P57.Q_DIR := 1;
      P57.T_MAR := 2;
      P57.T_TIMEOUTRQST :=
        ETCS_Variables.T_TIMEOUTRQST_No_MA_Request_Triggering;
      P57.T_CYCRQST := 3;
      Start_L2;
      Run_X (X);
      --  3.11.6.3.1: a V_MAIN of level 1 (100 km/h) kept over the
      --  transition to level 2 ends with the level 2 MA; else it caps
      --  the MRSP and moves the perturbation location of 3.13.11.6
      declare
         P12 : ETCS_Track_Packets.P12.Packet_T;
      begin
         P12.V_MAIN := 20;
         EVC_Movement_Authority.Take_V_Main (P12);
      end;
      Check (EVC_Movement_Authority.V_Main_Known,
             "MA request (perturbation): a V_MAIN of level 1 kept");
      Give_Radio_Message
        (1, MA_Message (10, MA_Of ((1 => 2500)), Stamp,
                        With_57 => True, P57 => P57));
      Stand_X (200);
      Check (not EVC_Movement_Authority.V_Main_Known,
             "MA request (perturbation): the level 2 MA accepted ends the "
             & "V_MAIN of level 1 (3.11.6.3.1)");
      Check (RA.MA_Request_Reasons = 0,
             "MA request (perturbation): none far from the EOA");
      while X < 240_000 and then not Got loop
         X := X + 1_000;
         Run_X (X, 200);
         Got := RA.MA_Request_Reasons / 2 mod 2 = 1;
      end loop;
      Check (Got and then Wait_Request (3_500)
             and then Request_Reason / 2 mod 2 = 1,
             "MA request (perturbation): the location T_MAR before the "
             & "EOA passed, reason 2 (3.8.2.2.1 a), 3.8.2.2.2)");
      Check (Wait_Request (3_500) and then Request_Reason / 2 mod 2 = 1
             and then RA.MA_Request_Reasons / 2 mod 2 = 1,
             "MA request (perturbation): the reason remains applicable "
             & "at standstill and is repeated (3.8.2.2.3, 3.8.2.1.5)");
      Give_Radio_Message
        (1, MA_Message (10, MA_Of ((1 => 8000)), Stamp,
                        With_57 => True, P57 => P57));
      Stand_X (200);
      Check (RA.MA_Request_Reasons = 0 and then not Wait_Request (3_500),
             "MA request (perturbation): a new MA moving the EOA away "
             & "ends the reason (3.8.2.2.3)");
   end Scenario_MA_Request_Perturbation;

   --  3.8.6: the co-operative shortening of the MA (message 9), at
   --  standstill at 200 m with an MA to 800 m. A proposed EOA behind the
   --  front end: the front end is in advance of its Indication limit,
   --  the request is rejected (138 with the request's time stamp, 8.6.6)
   --  and the MA stays (3.8.6.1 b). A proposed EOA at 400 m: granted (137,
   --  8.6.5), the proposed MA replaces the MA. In level 1: rejected
   --  (3.8.6, Level 2 only).
   procedure Scenario_Shortening is
      M     : constant T12.Packet_T := MA_Of ((300, 400), 600);
      NID   : Natural;
      T9    : ETCS_Variables.T_TRAIN_T;
      Got   : Unsigned_64;
   begin
      Start_L2;
      Run_X (11_000);
      Give_Radio_Message (1, MA_Message (10, M, Stamp));
      Run_X (20_000);
      Stand_X (2_000);
      Check (SI.Current.MA.Present and then SI.Current.MA.EOA = 80_000,
             "shortening: the MA to 800 m, the train standing at 200 m");

      T9 := Stamp;
      Give_Radio_Message
        (1, MA_Message (10, MA_Of ((20, 30)), T9, Kind => MCat.Track_M9));
      Stand_X (100);
      Shortening_Answer (NID, Got);
      Check (NID = 138 and then Got = Unsigned_64 (T9)
             and then RA.Shortenings_Rejected = 1
             and then RA.Shortenings_Granted = 0,
             "shortening: a proposed EOA (150 m) behind the front end, in "
             & "advance of its Indication limit: rejected, message 138 with "
             & "the request's time stamp (3.8.6.1 b, c; 8.6.6)");
      Stand_X (500);
      Check (SI.Current.MA.Present and then SI.Current.MA.EOA = 80_000,
             "shortening: rejected, the MA unchanged (3.8.6.1 b)");

      Stand_X (1_000);
      T9 := Stamp;
      Give_Radio_Message
        (1, MA_Message (10, MA_Of ((200, 100)), T9, Kind => MCat.Track_M9));
      Stand_X (100);
      Shortening_Answer (NID, Got);
      Check (NID = 137 and then Got = Unsigned_64 (T9)
             and then RA.Shortenings_Granted = 1,
             "shortening: a proposed EOA at 400 m, the front end in rear of "
             & "its Indication limit: granted, message 137 (3.8.6.1 b, c; "
             & "8.6.5)");
      Stand_X (200);
      Check (SI.Current.MA.Present and then SI.Current.MA.EOA = 40_000
             and then RA.Radio_MAs_Accepted = 2,
             "shortening: granted, the proposed MA is the MA (3.8.6.1 b)");

      --  level 1
      Start_X;
      Establish;
      Add_Group (Group (10, 100));
      Run_X (11_000);
      Give_Radio_Message
        (1, MA_Message (10, MA_Of ((200, 100)), Stamp, Kind => MCat.Track_M9));
      Stand_X (100);
      Shortening_Answer (NID, Got);
      Check (NID = 0 and then not SI.Current.MA.Present,
             "shortening: in level 1, rejected without an answer (3.8.6, "
             & "Level 2 only; 3.8.6.1 c): the decision of b) only, B011)");
   end Scenario_Shortening;

   --  3.7.2.3, 3.7.3.1 a) b), 3.8.6.1 (e5/radio-items, B210): an MA to
   --  800 m, then a message 3 whose SSP and gradients end at 350 m (they
   --  replace the stored ones from their start, 3.7.3.1; its own MA, not
   --  covered, is rejected, 3.7.2.3). A message 9 (no packets 21, 27 in
   --  it, 8.4.4.4.1) proposing an EOA at 400 m: not covered, not
   --  accepted, so no decision of 3.8.6.1 b): neither 137 nor 138, the MA
   --  unchanged (SUBSET-076 4080407_01 steps 109 to 115). A proposal to
   --  340 m, covered: granted.
   procedure Scenario_Shortening_Cover is
      M     : constant T12.Packet_T := MA_Of ((300, 400), 600);
      NID   : Natural;
      Got   : Unsigned_64;
   begin
      Start_L2;
      Run_X (11_000);
      Give_Radio_Message (1, MA_Message (10, M, Stamp));
      Run_X (20_000);
      Stand_X (2_000);
      Give_Radio_Message
        (1, MA_Message (10, MA_Of ((300, 500)), Stamp, Profiles_To => 250));
      Stand_X (500);
      Check (SI.Current.MA.Present and then SI.Current.MA.EOA = 80_000,
             "shortening cover: an MA its own SSP and gradients (to 350 m) "
             & "do not cover is rejected, the MA to 800 m stays (3.7.2.3)");
      Give_Radio_Message
        (1, MA_Message (10, MA_Of ((200, 100)), Stamp,
                        Kind => MCat.Track_M9));
      Stand_X (100);
      Shortening_Answer (NID, Got);
      Check (NID = 0 and then RA.Shortenings_Granted = 0,
             "shortening cover: the stored SSP and gradients end at 350 m, "
             & "before the proposal's SvL (400 m): not covered, no answer "
             & "(3.7.2.3, 3.7.3.1 a, b; 3.8.6.1 c)");
      Stand_X (500);
      Check (SI.Current.MA.Present and then SI.Current.MA.EOA = 80_000,
             "shortening cover: not covered, the MA unchanged (3.7.2.3)");
      Give_Radio_Message
        (1, MA_Message (10, MA_Of ((200, 40)), Stamp,
                        Kind => MCat.Track_M9));
      Stand_X (100);
      Shortening_Answer (NID, Got);
      Check (NID = 137 and then RA.Shortenings_Granted = 1,
             "shortening cover: a proposal to 340 m, covered by the stored "
             & "profiles: granted, 137 (3.7.2.3, 3.8.6.1 b)");
   end Scenario_Shortening_Cover;

   --  Message 15 (NID_EM, a stop D_M metres beyond the group NID_BG,
   --  both directions), 16 or 18 for NID_EM
   function Emergency_Message (Kind   : MCat.Known_Message_T;
                               NID_EM : Natural;
                               D_M    : Natural := 0;
                               Ack    : Natural := 0) return Byte_Array
   is
      W : Writer_T;
      V : ETCS_Message.Value_Array := (others => 0);
   begin
      V (3) := Unsigned_64 (Stamp);
      V (4) := Unsigned_64 (Ack);
      V (5) := 123;
      V (6) := 10;
      V (7) := Unsigned_64 (NID_EM);
      if Kind = MCat.Track_M15 then
         V (8) := 1;
         V (10) := 2;
         V (11) := Unsigned_64 (D_M);
      end if;
      Start_Message (W, Kind, V);
      return Message_Bytes (W);
   end Emergency_Message;

   --  The NID_EM and Q_EMERGENCYSTOP of the message 147 among the RTM
   --  outputs of the last Take, read by the M_VERSION code Version of
   --  the RBC; -1 when there is none
   procedure Stop_Ack (NID, Q : out Integer; Version : Natural := 48) is
      M : ETCS_Message.Message_T;
      S : ETCS_Message.Status_T;
      use type ETCS_Message.Status_T;
   begin
      NID := -1;
      Q := -1;
      for N in 1 .. Radio_Outputs loop
         Decode_Radio_Message (N, M, S, Version);
         if S = ETCS_Message.Accepted and then M.Kind = MCat.Train_M147 then
            NID := Integer (M.Values (5));
            Q := Integer (M.Values (6));
            return;
         end if;
      end loop;
   end Stop_Ack;

   --  3.10: the emergency messages at standstill at 200 m with an MA to
   --  800 m (no danger point, no overlap: the SvL at the EOA)
   procedure Scenario_Emergency_Stops is
      use type EVC_Procedures.Trip_Reason_T;
      M      : constant T12.Packet_T := MA_Of ((300, 400), 600);
      NID, Q : Integer;
   begin
      Start_L2;
      Run_X (11_000);
      Give_Radio_Message (1, MA_Message (10, M, Stamp));
      Run_X (20_000);
      Stand_X (1_000);

      Give_Radio_Message (1, Emergency_Message (MCat.Track_M15, 3, 50));
      Stand_X (100);
      Stop_Ack (NID, Q);
      Check (NID = 3 and then Q = 3 and then RA.Emergency_Stops = 0
             and then SI.Current.MA.EOA = 80_000,
             "emergency: a conditional stop behind the min safe front end "
             & "rejected, acknowledged with Q_EMERGENCYSTOP 3 (3.10.2.2 a, "
             & "3.10.1.4)");

      Give_Radio_Message (1, Emergency_Message (MCat.Track_M15, 4, 400));
      Stand_X (100);
      Stop_Ack (NID, Q);
      Stand_X (100);
      Check (NID = 4 and then Q = 0 and then RA.Emergency_Stops = 1
             and then SI.Current.MA.EOA = 50_000
             and then SI.Current.MA.SvL = 50_000
             and then SI.Current.MA.Release_Speed.Kind = SIn.None,
             "emergency: a conditional stop before the EOA accepted, the new "
             & "EOA and SvL at it without release speed, Q_EMERGENCYSTOP 0 "
             & "(3.10.2.2 b 1st bullet)");

      Give_Radio_Message (1, MA_Message (10, M, Stamp));
      Stand_X (200);
      Check (SI.Current.MA.EOA = 50_000 and then RA.Radio_MAs_Accepted = 1,
             "emergency: a new MA rejected while the stop is not revoked "
             & "(3.10.2.4)");

      Give_Radio_Message (1, Emergency_Message (MCat.Track_M15, 5, 600));
      Stand_X (100);
      Stop_Ack (NID, Q);
      Check (NID = 5 and then Q = 1 and then RA.Emergency_Stops = 2
             and then SI.Current.MA.EOA = 50_000,
             "emergency: a stop beyond the SvL accepted, the EOA unchanged, "
             & "Q_EMERGENCYSTOP 1; several stops by NID_EM (3.10.2.2 b "
             & "3rd bullet, 3.10.1.2)");

      Give_Radio_Message (1, Emergency_Message (MCat.Track_M18, 4));
      Stand_X (200);
      Check (RA.Emergency_Stops = 1,
             "emergency: the revocation of NID_EM 4 leaves NID_EM 5 "
             & "(3.10.3.3)");
      Give_Radio_Message (1, Emergency_Message (MCat.Track_M18, 5));
      Stand_X (100);
      Give_Radio_Message (1, MA_Message (10, M, Stamp));
      Stand_X (200);
      Check (RA.Emergency_Stops = 0 and then SI.Current.MA.EOA = 80_000,
             "emergency: every stop revoked, a new MA accepted (3.10.2.4)");

      Give_Radio_Message (1, Emergency_Message (MCat.Track_M16, 7));
      Stand_X (100);
      Stop_Ack (NID, Q);
      Stand_X (100);
      Check (NID = 7 and then Q = 2 and then EVC_Core.Mode = M_TR
             and then RA.Unconditional_Stop_Received,
             "emergency: an unconditional stop trips the train, "
             & "acknowledged with Q_EMERGENCYSTOP 2 (3.10.2.3, [20]); kept "
             & "in Trip ([45], 4.10)");
      Check (EVC_Procedures.Trip_Reason = EVC_Procedures.Emergency_Stop,
             "emergency: the trip of 4.6.3 [20] has the reason 'Emergency "
             & "stop' (4.4.13.1.3, DMI 15.1.1.5)");
      Give_Radio_Message (1, Emergency_Message (MCat.Track_M18, 7));
      Stand_X (200);
      Check (RA.Unconditional_Stop_Received
             and then RA.Emergency_Stops = 1
             and then RA.Messages_Rejected = 1,
             "emergency: in TR the revocation is rejected, the stop kept "
             & "(4.8.4 'Revocation of Emergency Stop', TR: R; 4.10: kept)");
   end Scenario_Emergency_Stops;

   --  Message 24 referring to the group NID_BG with a level crossing not
   --  protected (packet 88: stop required, V_LX 20 km/h) D_LX m from it
   function LX_Message (NID_BG : Natural; D_LX : Natural) return Byte_Array
   is
      W  : Writer_T;
      V  : ETCS_Message.Value_Array := (others => 0);
      LX : T88.Packet_T;
      OK : Boolean;
   begin
      V (3) := Unsigned_64 (Stamp);
      V (5) := 123;
      V (6) := Unsigned_64 (NID_BG);
      Start_Message (W, MCat.Track_M24, V);
      LX.Q_DIR := 1;
      LX.Q_SCALE := 1;
      LX.NID_LX := 7;
      LX.D_LX := ETCS_Variables.D_LX_T (D_LX);
      LX.L_LX := 20;
      LX.Q_LXSTATUS := 1;
      LX.Has_V_LX := True;
      LX.V_LX := 4;
      LX.Q_STOPLX := 1;
      LX.Has_L_STOPLX := True;
      LX.L_STOPLX := 30;
      T88.Encode (LX, W, OK);
      Check (OK, "authority: packet 88 encoded");
      return Message_Bytes (W);
   end LX_Message;

   function LX_Stored return Boolean is
     (for some I in 1 .. EVC_Track_Description.Max_LX =>
        EVC_Track_Description.LX_Item (I).Used);

   --  Message 24 referring to the group NID_BG with an adhesion factor
   --  area (packet 71: slippery rail) D m from it, 300 m long
   function Adhesion_Message (NID_BG : Natural; D : Natural) return Byte_Array
   is
      W  : Writer_T;
      V  : ETCS_Message.Value_Array := (others => 0);
      AD : T71.Packet_T;
      OK : Boolean;
   begin
      V (3) := Unsigned_64 (Stamp);
      V (5) := 123;
      V (6) := Unsigned_64 (NID_BG);
      Start_Message (W, MCat.Track_M24, V);
      AD.Q_DIR := 1;
      AD.Q_SCALE := 1;
      AD.D_ADHESION := ETCS_Variables.D_ADHESION_T (D);
      AD.L_ADHESION := 300;
      AD.M_ADHESION := 0;
      T71.Encode (AD, W, OK);
      Check (OK, "authority: packet 71 encoded");
      return Message_Bytes (W);
   end Adhesion_Message;

   --  3.12.5.8 by radio: the level crossing information of message 24 is
   --  rejected while the RBC has not acknowledged the Train Data (4.8.3
   --  [3]), taken after; its start (400 m) is the temporary EOA, closer
   --  than the EOA of the MA (800 m), so the override selected at 200 m
   --  takes it as the former EOA (5.8.1.9) and the min safe antenna
   --  passing it in SR, the override ended, trips the train (4.6.3 [43])
   --  Message 24 referring to the group NID_BG with a track condition
   --  (packet 68: powerless section, lower pantograph) D m from it
   function TC_Message (NID_BG : Natural; D : Natural) return Byte_Array
   is
      W  : Writer_T;
      V  : ETCS_Message.Value_Array := (others => 0);
      TC : T68.Packet_T;
      OK : Boolean;
   begin
      V (3) := Unsigned_64 (Stamp);
      V (5) := 123;
      V (6) := Unsigned_64 (NID_BG);
      Start_Message (W, MCat.Track_M24, V);
      TC.Q_DIR := 1;
      TC.Q_SCALE := 1;
      TC.Has_D_TRACKCOND := True;
      TC.D_TRACKCOND := ETCS_Variables.D_TRACKCOND_T (D);
      TC.L_TRACKCOND := 50;
      TC.M_TRACKCOND := 1;
      T68.Encode (TC, W, OK);
      Check (OK, "authority: packet 68 encoded");
      return Message_Bytes (W);
   end TC_Message;

   --  Message 24 referring to the group NID_BG with a permitted braking
   --  distance (packet 52: 300 m from D m after it, over 500 m)
   function PBD_Message (NID_BG : Natural; D : Natural) return Byte_Array
   is
      W  : Writer_T;
      V  : ETCS_Message.Value_Array := (others => 0);
      B  : T52.Packet_T;
      OK : Boolean;
   begin
      V (3) := Unsigned_64 (Stamp);
      V (5) := 123;
      V (6) := Unsigned_64 (NID_BG);
      Start_Message (W, MCat.Track_M24, V);
      B.Q_DIR := 1;
      B.Q_SCALE := 1;
      B.Q_TRACKINIT := 0;
      B.Has_D_PBD := True;
      B.D_PBD := 300;
      B.Q_GDIR := 1;
      B.G_PBDSR := 0;
      B.Q_PBDSR := 1;
      B.D_PBDSR := ETCS_Variables.D_PBDSR_T (D);
      B.L_PBDSR := 500;
      B.N_ITER := 0;
      T52.Encode (B, W, OK);
      Check (OK, "authority: packet 52 encoded");
      return Message_Bytes (W);
   end PBD_Message;

   --  8.7.9: the track description packets of message 24 (here a track
   --  condition, packet 68) reach the stored information, rejected
   --  while the RBC has not acknowledged the Train Data (4.8.3 [3])
   procedure Scenario_Track_Condition_By_Radio is
   begin
      Start_X;
      Stand_X (100);
      EVC_Core.Set_Mode_For_Test (Legacy_Mode, L2);
      Add_Group (Group (10, 100));
      EVC_Radio.Set_Peer (1, (NID_C => 123, NID_RBC => 1), 0);
      EVC_Radio.Set_State (1, EVC_Radio.Established);
      EVC_Radio.Set_Version (1, 48);
      EVC_Radio.Set_Roles (1, EVC_Radio.No_Session);
      Run_X (11_000);
      Stand_X (1_000);
      Give_Radio_Message (1, TC_Message (10, 300));
      Stand_X (200);
      Check (EVC_Sessions.Train_Data_Awaited
             and then EVC_Track_Conditions.Conditions.Count = 0,
             "track condition by radio: rejected before the Train Data are "
             & "acknowledged (4.8.3 [3])");
      Ack_Train_Data;
      Give_Radio_Message (1, TC_Message (10, 300));
      Stand_X (200);
      Check (EVC_Track_Conditions.Conditions.Count = 1,
             "track condition by radio: packet 68 of message 24 taken "
             & "(8.7.9, 3.12.1)");
   end Scenario_Track_Condition_By_Radio;

   procedure Scenario_LX_By_Radio is
      use type EVC_Procedures.Trip_Reason_T;
   begin
      Start_X;
      --  the train running number (5.8.2.1 c)
      Input (DMI, (16#41#, 6, 0, 0, 0, 1, 4, 49, 50, 51, 52));
      Stand_X (100);
      EVC_Core.Set_Mode_For_Test (Legacy_Mode, L2);
      Add_Group (Group (10, 100));
      EVC_Radio.Set_Peer (1, (NID_C => 123, NID_RBC => 1), 0);
      EVC_Radio.Set_State (1, EVC_Radio.Established);
      EVC_Radio.Set_Version (1, 48);
      EVC_Radio.Set_Roles (1, EVC_Radio.No_Session);
      Run_X (11_000);
      Stand_X (1_000);
      EVC_Core.Set_Mode_For_Test (Legacy_Mode, L1);
      Stand_X (200);
      Give_Radio_Message (1, Adhesion_Message (10, 300));
      Stand_X (200);
      Check (SI.Current.Adhesion.Count = 0,
             "adhesion by radio: packet 71 of message 24 rejected in level 1 "
             & "(4.8.3, Adhesion Factor From RBC: R [2])");
      EVC_Core.Set_Mode_For_Test (Legacy_Mode, L2);
      Stand_X (200);
      Give_Radio_Message (1, LX_Message (10, 300));
      Stand_X (200);
      Check (EVC_Sessions.Train_Data_Awaited and then not LX_Stored,
             "LX by radio: rejected before the Train Data are acknowledged "
             & "(4.8.3 [3])");
      Ack_Train_Data;
      Give_Radio_Message (1, MA_Message (10, MA_Of ((300, 400), 600),
                                         Stamp));
      Run_X (20_000);
      Stand_X (1_000);
      Give_Radio_Message (1, LX_Message (10, 300));
      Stand_X (200);
      Check (LX_Stored and then EVC_Core.Mode = M_FS,
             "LX by radio: packet 88 of message 24 taken (3.12.5)");
      Give_Radio_Message (1, Adhesion_Message (10, 300));
      Stand_X (200);
      Check (SI.Current.Adhesion.Count = 1,
             "adhesion by radio: packet 71 of message 24 taken in level 2 "
             & "(4.8.3, Adhesion Factor From RBC: A)");
      Input (DMI, (16#40#, 3, 0, 0, 0, 6, 0, 0));
      Stand_X (200);
      Check (EVC_Core.Mode = M_SR,
             "LX by radio: override selected at standstill, SR (5.8.3.1)");
      Stand_X (61_000);
      Run_X (39_000, 100);
      Check (EVC_Core.Mode = M_SR,
             "LX by radio: in SR before the start of the level crossing");
      Run_X (45_000, 100);
      Check (EVC_Core.Mode = M_TR
             and then EVC_Procedures.Trip_Reason
                        = EVC_Procedures.Former_EOA_Passed,
             "LX by radio: the former temporary EOA passed without override "
             & "trips the train (4.6.3 [43], 5.8.1.9, 3.12.5.8)");
   end Scenario_LX_By_Radio;

   --  Message 24 referring to the group NID_BG with route suitability
   --  data (packet 70) D m from it: the axle load categories Cats
   function Suitability_Message (NID_BG : Natural; D : Natural;
                                 Cats   : Natural) return Byte_Array
   is
      W  : Writer_T;
      V  : ETCS_Message.Value_Array := (others => 0);
      RS : T70.Packet_T;
      OK : Boolean;
   begin
      V (3) := Unsigned_64 (Stamp);
      V (5) := 123;
      V (6) := Unsigned_64 (NID_BG);
      Start_Message (W, MCat.Track_M24, V);
      RS.Q_DIR := 1;
      RS.Q_SCALE := 1;
      RS.Q_TRACKINIT := 0;
      RS.Has_D_SUITABILITY := True;
      RS.D_SUITABILITY := ETCS_Variables.D_SUITABILITY_T (D);
      RS.Q_SUITABILITY := 1;
      RS.Has_M_LINEAXLELOADCAT := True;
      RS.M_LINEAXLELOADCAT := ETCS_Variables.M_LINEAXLELOADCAT_T (Cats);
      RS.N_ITER := 0;
      T70.Encode (RS, W, OK);
      Check (OK, "authority: packet 70 encoded");
      return Message_Bytes (W);
   end Suitability_Message;

   --  SUBSET-076 9990400_28: level 2 FS, the Train Data acknowledged, the
   --  axle load category D2 (M_AXLELOADCAT 7); a message 24 gives
   --  route suitability data 500 m from the group 10 permitting the
   --  categories A, HS17 and B1 only (M_LINEAXLELOADCAT 7): 3.12.2.3 c)
   --  an unsuitability, 3.12.2.4 its location the temporary EOA and SvL
   procedure Scenario_Suitability_By_Radio is
      Cat  : EVC_Train_Data.Categories_T := EVC_Train_Data.Categories;
      Keep : constant EVC_Train_Data.Categories_T := Cat;
      Data : constant SIn.Train_Data_T := EVC_Train_Data.Data;
   begin
      Start_X;
      Input (DMI, (16#41#, 6, 0, 0, 0, 1, 4, 49, 50, 51, 52));
      Stand_X (100);
      EVC_Core.Set_Mode_For_Test (Legacy_Mode, L2);
      Add_Group (Group (10, 100));
      EVC_Radio.Set_Peer (1, (NID_C => 123, NID_RBC => 1), 0);
      EVC_Radio.Set_State (1, EVC_Radio.Established);
      EVC_Radio.Set_Version (1, 48);
      EVC_Radio.Set_Roles (1, EVC_Radio.No_Session);
      Run_X (11_000);
      Ack_Train_Data;
      Give_Radio_Message (1, MA_Message (10, MA_Of ((300, 400), 600),
                                         Stamp));
      Run_X (20_000);
      Check (EVC_Core.Mode = M_FS and then not SI.Current.Temporary.Present,
             "suitability by radio: FS, no temporary EOA");
      Cat.Axle_Load := 7;
      EVC_Train_Data.Set (Data, Cat);
      Give_Radio_Message (1, Suitability_Message (10, 500, 7));
      Stand_X (200);
      Check (EVC_Track_Description.Unsuitable_Kind
               (1, EVC_Train_Data.Categories),
             "suitability by radio: the packet 70 of message 24 taken, D2 "
             & "not among A, HS17, B1 (3.12.2.3 c))");
      Check (SI.Current.Temporary.Present
             and then SI.Current.Temporary.EOA = 60_000,
             "suitability by radio: the unsuitable location the temporary "
             & "EOA (3.12.2.4)");
      EVC_Train_Data.Set (Data, Keep);
   end Scenario_Suitability_By_Radio;

   --  3.10.2.2 b), with the group at 100 m, the MA to 800 m, the train at
   --  standstill at 200 m: 2nd bullet, a danger point 100 m beyond the EOA
   --  (the SvL at 900 m) and the stop at 850 m: the new SvL at the stop
   --  without release speed, the EOA unchanged (Q_EMERGENCYSTOP 1,
   --  7.5.1.107); 4th bullet, the MA ending at a LOA (V_EMA 40 km/h) and
   --  the stop at 850 m: an EOA and SvL at the LOA, no release speed, the
   --  EOA changed (Q_EMERGENCYSTOP 0)
   procedure Scenario_Conditional_Stop_Ends is
      DP     : T12.Packet_T := MA_Of ((300, 400), 600);
      LOA    : T12.Packet_T := MA_Of ((300, 400), 600);
      NID, Q : Integer;
   begin
      DP.Q_DANGERPOINT := 1;
      DP.Has_D_DP := True;
      DP.D_DP := 100;
      DP.V_RELEASEDP := 2;
      Start_L2;
      Run_X (11_000);
      Give_Radio_Message (1, MA_Message (10, DP, Stamp));
      Run_X (20_000);
      Stand_X (1_000);
      Check (SI.Current.MA.EOA = 80_000 and then SI.Current.MA.SvL = 90_000,
             "conditional stop: the MA to 800 m, the danger point at 900 m");
      Give_Radio_Message (1, Emergency_Message (MCat.Track_M15, 3, 750));
      Stand_X (100);
      Stop_Ack (NID, Q);
      Stand_X (100);
      Check (NID = 3 and then Q = 1 and then RA.Emergency_Stops = 1
             and then SI.Current.MA.EOA = 80_000
             and then SI.Current.MA.SvL = 85_000
             and then SI.Current.MA.Release_Speed.Kind = SIn.None,
             "conditional stop: beyond the EOA, not beyond the SvL: the new "
             & "SvL at it without release speed, the EOA unchanged, "
             & "Q_EMERGENCYSTOP 1 (3.10.2.2 b 2nd bullet), got EOA"
             & Img (Natural (SI.Current.MA.EOA)) & " SvL"
             & Img (Natural (SI.Current.MA.SvL)) & " Q" & Img (Q));

      LOA.V_EMA := 8;
      LOA.T_EMA := 1023;
      Start_L2;
      Run_X (11_000);
      Give_Radio_Message (1, MA_Message (10, LOA, Stamp));
      Run_X (20_000);
      Stand_X (1_000);
      Check (SI.Current.MA.EOA = 80_000 and then SI.Current.MA.LOA_Speed > 0,
             "conditional stop: an MA to a LOA at 800 m");
      Give_Radio_Message (1, Emergency_Message (MCat.Track_M15, 4, 750));
      Stand_X (100);
      Stop_Ack (NID, Q);
      Stand_X (100);
      Check (NID = 4 and then Q = 0 and then RA.Emergency_Stops = 1
             and then SI.Current.MA.EOA = 80_000
             and then SI.Current.MA.SvL = 80_000
             and then SI.Current.MA.LOA_Speed = 0
             and then SI.Current.MA.Release_Speed.Kind = SIn.None,
             "conditional stop: beyond the LOA: an EOA and SvL at the LOA "
             & "without release speed, Q_EMERGENCYSTOP 0 (3.10.2.2 b 4th "
             & "bullet), got EOA" & Img (Natural (SI.Current.MA.EOA))
             & " SvL" & Img (Natural (SI.Current.MA.SvL)) & " Q" & Img (Q));

      --  3.10.3.2: the revocation asking for an acknowledgement (M_ACK)
      --  acknowledged by the general procedure of 3.16.3.5: message 146
      Give_Radio_Message (1, Emergency_Message (MCat.Track_M18, 4, Ack => 1));
      declare
         M     : ETCS_Message.Message_T;
         St    : ETCS_Message.Status_T;
         Acked : Boolean := False;
         use type ETCS_Message.Status_T;
      begin
         for K in 1 .. 3 loop
            Stand_X (100);
            for N in 1 .. Radio_Outputs loop
               Decode_Radio_Message (N, M, St);
               Acked := Acked or else (St = ETCS_Message.Accepted
                                       and then M.Kind = MCat.Train_M146);
            end loop;
         end loop;
         Check (Acked and then RA.Emergency_Stops = 0,
                "conditional stop: the revocation (message 18 with M_ACK) "
                & "taken and acknowledged by message 146 (3.10.3.2, "
                & "3.16.3.5.1)");
      end;
   end Scenario_Conditional_Stop_Ends;

   ---------------------------------------------------------------------
   --  Phase 2: the authorisations of the modes by the RBC
   ---------------------------------------------------------------------

   --  Message 2, the SR authorisation, referring to the group NID_BG of
   --  country 123: D_SR metres (D_SR_Infinite: none), with packet 63
   --  listing the groups List of country 123 when With_63, valid for
   --  Q_DIR
   function SR_Message (NID_BG  : Natural;
                        D_SR_M  : Natural;
                        With_63 : Boolean := False;
                        List    : Nat_List := (1 .. 0 => 0);
                        Q_DIR   : ETCS_Variables.Q_DIR_T := 1)
     return Byte_Array
   is
      W  : Writer_T;
      V  : ETCS_Message.Value_Array := (others => 0);
      P  : T63.Packet_T;
      OK : Boolean;
   begin
      V (3) := Unsigned_64 (Stamp);
      V (5) := 123;
      V (6) := Unsigned_64 (NID_BG);
      V (7) := 1;
      V (8) := Unsigned_64 (D_SR_M);
      Start_Message (W, MCat.Track_M2, V);
      if With_63 then
         P.Q_DIR := Q_DIR;
         P.N_ITER := ETCS_Variables.N_ITER_T (List'Length);
         for I in List'Range loop
            P.Q_NEWCOUNTRY_List (I - List'First + 1).NID_BG :=
              ETCS_Variables.NID_BG_T (List (I));
         end loop;
         T63.Encode (P, W, OK);
         Check (OK, "authority: packet 63 encoded");
      end if;
      return Message_Bytes (W);
   end SR_Message;

   --  4.4.11 in level 2: the SR authorisation of the RBC (message 2). Its
   --  SR distance replaces the national value (4.4.11.1.6.2, .6.4 b),
   --  supervised from its reception (4.4.11.1.3.1 b): passing its end
   --  trips the train ([42]); it ends the MA request reason "Start"
   --  (3.8.2.3.2 b). Its list of expected balise groups (packet 63):
   --  a group not in it trips the train ([36], 4.4.11.1.3 c); a new
   --  authorisation without packet 63 deletes the list (4.4.11.1.6.6).
   --  The driver's entry of the SR distance replaces the RBC's
   --  (4.4.11.1.6.4 a)
   procedure Scenario_SR_Authorisation is
      use type EVC_Procedures.Trip_Reason_T;
   begin
      --  the distance, and the reason Start ended
      Start_X;
      EVC_Core.Set_Mode_For_Test (M_SR, L2);
      Add_Group (Group (10, 100));
      Add_Group (Group (20, 300));
      Add_Group (Group (30, 500));
      Establish;
      Input (DMI, (16#40#, 3, 0, 0, 0, 5, 0, 0));
      Check (Wait_Request (500) and then RA.MA_Request_Reasons = 1,
             "SR authorisation: 'Start' in SR, level 2, an MA request");
      Give_Radio_Message (1, SR_Message (10, 250));
      Stand_X (200);
      Check (RA.RBC_SR_Given and then RA.RBC_SR_Distance.Active
             and then RA.MA_Request_Reasons = 0,
             "SR authorisation: message 2 gives the SR distance "
             & "(4.4.11.1.6.4 b) and ends the reason Start (3.8.2.3.2 b)");
      Run_X (20_000);
      Check (EVC_Core.Mode = M_SR,
             "SR authorisation: in SR short of the RBC's SR distance");
      Run_X (27_000);
      Check (EVC_Core.Mode = M_TR
             and then EVC_Procedures.Trip_Reason
                        = EVC_Procedures.SR_Distance_Passed,
             "SR authorisation: the RBC's SR distance passed, train trip "
             & "(4.4.11.1.3 b, 4.6.3 [42])");

      --  the list: group 20 listed, group 30 not
      Start_X;
      EVC_Core.Set_Mode_For_Test (M_SR, L2);
      Add_Group (Group (10, 100));
      Add_Group (Group (20, 300));
      Add_Group (Group (30, 500));
      Establish;
      Run_X (15_000);
      Give_Radio_Message
        (1, SR_Message (10, 32767, With_63 => True, List => (1 => 20)));
      Stand_X (200);
      Check (RA.In_SR_List ((123, 20)) and then not RA.In_SR_List ((123, 30)),
             "SR authorisation: the list of packet 63 stored");
      Run_X (40_000);
      Check (EVC_Core.Mode = M_SR and then not RA.RBC_SR_Distance.Active,
             "SR authorisation: D_SR infinite, the listed group passed "
             & "(4.4.11.1.3 c)");
      Run_X (55_000);
      Check (EVC_Core.Mode = M_TR
             and then EVC_Procedures.Trip_Reason
                        = EVC_Procedures.SR_Balise_Not_Listed,
             "SR authorisation: a group not in the list, train trip "
             & "(4.6.3 [36])");

      --  a new authorisation without the list: every group may pass; the
      --  driver's entry replaces the RBC's distance
      Start_X;
      EVC_Core.Set_Mode_For_Test (M_SR, L2);
      Add_Group (Group (10, 100));
      Add_Group (Group (20, 300));
      Establish;
      Run_X (15_000);
      Give_Radio_Message
        (1, SR_Message (10, 32767, With_63 => True, List => (1 => 20)));
      Stand_X (200);
      Give_Radio_Message (1, SR_Message (10, 100));
      Stand_X (200);
      Check (RA.RBC_SR_Given and then not RA.In_SR_List ((123, 20)),
             "SR authorisation: a new one without packet 63 deletes the "
             & "list (4.4.11.1.6.6)");
      Input (DMI, Frame (EVC_DMI_Port.MSG_DRIVER_DATA,
                         Byte_Array'(1 => 3) & U16 (40) & U16 (1000)));
      Stand_X (200);
      Check (not RA.RBC_SR_Given,
             "SR authorisation: the driver's SR distance replaces the "
             & "RBC's (4.4.11.1.6.4 a)");
      Run_X (40_000);
      Check (EVC_Core.Mode = M_SR,
             "SR authorisation: past the RBC's former distance and group "
             & "20 in SR");
   end Scenario_SR_Authorisation;

   --  The first balise of group G carries packet 137, "stop if in SR"
   --  (Q_SRSTOP 0), valid in both directions
   procedure Carry_SR_Stop (G : Positive) is
      W  : Writer_T;
      OK : Boolean;
      P  : ETCS_Track_Packets.P137.Packet_T;
   begin
      P.Q_DIR := 2;
      P.Q_SRSTOP := 0;
      ETCS_Track_Packets.P137.Encode (P, W, OK);
      Check (OK, "stop if in SR: packet 137 encoded");
      Carry_Writer (G, 0, W);
   end Carry_SR_Stop;

   --  4.4.11.1.3 c), d), 4.6.3 [54], [36]: in SR in level 2, the group 20
   --  at 300 m says "stop if in SR". With the RBC's list of expected
   --  groups (packet 63) naming it: passed without a trip. Without a
   --  list (every group may pass, c): the trip by the order (d). With a
   --  list naming only group 30: the trip
   procedure Scenario_SR_Stop_Listed is
      use type EVC_Procedures.Trip_Reason_T;

      procedure Track (Listed : Boolean; List : Nat_List) is
      begin
         Start_X;
         EVC_Core.Set_Mode_For_Test (M_SR, L2);
         Add_Group (Group (10, 100));
         Add_Group (Group (20, 300));
         Carry_SR_Stop (2);
         Establish;
         Run_X (15_000);
         if Listed then
            Give_Radio_Message
              (1, SR_Message (10, 32767, With_63 => True, List => List));
            Stand_X (200);
         end if;
         Run_X (40_000);
      end Track;
   begin
      Track (True, (1 => 20));
      Check (EVC_Core.Mode = M_SR and then RA.In_SR_List ((123, 20)),
             "stop if in SR: the group in the RBC's list passed in SR "
             & "without a trip (4.4.11.1.3 d)");
      Track (False, (1 .. 0 => 0));
      Check (EVC_Core.Mode = M_TR
             and then EVC_Procedures.Trip_Reason
                        = EVC_Procedures.SR_Stop_Order,
             "stop if in SR: without a list, the order trips the train "
             & "(4.4.11.1.3 d), 4.6.3 [54])");
      Track (True, (1 => 30));
      Check (EVC_Core.Mode = M_TR
             and then EVC_Procedures.Trip_Reason
                        in EVC_Procedures.SR_Stop_Order
                         | EVC_Procedures.SR_Balise_Not_Listed,
             "stop if in SR: the group not in the RBC's list, the train "
             & "tripped (4.4.11.1.3 c), d))");
   end Scenario_SR_Stop_Listed;

   --  A message of the RBC with the header fields only (message 6)
   function Header_Message (Kind : MCat.Known_Message_T) return Byte_Array
   is
      W : Writer_T;
      V : ETCS_Message.Value_Array := (others => 0);
   begin
      V (3) := Unsigned_64 (Stamp);
      V (5) := 123;
      V (6) := 10;
      Start_Message (W, Kind, V);
      return Message_Bytes (W);
   end Header_Message;

   --  5.11 in level 2, Post Trip: until the RBC recognises the exit from
   --  TR (message 6, S120) the driver's "Start" requests no MA and an MA
   --  is not taken (A035, 4.8.4 [1]); after it, "Start" sends the MA
   --  request (S140 b, S150). With an emergency stop pending, "Start"
   --  waits for its revocation (D130, S130). Message 6 outside PT is
   --  not taken.
   procedure Scenario_Trip_L2 is
      MAs : Natural;
      --  TR by the test entry of the core, PT by the driver's
      --  acknowledgement: both halves see the mode change (4.8.4 [1])
      procedure Enter_PT is
      begin
         EVC_Core.Set_Mode_For_Test (M_TR, L2);
         Stand_X (200);
         Input (DMI, Frame (EVC_DMI_Port.MSG_DRIVER_ACTION, (2, 1, 0, 0, 0)));
         Stand_X (200);
      end Enter_PT;
   begin
      Start_L2;
      Run_X (15_000);
      Give_Radio_Message (1, Header_Message (MCat.Track_M6));
      Stand_X (200);
      Check (not RA.Trip_Exit_Recognised,
             "post trip, level 2: message 6 outside PT not taken");
      Enter_PT;
      Input (DMI, (16#40#, 3, 0, 0, 0, 5, 0, 0));
      Check (not Wait_Request (1_000),
             "post trip, level 2: no MA request before the exit from TR "
             & "is recognised (5.11.2.2 S120)");
      MAs := RA.Radio_MAs_Accepted;
      Give_Radio_Message (1, MA_Message (10, MA_Of ((300, 400), 600),
                                         Stamp));
      Stand_X (200);
      Check (RA.Radio_MAs_Accepted = MAs,
             "post trip, level 2: no MA before message 6 (5.11.2.2 A035, "
             & "4.8.4 [1])");
      Give_Radio_Message (1, Header_Message (MCat.Track_M6));
      Stand_X (200);
      Input (DMI, (16#40#, 3, 0, 0, 0, 5, 0, 0));
      Check (RA.Trip_Exit_Recognised and then Wait_Request (1_000)
             and then Request_Reason = 1,
             "post trip, level 2: message 6, then 'Start' sends the MA "
             & "request (5.11.2.2 E125, S140 b, S150)");

      --  an unconditional emergency stop pending
      Start_L2;
      Run_X (15_000);
      Give_Radio_Message (1, Emergency_Message (MCat.Track_M16, 3));
      Stand_X (500);
      Enter_PT;
      Give_Radio_Message (1, Header_Message (MCat.Track_M6));
      Stand_X (200);
      Input (DMI, (16#40#, 3, 0, 0, 0, 5, 0, 0));
      Check (RA.Trip_Exit_Recognised and then RA.Emergency_Stops = 1
             and then not Wait_Request (1_000),
             "post trip, level 2: an emergency stop pending, no MA "
             & "request (5.11.2.2 D130, S130)");
      Give_Radio_Message (1, Emergency_Message (MCat.Track_M18, 3));
      Stand_X (200);
      Input (DMI, (16#40#, 3, 0, 0, 0, 5, 0, 0));
      Check (RA.Emergency_Stops = 0 and then Wait_Request (1_000),
             "post trip, level 2: the stop revoked, 'Start' requests an "
             & "MA (5.11.2.2 E135, S140)");
   end Scenario_Trip_L2;

   --  4.8.4 [1] in PT: "for level 2: only if following the reception of
   --  the information "Recognition of Exit from TR mode" with a more
   --  recent time stamp; for level 1: rejected". Message 45 (the row
   --  "Assignment of Co-ordinate system", A in every level by 4.8.3, A
   --  [1] in PT) after a message 6: accepted in level 2, rejected once
   --  the level is 1 in PT; the filter alone for the other rows A [1]
   --  of PT. Packet 45 of message 24 (the row "Radio Network transition
   --  order", A [1] [13] in PT) the same: its context carries the level
   --  (EVC_Sessions.Network.Take_Radio_Order), the network ordered taken
   --  in level 2, not in level 1
   procedure Scenario_PT_Acceptance_Level is
      package Acc renames EVC_Radio_Acceptance;
      use type ETCS_Variables.NID_MN_T;
      R0 : Natural;

      --  message 24 with packet 45: the GSM-R network MN, both directions
      function Network_Order (MN : ETCS_Variables.NID_MN_T)
                              return Byte_Array is
         W  : Writer_T;
         V  : ETCS_Message.Value_Array := (others => 0);
         OK : Boolean;
         P  : ETCS_Track_Packets.P45.Packet_T;
      begin
         V (3) := Unsigned_64 (Stamp);
         V (5) := 123;
         V (6) := 10;
         Start_Message (W, MCat.Track_M24, V);
         P.Q_DIR := 2;
         P.Q_NETWORKTYPE := 1;
         P.Has_NID_MN := True;
         P.NID_MN := MN;
         ETCS_Track_Packets.P45.Encode (P, W, OK);
         Check (OK, "post trip by level: packet 45 encoded");
         return Message_Bytes (W);
      end Network_Order;

      procedure Enter_PT (Level : Level_T) is
      begin
         EVC_Core.Set_Mode_For_Test (M_TR, Level);
         Stand_X (200);
         Input (DMI, Frame (EVC_DMI_Port.MSG_DRIVER_ACTION, (2, 1, 0, 0, 0)));
         Stand_X (200);
      end Enter_PT;

      --  every row A [1] of PT the third filter judges, in Level
      function All_Accepted (Level : Level_T) return Boolean is
         C : constant Acc.Context_T :=
           (Mode => M_PT, Level_Valid => True, Level => Level,
            Trip_Exit_Known => True, Train_Data_Valid => True,
            others => <>);
      begin
         return (for all I in Acc.Info_T =>
                   (if I in Acc.Movement_Authority | Acc.SR_Authorisation
                         | Acc.Stop_Revocation | Acc.SH_Refused
                         | Acc.SH_Authorised | Acc.SM_Authorisation
                         | Acc.SM_Refused | Acc.TAF_Request
                         | Acc.Coordinate_Assignment | Acc.Network_Order
                    then Acc.Third_Filter (I, C) = (Level = L2)));
      end All_Accepted;
   begin
      Check (All_Accepted (L2) and then All_Accepted (L1),
             "post trip by level: the rows A [1] of PT after message 6 "
             & "accepted in level 2, rejected in level 1 (4.8.4 [1])");

      --  level 2, PT, message 6, message 45: accepted
      Start_L2;
      Run_X (15_000);
      Enter_PT (L2);
      Give_Radio_Message (1, Header_Message (MCat.Track_M6));
      Stand_X (200);
      R0 := RA.Messages_Rejected;
      Give_Radio_Message (1, Header_Message (MCat.Track_M45));
      Stand_X (200);
      Check (EVC_Core.Mode = M_PT and then EVC_Levels.Level = L2
             and then RA.Trip_Exit_Recognised
             and then RA.Messages_Rejected = R0,
             "post trip, level 2: message 45 after message 6 accepted "
             & "(4.8.4 [1])");
      Give_Radio_Message (1, Network_Order (16#123456#));
      Stand_X (200);
      Check (EVC_Radio.Network.Known
             and then EVC_Radio.Network.NID_MN = 16#123456#,
             "post trip, level 2: the radio network order of message 24 "
             & "after message 6 taken (4.8.4 [1])");

      --  the level 1 in PT after it (message 6 itself is R in level 1,
      --  4.8.3, so only a level change in PT after it leads there: the
      --  row "Level Transition Order" is A [1] [5] in PT): message 45
      --  rejected
      EVC_Core.Set_Mode_For_Test (M_PT, L1);
      Stand_X (200);
      R0 := RA.Messages_Rejected;
      Give_Radio_Message (1, Header_Message (MCat.Track_M45));
      Stand_X (200);
      Check (EVC_Core.Mode = M_PT and then EVC_Levels.Level = L1
             and then RA.Trip_Exit_Recognised
             and then RA.Messages_Rejected = R0 + 1,
             "post trip, level 1: message 45 after message 6 rejected "
             & "(4.8.4 [1])");
      Give_Radio_Message (1, Network_Order (16#654321#));
      Stand_X (200);
      Check (EVC_Radio.Network.NID_MN = 16#123456#,
             "post trip, level 1: the radio network order of message 24 "
             & "after message 6 not taken (4.8.4 [1])");
   end Scenario_PT_Acceptance_Level;

   --  4.6.3 [11], 3.13.10.2.6 b) in level 2, FS: an MA of 500 m from the
   --  group 10 (EOA at 600 m, a danger point 50 m beyond, release speed
   --  30 km/h) with the linking of the RBC to a group 20 at 10 m
   --  accuracy, found 9 m before its announced location. Read at 18 km/h
   --  in release speed monitoring: 20 announced at 499 m (its first
   --  possible location 11 m in rear of the EOA, more than the 3 m from
   --  the antenna to the front end) does not trip; announced at 510 m
   --  (its first possible location at the EOA) it trips. The relocation
   --  on 20 makes its location accuracy the confidence interval, so the
   --  min safe front end passes the EOA in the same cycle ([16] holds
   --  too): the condition is checked in the cycle of the reading
   procedure Scenario_Linked_Group_At_EOA is
      function Linked_MA (D_20 : Natural) return Byte_Array is
         W  : Writer_T;
         V  : ETCS_Message.Value_Array := (others => 0);
         OK : Boolean;
         X  : T12.Packet_T := MA_Of ((1 => 500), 100);
      begin
         X.Q_DANGERPOINT := 1;
         X.Has_D_DP := True;
         X.D_DP := 50;
         X.V_RELEASEDP := 6;
         V (3) := Unsigned_64 (Stamp);
         V (5) := 123;
         V (6) := 10;
         Start_Message (W, MCat.Track_M3, V);
         T15.Encode (To_P15 (X), W, OK);
         T21.Encode (Grad ((1 => (0, 0))), W, OK);
         T27.Encode (SSP ((1 => (0, 100, False))), W, OK);
         Put (W, Link_To ((1 => D_20), (1 => 20), 10, 2));
         Check (OK, "linked group at the EOA: message encoded");
         return Message_Bytes (W);
      end Linked_MA;

      procedure Run (D_20, At_M : Natural; Trips : Boolean; Name : String)
      is
         Saved  : constant Unsigned_16 := Speed_Cms;
         Seen   : Boolean := False;
         In_RSM : Boolean := False;
      begin
         Start_L2;
         Add_Group (Group (20, 100 + Integer_64 (At_M)));
         Run_X (15_000);
         Give_Radio_Message (1, Linked_MA (D_20));
         Stand_X (200);
         Speed_Cms := 500;
         while Train_Cm < 10_000 + 100 * Integer_64 (At_M) + 500
           and then EVC_Core.Mode /= M_TR
         loop
            Step_X (100);
            if EVC_Position.Taken_Count > 0
              and then EVC_Position.Taken (1).Group.Id.NID_BG in 20
            then
               Seen := RA.Group_At_EOA_In_RSM;
               In_RSM := EVC_Core.Supervision.Monitoring in EVC_SDM.RSM;
            end if;
         end loop;
         Speed_Cms := Saved;
         Check (In_RSM, "linked group at the EOA, " & Name
                & ": read in release speed monitoring");
         Check (Seen = Trips and then (EVC_Core.Mode = M_TR) = Trips,
                "linked group at the EOA, " & Name
                & (if Trips then ": the level 2 trip (4.6.3 [11], "
                   & "3.13.10.2.6 b)"
                   else ": no trip (3.13.10.2.6 b)"));
      end Run;
   begin
      Run (499, 491, False, "11 m in rear");
      Run (510, 501, True, "at the EOA");
   end Scenario_Linked_Group_At_EOA;

   --  5.8.4.1 f), g) in level 2. f): in FS with an MA, the override
   --  selected at standstill (SR), then an MA of the RBC ends it. g): in
   --  SR with the list of packet 63 (group 20), the override selected
   --  at standstill: group 20 passed, it stays active; group 30, not in
   --  the list, ends it, with no trip ([36] is not met while it is active)
   procedure Scenario_Override_Ends_By_Radio is
      procedure Select_Override is
      begin
         --  the driver's request 6, Override (EVC_Driver_Requests)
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
      Start_L2;
      Enter_TRN;
      Run_X (15_000);
      Give_Radio_Message (1, MA_Message (10, MA_Of ((1 => 500)), Stamp));
      Stand_X (200);
      Select_Override;
      Check (EVC_Procedures.Override_Active,
             "override, level 2: selected at standstill with an MA");
      Give_Radio_Message (1, MA_Message (10, MA_Of ((1 => 600)), Stamp));
      Stand_X (200);
      Check (not EVC_Procedures.Override_Active,
             "override, level 2: ended by an MA of the RBC (5.8.4.1 f)");

      Start_X;
      EVC_Core.Set_Mode_For_Test (M_SR, L2);
      Add_Group (Group (10, 100));
      Add_Group (Group (20, 200));
      Add_Group (Group (30, 280));
      Establish;
      Enter_TRN;
      Run_X (15_000);
      Give_Radio_Message
        (1, SR_Message (10, 32767, With_63 => True, List => (1 => 20)));
      Stand_X (200);
      Select_Override;
      Check (EVC_Procedures.Override_Active,
             "override, SR list: selected at standstill");
      Run_X (25_000);
      Check (EVC_Procedures.Override_Active,
             "override, SR list: a listed group passed, still active");
      Run_X (30_000);
      Check (not EVC_Procedures.Override_Active
             and then EVC_Core.Mode = M_SR,
             "override, SR list: a group not in the list passed ends it, "
             & "no trip (5.8.4.1 g)");
   end Scenario_Override_Ends_By_Radio;

   --  A.3.5.2: the group 20 at G_M metres read in the cycle in which the
   --  train moves from 285 m to 320 m, past the EOA/LOA (or former EOA)
   --  at 300 m with its min safe antenna and front end (the odometer's
   --  bound of 2 % and the group's accuracy leave it beyond 310 m): the
   --  message of the group is taken by the stored information before the
   --  monitoring and the procedures of the same cycle judge the location
   --  passed. Example 1 (A.3.5.2.1), level 1: the group extends the MA
   --  of the group 10 (EOA 300 m) to 800 m; no trip, the new EOA taken;
   --  without the extension the trip of 4.6.3 [12]. Example 2
   --  (A.3.5.2.2), level 1: the override selected at standstill at
   --  285 m before the EOA, the group carries "stop if in SR"; no trip,
   --  SR kept; the same group at 330 m, read after the former EOA is
   --  passed and the override ended (5.8.4.1 c): the trip of 4.6.3 [54].
   --  Example 3 (A.3.5.2.3), level 2: the MA of the RBC ends with an LOA
   --  at 300 m, the group carries an immediate order to level 0; no trip,
   --  level 0; without the order the trip of 3.13.10.2.6 a)
   procedure Scenario_Group_Read_At_EOA is
      procedure Track (Level_2 : Boolean) is
      begin
         if Level_2 then
            Start_L2;
            Run_X (15_000);
            declare
               X : T12.Packet_T := MA_Of ((1 => 200));
            begin
               X.V_EMA := 4;
               X.T_EMA := 1023;
               Give_Radio_Message (1, MA_Message (10, X, Stamp));
            end;
            Stand_X (200);
         else
            Start_X;
            Add_Group (Group (10, 100));
            Carry (1, 0, SSP ((1 => (0, 100, False))));
            Carry (1, 0, Grad ((1 => (0, 0))));
            Carry (1, 1, MA_Of ((1 => 200)));
         end if;
      end Track;

      procedure Cross is
      begin
         Run_X (28_500);
         Stand_X (200);
         Step_X (3_500);
      end Cross;

      procedure Example_1 (Extend : Boolean) is
      begin
         Track (False);
         Add_Group (Group (20, 296));
         if Extend then
            Carry (2, 0, SSP ((1 => (0, 100, False))));
            Carry (2, 0, Grad ((1 => (0, 0))));
            Carry (2, 1, MA_Of ((1 => 504)));
         end if;
         Cross;
      end Example_1;

      procedure Example_2 (G_M : Integer_64) is
      begin
         Track (False);
         Add_Group (Group (20, G_M));
         Carry_SR_Stop (2);
         Run_X (28_500);
         Stand_X (200);
         Input (DMI, (16#41#, 6, 0, 0, 0, 1, 4, 49, 50, 51, 52));
         Stand_X (100);
         Input (DMI, (16#40#, 3, 0, 0, 0, 6, 0, 0));
         Stand_X (200);
         Check (EVC_Procedures.Override_Active and then EVC_Core.Mode = M_SR,
                "group read at the EOA, example 2: the override selected "
                & "at standstill in rear of the EOA");
         Step_X (3_500);
         Run_X (34_000);
      end Example_2;

      procedure Example_3 (Order : Boolean) is
         P : TP41.Packet_T;
      begin
         Track (True);
         Add_Group (Group (20, 296));
         if Order then
            P.Q_DIR := 2;
            P.Q_SCALE := 1;
            P.D_LEVELTR := ETCS_Variables.D_LEVELTR_Now_The_Level_Transition;
            P.M_LEVELTR := ETCS_Variables.M_LEVELTR_Level_0;
            P.Has_NID_NTC := False;
            P.L_ACKLEVELTR := 0;
            P.N_ITER := 0;
            Carry (2, 0, P);
         end if;
         Cross;
      end Example_3;
   begin
      Example_1 (True);
      Check (EVC_Core.Mode = M_FS and then SI.Current.MA.EOA = 80_000,
             "group read at the EOA, example 1: the min safe antenna past "
             & "the EOA in the cycle that reads the extension, no trip, "
             & "the EOA at 800 m (A.3.5.2.1)");
      Example_1 (False);
      Check (EVC_Core.Mode = M_TR,
             "group read at the EOA, example 1 without the extension: the "
             & "same move trips (4.6.3 [12])");
      Example_2 (296);
      Check (EVC_Core.Mode = M_SR,
             "group read at the EOA, example 2: the former EOA passed in "
             & "the cycle that reads stop if in SR, no trip (A.3.5.2.2)");
      Example_2 (330);
      Check (EVC_Core.Mode = M_TR
             and then EVC_Procedures."=" (EVC_Procedures.Trip_Reason,
                                         EVC_Procedures.SR_Stop_Order),
             "group read at the EOA, example 2 with the group beyond the "
             & "former EOA: the override ended, then the trip (4.6.3 [54])");
      Example_3 (True);
      Check (EVC_Core.Mode /= M_TR and then EVC_Levels.Level = L0,
             "group read at the EOA, example 3: the min safe front end past "
             & "the LOA in the cycle that reads the order to level 0, no "
             & "trip (A.3.5.2.3)");
      Example_3 (False);
      Check (EVC_Core.Mode = M_TR,
             "group read at the EOA, example 3 without the order: the same "
             & "move trips (3.13.10.2.6 a)");
   end Scenario_Group_Read_At_EOA;

   --  The driver selects Shunting (MSG_DRIVER_ACTION 7)
   procedure Select_Shunting is
   begin
      Input (DMI, (16#40#, 3, 0, 0, 0, 7, 0, 0));
   end Select_Shunting;

   --  Stand until the on-board sends a request for shunting (at most
   --  Max_Ms); True when one was sent
   function Wait_SH_Request (Max_Ms : Natural) return Boolean is
      N : constant Natural := RA.SH_Requests_Sent;
   begin
      for I in 1 .. Max_Ms / 100 loop
         Stand_X (100);
         if RA.SH_Requests_Sent > N then
            return True;
         end if;
      end loop;
      return False;
   end Wait_SH_Request;

   --  Message 27 or 28 answering the request of time stamp Req, 28 with
   --  packet 49 listing the groups List of country 123 when With_49
   function SH_Answer (Kind    : MCat.Known_Message_T;
                       Req     : ETCS_Variables.T_TRAIN_T;
                       With_49 : Boolean := False;
                       List    : Nat_List := (1 .. 0 => 0))
     return Byte_Array
   is
      W  : Writer_T;
      V  : ETCS_Message.Value_Array := (others => 0);
      P  : T49.Packet_T;
      OK : Boolean;
   begin
      V (3) := Unsigned_64 (Stamp);
      V (5) := 123;
      V (6) := 10;
      V (7) := Unsigned_64 (Req);
      Start_Message (W, Kind, V);
      if With_49 then
         P.N_ITER := ETCS_Variables.N_ITER_T (List'Length);
         for I in List'Range loop
            P.Q_NEWCOUNTRY_List (I - List'First + 1).NID_BG :=
              ETCS_Variables.NID_BG_T (List (I));
         end loop;
         T49.Encode (P, W, OK);
         Check (OK, "authority: packet 49 encoded");
      end if;
      return Message_Bytes (W);
   end SH_Answer;

   --  5.6 in level 2: Shunting selected at standstill sends the request
   --  for shunting (message 130, A045) and waits (S050, MSG_ONBOARD
   --  waiting 4); an answer naming another request is not taken (4.8.4
   --  [14]); "SH refused" (27) ends the wait, the mode stays (A220);
   --  "SH authorised" (28) is [6]: SH, with the list of balise groups for
   --  the SH area of packet 49 (A050: a group not in it trips, [52]);
   --  without an answer the request is sent again every 15 s, 3 times,
   --  then it fails (5.6.4.1.1, 5.6.4.1.2)
   procedure Scenario_Shunting_L2 is
      use type EVC_Procedures.Trip_Reason_T;
      T : ETCS_Variables.T_TRAIN_T;
   begin
      Start_L2;
      Add_Group (Group (20, 300));
      Add_Group (Group (30, 500));
      Run_X (15_000);
      Stand_X (1_000);
      Select_Shunting;
      Check (Wait_SH_Request (1_000) and then RA.SH_Waiting,
             "shunting, level 2: message 130 sent, waiting for the RBC "
             & "(5.6.2.2 A045, S050)");
      T := RA.SH_Request_Stamp;
      Give_Radio_Message (1, SH_Answer (MCat.Track_M27, ETCS_Variables."+" (T, 1)));
      Stand_X (200);
      Check (RA.SH_Waiting,
             "shunting, level 2: an answer to another request not taken "
             & "(4.8.4 [14])");
      Give_Radio_Message (1, SH_Answer (MCat.Track_M27, T));
      Stand_X (200);
      Check (not RA.SH_Waiting and then RA.SH_Answer = 0
             and then EVC_Core.Mode = M_FS,
             "shunting, level 2: SH refused, the mode stays (5.6.2.2 E215, "
             & "A220)");
      Select_Shunting;
      Check (Wait_SH_Request (1_000),
             "shunting, level 2: a new request");
      Give_Radio_Message
        (1, SH_Answer (MCat.Track_M28, RA.SH_Request_Stamp,
                       With_49 => True, List => (1 => 20)));
      Stand_X (300);
      Check (EVC_Core.Mode = M_SH and then RA.SH_Answer = 1
             and then not RA.SH_Waiting,
             "shunting, level 2: SH authorised, SH entered (4.6.3 [6], "
             & "5.6.2.2 E090, A050)");
      Run_X (40_000);
      Check (EVC_Core.Mode = M_SH,
             "shunting, level 2: the group of the RBC's list passed");
      Run_X (55_000);
      Check (EVC_Core.Mode = M_TR
             and then EVC_Procedures.Trip_Reason
                        = EVC_Procedures.SH_Balise_Not_Listed,
             "shunting, level 2: a group not in the list of the RBC, trip "
             & "(5.6.2.2 A050, 4.6.3 [52])");

      --  no answer
      Start_L2;
      Run_X (15_000);
      Stand_X (1_000);
      Select_Shunting;
      Check (Wait_SH_Request (1_000)
             and then not Wait_SH_Request (14_000)
             and then Wait_SH_Request (2_000)
             and then Wait_SH_Request (16_000)
             and then Wait_SH_Request (16_000),
             "shunting, level 2: no answer, 130 repeated every 15 s, 3 "
             & "times (5.6.4.1.1)");
      Check (not Wait_SH_Request (16_000) and then not RA.SH_Waiting
             and then RA.SH_Request_Failed and then EVC_Core.Mode = M_FS,
             "shunting, level 2: then the request fails (5.6.4.1.2)");
   end Scenario_Shunting_L2;

   ---------------------------------------------------------------------
   --  Phase 4: the acceptance of radio information (4.8)
   ---------------------------------------------------------------------

   --  4.8.3 and 4.8.4 for the RBC as the transmission medium, one class
   --  of each table per check (EVC_Radio_Acceptance)
   procedure Scenario_Radio_Acceptance is
      M      : constant T12.Packet_T := MA_Of ((300, 400), 600);
      R0     : Natural;
      NID, Q : Integer;
      Got    : Unsigned_64;
   begin
      --  4.8.4 'Unconditional Emergency Stop', SH: R
      Start_L2;
      EVC_Core.Set_Mode_For_Test (M_SH, L2);
      Stand_X (200);
      R0 := RA.Messages_Rejected;
      Give_Radio_Message (1, Emergency_Message (MCat.Track_M16, 7));
      Stand_X (100);
      Stop_Ack (NID, Q);
      Stand_X (100);
      Check (EVC_Core.Mode = M_SH and then NID = -1
             and then not RA.Unconditional_Stop_Received
             and then RA.Messages_Rejected = R0 + 1,
             "acceptance: an unconditional stop in SH rejected, no trip, no "
             & "acknowledgement (4.8.4 'Unconditional Emergency Stop', SH)");

      --  4.8.3 'Unconditional Emergency Stop', level 1: R [2]
      Start_X;
      EVC_Core.Set_Mode_For_Test (M_FS, L1);
      Add_Group (Group (10, 100));
      Establish;
      Run_X (11_000);
      R0 := RA.Messages_Rejected;
      Give_Radio_Message (1, Emergency_Message (MCat.Track_M16, 7));
      Stand_X (200);
      Check (EVC_Core.Mode /= M_TR and then RA.Messages_Rejected = R0 + 1
             and then RA.Buffered = 0,
             "acceptance: an unconditional stop in level 1 without a level 2 "
             & "announcement rejected (4.8.3 'Unconditional Emergency Stop', "
             & "level 1: R [2])");
      Give_Radio_Message (1, MA_Message (10, M, Stamp));
      Stand_X (200);
      Check (not SI.Current.MA.Present
             and then RA.Messages_Rejected = R0 + 2,
             "acceptance: an MA of the RBC in level 1 rejected (4.8.3 "
             & "'Movement Authority', From RBC, level 1: R [2])");

      --  4.8.4 'SR Authorisation', FS: R
      Start_L2;
      Run_X (11_000);
      R0 := RA.Messages_Rejected;
      Give_Radio_Message (1, SR_Message (10, 500));
      Stand_X (200);
      Check (not RA.RBC_SR_Given and then RA.Messages_Rejected = R0 + 1,
             "acceptance: an SR authorisation in FS rejected (4.8.4 'SR "
             & "Authorisation', FS: R)");

      --  4.8.4 'Request to shorten MA', SR: R, answered
      EVC_Core.Set_Mode_For_Test (M_SR, L2);
      Stand_X (200);
      Give_Radio_Message
        (1, MA_Message (10, MA_Of ((200, 100)), Stamp, Kind => MCat.Track_M9));
      Stand_X (100);
      Shortening_Answer (NID, Got);
      Check (NID = 0 and then RA.Messages_Rejected = R0 + 2,
             "acceptance: a request to shorten the MA in SR rejected, "
             & "not answered (4.8.4 'Request to shorten MA', SR: R; "
             & "3.8.6.1 c): the decision of b) only, B011)");
   end Scenario_Radio_Acceptance;

   --  Packet 41: an order to level 2 at D_M metres from the group
   function Order_L2 (D_M : Natural) return TP41.Packet_T is
      P : TP41.Packet_T;
   begin
      P.Q_DIR := 1;
      P.Q_SCALE := 1;
      P.D_LEVELTR := ETCS_Variables.D_LEVELTR_T (D_M);
      P.M_LEVELTR := ETCS_Variables.M_LEVELTR_Level_2;
      P.Has_NID_NTC := False;
      P.L_ACKLEVELTR := 0;
      P.N_ITER := 0;
      return P;
   end Order_L2;

   --  Level 1 in FS, the session established and the Train Data
   --  acknowledged, the group 10 at 100 m announcing level 2 at 400 m,
   --  passed
   procedure Start_L2_Announced is
   begin
      Start_X;
      EVC_Core.Set_Mode_For_Test (M_FS, L1);
      Add_Group (Group (10, 100));
      Carry (Track_N, 0, Order_L2 (300));
      Establish;
      Run_X (15_000);
   end Start_L2_Announced;

   --  4.8.5: the transition buffer of the authority half
   procedure Scenario_Transition_Buffer is
      M : constant T12.Packet_T := MA_Of ((300, 400), 600);
      Stored_0 : Natural;
   begin
      Start_L2_Announced;
      Check (EVC_Levels.Announced
             and then EVC_Levels.Announced_Level = L2,
             "buffer: level 2 announced at 400 m");
      Give_Radio_Message (1, MA_Message (10, M, Stamp));
      Stand_X (200);
      Check (RA.Buffered = 1 and then not SI.Current.MA.Present,
             "buffer: an MA of the RBC in level 1 with level 2 announced is "
             & "stored, not used (4.8.3 [2], 4.8.5.1)");
      for I in 1 .. 3 loop
         Give_Radio_Message (1, MA_Message (10, M, Stamp));
         Stand_X (100);
      end loop;
      Check (RA.Buffered = 3,
             "buffer: three messages kept, the oldest replaced (4.8.5.1, "
             & "4.8.5.3)");
      Stored_0 := SI_Seen (SI.Info_MA, SI.Change_Stored);
      Run_X (45_000);
      Check (EVC_Levels.Level = L2 and then RA.Buffered = 0
             and then SI.Current.MA.Present,
             "buffer: the level 2 transition performed, the messages "
             & "released and accepted in level 2: the MA used (4.8.5.5)");
      --  the juridical record of the MAs stored at the release, each once
      --  (SUBSET-027: the stored information recorded)
      Check (SI_Seen (SI.Info_MA, SI.Change_Stored) = Stored_0 + 3,
             "buffer: the three MAs stored at the release recorded once "
             & "each; records" & Natural'Image
               (SI_Seen (SI.Info_MA, SI.Change_Stored) - Stored_0));

      Start_L2_Announced;
      Give_Radio_Message (1, MA_Message (10, M, Stamp));
      Stand_X (200);
      EVC_Radio.Set_State (1, EVC_Radio.Idle);
      Stand_X (200);
      Check (RA.Buffered = 0,
             "buffer: the session that gave the messages terminated, the "
             & "buffer deleted (4.8.5.4 c)");

      --  Level 0 in UN, level 2 announced by the group 10 at 700 m, an MA
      --  of the RBC kept; the group 11 at 300 m orders level 2 at its own
      --  location (D_LEVELTR 0): an order to the level already announced,
      --  not to a different one, so the set is kept (4.8.5.4 a)), released
      --  at the transition and used in level 2 (4.8.5.5, 4.8.5.6): FS
      Start_X;
      EVC_Core.Set_Mode_For_Test (M_UN, L0);
      Add_Group (Group (10, 100));
      Carry (Track_N, 0, Order_L2 (600));
      Add_Group (Group (11, 300));
      Carry (Track_N, 0, Order_L2 (0));
      Establish;
      Run_X (15_000);
      Give_Radio_Message (1, MA_Message (10, M, Stamp));
      Stand_X (200);
      Check (EVC_Levels.Level = L0 and then EVC_Levels.Announced
             and then RA.Buffered = 1,
             "buffer: in level 0 UN with level 2 announced, the MA of the "
             & "RBC kept (4.8.3 [2], 4.8.5.1)");
      Run_X (35_000);
      Check (EVC_Levels.Level = L2 and then RA.Buffered = 0
             and then SI.Current.MA.Present and then EVC_Core.Mode = M_FS,
             "buffer: an order to the announced level at distance 0 keeps "
             & "the set, released and used at the transition: FS "
             & "(4.8.5.4 a), 4.8.5.5, 4.8.5.6)");

      --  5.17.2.2 D5: the train category changed by the train interface
      --  (TIU input 13, bit 7) while moving in UN, an MA with its track
      --  description of the RBC kept for the level 2 transition: D7, not
      --  at standstill, S2 (the service brake); none kept: A1, no brake
      Start_X;
      EVC_Core.Set_Mode_For_Test (M_UN, L0);
      Add_Group (Group (10, 100));
      Carry (Track_N, 0, Order_L2 (600));
      Establish;
      EVC_Core.Handle_Input (TIU, (13, 0));
      Run_X (15_000);
      EVC_Core.Handle_Input (TIU, (13, 128 + 1));
      Run_X (16_000);
      Check (not EVC_Procedures.Any_SB (EVC_Procedures.Brake_Demand),
             "5.17.2.2 D3, D5: in UN with no MA of the RBC stored, A1 (no "
             & "brake)");
      Give_Radio_Message (1, MA_Message (10, M, Stamp));
      Run_X (20_000);
      EVC_Core.Handle_Input (TIU, (13, 128 + 2));
      Run_X (20_500);
      Check (RA.Buffered = 1 and then EVC_Core.Mode = M_UN
             and then EVC_Procedures.Any_SB (EVC_Procedures.Brake_Demand),
             "5.17.2.2 D3, D5, D7, S2: in UN with the MA and track "
             & "description of the RBC stored for the level 2 transition, "
             & "moving: the service brake");
   end Scenario_Transition_Buffer;

   --  SUBSET-076 4080300_02: level 0 in UN, the group 10 at 100 m
   --  announces level 2 at 700 m and gives a level crossing not protected
   --  (packet 88, Q_STOPLX 1) at 750 m, an MA of the RBC kept for the
   --  transition: 4.8.3, the row Level Crossing information from a
   --  balise, R [1] [2] in level 0: the LX kept for the transition
   --  (4.8.5.1), not taken; at the transition released and taken in
   --  level 2 (A there) with the MA: FS with the LX stored (4.8.5.5)
   procedure Scenario_L2_Balise_Buffer_LX is
      M  : constant T12.Packet_T := MA_Of ((300, 400), 600);
      LX : T88.Packet_T;

      function LX_Stored return Boolean is
        (for some I in 1 .. EVC_Track_Description.Max_LX =>
           EVC_Track_Description.LX_Item (I).Used);
   begin
      LX.Q_DIR := 1;
      LX.Q_SCALE := 1;
      LX.NID_LX := 3;
      LX.D_LX := 650;
      LX.L_LX := 20;
      LX.Q_LXSTATUS := 1;
      LX.Has_V_LX := True;
      LX.V_LX := 4;
      LX.Q_STOPLX := 1;
      LX.Has_L_STOPLX := True;
      LX.L_STOPLX := 30;
      Start_X;
      EVC_Core.Set_Mode_For_Test (M_UN, L0);
      Add_Group (Group (10, 100));
      Carry (Track_N, 0, Order_L2 (600));
      Carry (Track_N, 0, LX);
      Establish;
      Run_X (15_000);
      Give_Radio_Message (1, MA_Message (10, M, Stamp));
      Stand_X (200);
      Check (EVC_Levels.Level = L0 and then SI.Balise_Buffered = 1
             and then not LX_Stored,
             "buffer: in level 0 UN with level 2 announced, the group's "
             & "level crossing kept, not taken (4.8.3 [2], 4.8.5.1)");
      Run_X (72_000);
      Check (EVC_Levels.Level = L2 and then SI.Balise_Buffered = 0
             and then EVC_Core.Mode = M_FS and then LX_Stored,
             "buffer: the transition to level 2: the kept level crossing "
             & "released and taken with the RBC's MA (4.8.5.5)");
   end Scenario_L2_Balise_Buffer_LX;

   --  Level 0 UN, the group 10 at 100 m announces level 2 at 400 m. The
   --  RBC sends a level crossing NID_LX 7 (V_LX 20 km/h, LX_Message) and
   --  an MA, then the group 11 at 250 m gives the same NID_LX 7 with
   --  V_LX 40 km/h (4.8.3 [2]): three sets, radio, radio, balise.
   --  4.8.5.5: released in the sequence received, so the group's level
   --  crossing, the later, is the one stored in level 2 (released balise
   --  first, the RBC's would win). With a fourth set (a second MA after
   --  the group), 4.8.5.3: the oldest of the three, the RBC's level
   --  crossing, replaced, three sets in all
   procedure Scenario_Transition_Buffer_Order is
      M  : constant T12.Packet_T := MA_Of ((300, 400), 600);
      LX : T88.Packet_T;

      --  the level crossing 7 stored with the group's V_LX 40 km/h
      function Group_LX_Stored return Boolean is
        (for some I in 1 .. EVC_Track_Description.Max_LX =>
           EVC_Track_Description.LX_Item (I).Used
           and then Natural (EVC_Track_Description.LX_Item (I).Id) = 7
           and then EVC_Track_Description.LX_Item (I).Speed > 1000);

      procedure Run_Case (Fourth : Boolean) is
      begin
         Start_X;
         EVC_Core.Set_Mode_For_Test (M_UN, L0);
         Add_Group (Group (10, 100));
         Carry (Track_N, 0, Order_L2 (300));
         Add_Group (Group (11, 250));
         Carry (Track_N, 0, LX);
         Establish;
         Run_X (15_000);
         Give_Radio_Message (1, LX_Message (10, 500));
         Stand_X (200);
         Give_Radio_Message (1, MA_Message (10, M, Stamp));
         Stand_X (200);
         Run_X (30_000);
         if Fourth then
            Give_Radio_Message (1, MA_Message (11, M, Stamp));
            Stand_X (200);
            Check (EVC_Levels.Level = L0 and then SI.Balise_Buffered = 1
                   and then RA.Buffered = 2,
                   "buffer order: a fourth set replaces the oldest of the "
                   & "three, the RBC's level crossing (4.8.5.1, 4.8.5.3)");
         else
            Check (EVC_Levels.Level = L0 and then SI.Balise_Buffered = 1
                   and then RA.Buffered = 2,
                   "buffer order: two radio sets and a balise set kept "
                   & "for the transition (4.8.5.1)");
         end if;
         Run_X (45_000);
         Check (EVC_Levels.Level = L2 and then SI.Balise_Buffered = 0
                and then RA.Buffered = 0 and then Group_LX_Stored,
                "buffer order: at the transition the sets released in the "
                & "order received, the group's level crossing, the later, "
                & "stored (4.8.5.5)"
                & (if Fourth then ", the fourth set given" else ""));
      end Run_Case;
   begin
      LX.Q_DIR := 1;
      LX.Q_SCALE := 1;
      LX.NID_LX := 7;
      LX.D_LX := 400;
      LX.L_LX := 20;
      LX.Q_LXSTATUS := 1;
      LX.Has_V_LX := True;
      LX.V_LX := 8;
      LX.Q_STOPLX := 1;
      LX.Has_L_STOPLX := True;
      LX.L_STOPLX := 30;
      Run_Case (Fourth => False);
      Run_Case (Fourth => True);
   end Scenario_Transition_Buffer_Order;

   --  4.8.3, the rows of the axle load speed profile and the permitted
   --  braking distance from the RBC: R [2] in level 1, the message 24
   --  kept in the transition buffer when level 2 is announced and taken
   --  at the transition (A [3] in level 2)
   procedure Scenario_PBD_By_Radio_Buffered is
   begin
      Start_X;
      EVC_Core.Set_Mode_For_Test (M_FS, L1);
      Add_Group (Group (10, 100));
      Establish;
      Run_X (15_000);
      Give_Radio_Message (1, PBD_Message (10, 500));
      Stand_X (200);
      Check (RA.Buffered = 0 and then EVC_Track_Description.PBD.Count = 0,
             "PBD by radio: rejected in level 1 without level 2 announced "
             & "(4.8.3, R [2])");
      Start_L2_Announced;
      Give_Radio_Message (1, PBD_Message (10, 500));
      Stand_X (200);
      Check (RA.Buffered = 1 and then EVC_Track_Description.PBD.Count = 0,
             "PBD by radio: kept in the transition buffer in level 1 with "
             & "level 2 announced, not used (4.8.3 [2], 4.8.5.1)");
      Run_X (45_000);
      Check (EVC_Levels.Level = L2 and then RA.Buffered = 0
             and then EVC_Track_Description.PBD.Count = 1,
             "PBD by radio: released at the level 2 transition and taken "
             & "(4.8.5.5, 4.8.3 A [3])");
   end Scenario_PBD_By_Radio_Buffered;

   --  4.8.5.1 to 4.8.5.6: general messages with packets on the rows R [2]
   --  received in level 1 with level 2 announced are sets of information
   --  of the transition buffer: three kept, the oldest replaced, nothing
   --  used before the transition, released in the order received at it;
   --  4.8.5.4 a): an order to another level deletes them
   procedure Scenario_Buffer_Three_Sets is
   begin
      Start_L2_Announced;
      Give_Radio_Message (1, Adhesion_Message (10, 1500));
      Stand_X (100);
      Give_Radio_Message (1, TC_Message (10, 1500));
      Stand_X (100);
      Give_Radio_Message (1, LX_Message (10, 1500));
      Stand_X (100);
      Check (RA.Buffered = 3 and then SI.Current.Adhesion.Count = 0
             and then EVC_Track_Conditions.Conditions.Count = 0
             and then not LX_Stored,
             "three sets: three general messages with R [2] packets kept in "
             & "the transition buffer, none used (4.8.5.1, 4.8.5.6)");
      Give_Radio_Message (1, PBD_Message (10, 500));
      Stand_X (100);
      Check (RA.Buffered = 3 and then EVC_Track_Description.PBD.Count = 0,
             "three sets: a fourth replaces the oldest (4.8.5.3)");
      Run_X (45_000);
      Check (EVC_Levels.Level = L2 and then RA.Buffered = 0,
             "three sets: released at the level 2 transition (4.8.5.5)");
      Check (SI.Current.Adhesion.Count = 0,
             "three sets: the replaced one not taken (4.8.5.3)");
      Check (EVC_Track_Conditions.Conditions.Count = 1,
             "three sets: the track condition taken (4.8.5.5)");
      Check (LX_Stored,
             "three sets: the level crossing taken (4.8.5.5)");
      Check (EVC_Track_Description.PBD.Count = 1,
             "three sets: the permitted braking distance taken (4.8.5.5)");

      Start_L2_Announced;
      Give_Radio_Message (1, TC_Message (10, 1500));
      Stand_X (100);
      Check (RA.Buffered = 1, "three sets: one set kept (4.8.5.1)");
      Add_Group (Group (11, 300));
      declare
         P : TP41.Packet_T := Order_L2 (2000);
      begin
         P.M_LEVELTR := ETCS_Variables.M_LEVELTR_Level_0;
         Carry (Track_N, 0, P);
      end;
      Run_X (35_000);

      Check (EVC_Levels.Announced
             and then EVC_Levels.Announced_Level = L0
             and then RA.Buffered = 0
             and then EVC_Track_Conditions.Conditions.Count = 0,
             "three sets: an order to level 0 replaces the one to level 2, "
             & "the sets deleted (4.8.5.4 a)");
   end Scenario_Buffer_Three_Sets;

   --  Message 24 referring to the group NID_BG with a fixed text from the
   --  group on, 1000 m long (packet 74), and a geographical position of
   --  the group (packet 79, 42 km)
   function Text_Geo_Message (NID_BG : Natural) return Byte_Array is
      W  : Writer_T;
      V  : ETCS_Message.Value_Array := (others => 0);
      OK : Boolean;
      P  : ETCS_Track_Packets.P74.Packet_T;
      G  : ETCS_Track_Packets.P79.Packet_T;
   begin
      V (3) := Unsigned_64 (Stamp);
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
      P.Q_TEXTCONFIRM := 0;
      ETCS_Track_Packets.P74.Encode (P, W, OK);
      Check (OK, "own units: packet 74 encoded");
      G.Q_DIR := 1;
      G.Q_SCALE := 1;
      G.Q_NEWCOUNTRY := 1;
      G.Has_NID_C := True;
      G.NID_C := 123;
      G.NID_BG := ETCS_Variables.NID_BG_T (NID_BG);
      G.D_POSOFF := 0;
      G.Q_MPOSITION := 1;
      G.M_POSITION := 42_000;
      ETCS_Track_Packets.P79.Encode (G, W, OK);
      Check (OK, "own units: packet 79 encoded");
      return Message_Bytes (W);
   end Text_Geo_Message;

   --  4.8.3, From RBC: R [2] outside level 2 for the packets a general
   --  message hands to their own units (here a fixed text and a
   --  geographical position): rejected in level 1, kept with the message
   --  in the transition buffer when level 2 is announced and taken at
   --  the transition (4.8.5.5)
   procedure Scenario_Own_Units_Stored is
   begin
      Start_X;
      EVC_Core.Set_Mode_For_Test (M_FS, L1);
      Add_Group (Group (10, 100));
      Establish;
      Run_X (15_000);
      Give_Radio_Message (1, Text_Geo_Message (10));
      Stand_X (200);
      Check (RA.Buffered = 0 and then EVC_Text_Messages.Displayed = 0
             and then not EVC_Position.Geo_Known,
             "own units: a text and a geographical position by radio "
             & "rejected in level 1 without level 2 announced (4.8.3 R [2])");
      Start_L2_Announced;
      Give_Radio_Message (1, Text_Geo_Message (10));
      Stand_X (200);
      Check (RA.Buffered = 1 and then EVC_Text_Messages.Displayed = 0
             and then not EVC_Position.Geo_Known,
             "own units: kept with their message in the transition buffer, "
             & "not used (4.8.3 [2], 4.8.5.1, 4.8.5.6)");
      Run_X (45_000);
      Check (EVC_Levels.Level = L2 and then RA.Buffered = 0
             and then EVC_Text_Messages.Displayed = 1
             and then EVC_Position.Geo_Known,
             "own units: the text and the geographical position taken at "
             & "the level 2 transition (4.8.5.5)");
   end Scenario_Own_Units_Stored;

   --  Message 24 referring to the group NID_BG with a fixed text from
   --  D metres beyond the group on, L metres long (packet 74), its only
   --  start sub-condition the location; Confirm its Q_TEXTCONFIRM;
   --  Start_Mode (M_MODETEXTDISPLAY, 15 none) a second start
   --  sub-condition, one of the two enough (Q_TEXTDISPLAY 0); T_S its
   --  display time (T_TEXTDISPLAY, 1023 none)
   function Text_At_Message (NID_BG, D : Natural; L : Natural := 1000;
                             Confirm : Natural := 0;
                             Start_Mode : Natural := 15;
                             T_S : Natural := 1023)
                             return Byte_Array is
      W  : Writer_T;
      V  : ETCS_Message.Value_Array := (others => 0);
      OK : Boolean;
      P  : ETCS_Track_Packets.P74.Packet_T;
   begin
      V (3) := Unsigned_64 (Stamp);
      V (5) := 123;
      V (6) := Unsigned_64 (NID_BG);
      Start_Message (W, MCat.Track_M24, V);
      P.Q_DIR := 2;
      P.Q_SCALE := 1;
      P.Q_TEXT := 1;
      P.D_TEXTDISPLAY := ETCS_Variables.D_TEXTDISPLAY_T (D);
      P.L_TEXTDISPLAY := ETCS_Variables.L_TEXTDISPLAY_T (L);
      P.Q_TEXTDISPLAY := 0;
      P.T_TEXTDISPLAY := ETCS_Variables.T_TEXTDISPLAY_T (T_S);
      P.M_MODETEXTDISPLAY :=
        ETCS_Variables.M_MODETEXTDISPLAY_T (Start_Mode);
      P.M_LEVELTEXTDISPLAY := 4;
      P.M_MODETEXTDISPLAY_2 := 15;
      P.M_LEVELTEXTDISPLAY_2 := 4;
      P.Q_TEXTCONFIRM := ETCS_Variables.Q_TEXTCONFIRM_T (Confirm);
      P.Has_Q_CONFTEXTDISPLAY := Confirm /= 0;
      ETCS_Track_Packets.P74.Encode (P, W, OK);
      Check (OK, "texts shortened: packet 74 encoded");
      return Message_Bytes (W);
   end Text_At_Message;

   --  A.3.4.1.3 [8], situation b) of A.3.4.1.2: the MA of the RBC
   --  to 800 m shortened to 400 m, the train at 120 m. Of the two texts
   --  stored before (from 300 m and from 700 m, the group at 100 m), the
   --  one starting beyond the new SvL is deleted, the other kept: shown
   --  at 300 m, and alone at 750 m once the MA is extended again
   procedure Scenario_Text_Shortening is
   begin
      Start_L2;
      Run_X (11_000);
      Give_Radio_Message (1, MA_Message (10, MA_Of ((300, 400)), Stamp));
      Stand_X (100);
      Give_Radio_Message (1, Text_At_Message (10, 200));
      Stand_X (100);
      Give_Radio_Message (1, Text_At_Message (10, 600));
      Run_X (12_000);
      Check (SI.Current.MA.EOA = 80_000
             and then EVC_Text_Messages.Displayed = 0,
             "texts shortened: the MA to 800 m, two texts stored, none "
             & "shown yet");
      Give_Radio_Message (1, MA_Message (10, MA_Of ((200, 100)), Stamp));
      Stand_X (100);
      Check (SI.Current.MA.EOA = 40_000,
             "texts shortened: the MA shortened to 400 m");
      Run_X (35_000);
      Check (EVC_Text_Messages.Displayed = 1,
             "texts shortened: the text from 300 m, before the new SvL, "
             & "kept and shown (A.3.4.1.3 [8])");
      Give_Radio_Message (1, MA_Message (10, MA_Of ((300, 400)), Stamp));
      Stand_X (100);
      Run_X (75_000);
      Check (SI.Current.MA.EOA = 80_000
             and then EVC_Text_Messages.Displayed = 1,
             "texts shortened: the text from 700 m, beyond the new SvL, "
             & "deleted by the shortening: not shown at 750 m (A.3.4.1.3 "
             & "[8])");
   end Scenario_Text_Shortening;

   --  The text from 300 m (the group 10 at 100 m) shown when the train's
   --  estimated front end passes its start; the train then rolls back
   --  1.5 m, in rear of the start (within D_NVROLL, no trip), and comes
   --  forward over it again
   procedure Scenario_Text_Roll_Back is
      M : Natural := 0;
      X : Integer_64;
      --  50 cm a cycle to To, the texts' records of the cycles counted
      procedure Go_To (To : Integer_64) is
      begin
         while Train_Cm /= To loop
            Run_X ((if To > Train_Cm then Train_Cm + 50 else Train_Cm - 50),
                   50);
            M := M + EVC_Text_Messages.Event_Count;
         end loop;
      end Go_To;
   begin
      Start_L2;
      Run_X (11_000);
      Give_Radio_Message (1, MA_Message (10, MA_Of ((300, 400)), Stamp));
      Stand_X (100);
      Give_Radio_Message (1, Text_At_Message (10, 200));
      Stand_X (100);
      Run_X (29_000);
      while EVC_Text_Messages.Displayed = 0 and then Train_Cm < 32_000 loop
         Run_X (Train_Cm + 50, 50);
      end loop;
      X := Train_Cm;
      Check (EVC_Text_Messages.Displayed = 1,
             "text roll back: shown at its start, at" & X'Image);
      Go_To (X - 150);
      Check (EVC_Text_Messages.Displayed = 1
             and then EVC_Core.Mode = EVC_Modes.M_FS and then M = 0,
             "text roll back: 1.5 m in rear of its start, still shown, "
             & "not reverted (A.3.5.1 3rd bullet), got"
             & EVC_Text_Messages.Displayed'Image & " "
             & EVC_Core.Mode'Image & M'Image);
      Go_To (X + 500);
      Check (EVC_Text_Messages.Displayed = 1 and then M = 0,
             "text roll back: forward over the start again, not shown a "
             & "second time, no record of the texts (A.3.5.1 3rd bullet), "
             & "got" & M'Image);
   end Scenario_Text_Roll_Back;

   --  The text from 300 to 400 m (the group 10 at 100 m) ended when the
   --  train's estimated front end passes its end (3.12.3.4.3, location);
   --  the train then rolls back 1.5 m, in rear of the end, and comes
   --  forward over it again
   procedure Scenario_Text_Stop_Roll_Back is
      M : Natural := 0;
      X : Integer_64;
      --  50 cm a cycle to To, the texts' records and the cycles with a
      --  text shown counted
      procedure Go_To (To : Integer_64) is
      begin
         while Train_Cm /= To loop
            Run_X ((if To > Train_Cm then Train_Cm + 50 else Train_Cm - 50),
                   50);
            M := M + EVC_Text_Messages.Event_Count
              + EVC_Text_Messages.Displayed;
         end loop;
      end Go_To;
   begin
      Start_L2;
      Run_X (11_000);
      Give_Radio_Message (1, MA_Message (10, MA_Of ((300, 400)), Stamp));
      Stand_X (100);
      Give_Radio_Message (1, Text_At_Message (10, 200, L => 100));
      Stand_X (100);
      Run_X (31_000);
      Check (EVC_Text_Messages.Displayed = 1,
             "text stop roll back: shown after its start");
      while EVC_Text_Messages.Displayed = 1 and then Train_Cm < 42_000 loop
         Run_X (Train_Cm + 50, 50);
      end loop;
      X := Train_Cm;
      Check (EVC_Text_Messages.Displayed = 0 and then X > 39_000,
             "text stop roll back: ended at its end, at" & X'Image);
      Go_To (X - 150);
      Check (EVC_Text_Messages.Displayed = 0
             and then EVC_Core.Mode = EVC_Modes.M_FS and then M = 0,
             "text stop roll back: 1.5 m in rear of its end, not shown again "
             & "(A.3.5.1 3rd bullet), got " & EVC_Core.Mode'Image & M'Image);
      Go_To (X + 500);
      Check (EVC_Text_Messages.Displayed = 0 and then M = 0,
             "text stop roll back: forward over the end again, not shown, "
             & "no record of the texts (A.3.5.1 3rd bullet), got" & M'Image);
   end Scenario_Text_Stop_Roll_Back;

   --  Message 24 referred to the group Ref of country 123, its packet 5
   --  linking the group Id at D_LINK metres (accuracy 10 m, reaction R)
   function Linking_Message (Ref, Id, D_LINK : Natural;
                             R : ETCS_Variables.Q_LINKREACTION_T)
     return Byte_Array
   is
      W  : Writer_T;
      V  : ETCS_Message.Value_Array := (others => 0);
      P  : ETCS_Track_Packets.P5.Packet_T;
      OK : Boolean;
   begin
      V (3) := Unsigned_64 (Stamp);
      V (5) := 123;
      V (6) := Unsigned_64 (Ref);
      Start_Message (W, MCat.Track_M24, V);
      P.Q_DIR := 1;
      P.Q_SCALE := 1;
      P.D_LINK := ETCS_Variables.D_LINK_T (D_LINK);
      P.NID_BG := ETCS_Variables.NID_BG_T (Id);
      P.Q_LINKORIENTATION := 1;
      P.Q_LINKREACTION := R;
      P.Q_LOCACC := 10;
      ETCS_Track_Packets.P5.Encode (P, W, OK);
      Check (OK, "released linking: packet 5 encoded");
      return Message_Bytes (W);
   end Linking_Message;

   --  4.8.3 Linking From RBC (R [2] outside level 2), 4.8.5.5: the
   --  linking of a message 24 received in level 1 with level 2 announced
   --  is kept with its set in the transition buffer, not used; released
   --  at the transition, it is in force: the linked group read inside its
   --  window becomes the LRBG; missing, its window passed, the reaction
   --  of Q_LINKREACTION (3.16.2.3) is requested
   procedure Scenario_Released_Linking is
      use type ETCS_Variables.NID_BG_T;
   begin
      Start_L2_Announced;
      Give_Radio_Message (1, Linking_Message (10, 12, 600, 2));
      Stand_X (200);
      Check (RA.Buffered = 1 and then not EVC_Position.Linking.Stored,
             "released linking: kept with its message in the transition "
             & "buffer, not used in level 1 (4.8.3 [2], 4.8.5.1)");
      Run_X (45_000);
      Check (EVC_Levels.Level = L2 and then RA.Buffered = 0
               and then EVC_Position.LRBG.Id.NID_BG = 10
               and then EVC_Position.Linking.Stored
               and then EVC_Position.Linking.Count = 1
               and then EVC_Position.Linking.Links (1).Id.NID_BG = 12
               and then EVC_Position.Linking.Links (1).D = 60_000
               and then EVC_Position.Linking.Expected = 1
               and then EVC_Linking.Checked (EVC_Position.Linking),
             "released linking: taken at the level 2 transition from the "
             & "LRBG, the window of group 12 supervised (4.8.5.5)");
      Add_Group (Group (12, 690));
      Run_X (75_000);
      Check (EVC_Position.LRBG.Id.NID_BG = 12
               and then EVC_Position.Linking.Expected = 2
               and then not EVC_Position.Linking_Reaction_Requested,
             "released linking: group 12 read inside its window, the LRBG");

      Start_L2_Announced;
      Give_Radio_Message (1, Linking_Message (10, 12, 600, 1));
      Stand_X (200);
      Run_X (45_000);
      Check (EVC_Levels.Level = L2 and then EVC_Position.Linking.Stored
               and then not EVC_Position.Linking_Reaction_Requested,
             "released linking: in force after the transition, no reaction "
             & "before the window");
      Run_X (75_000);
      Check (EVC_Position.Linking_Reaction_Requested,
             "released linking: group 12 missing, its window passed: the "
             & "reaction of the linking requested (3.16.2.3)");
   end Scenario_Released_Linking;

   --  5.4.3.2 D15, S11, S20, S21: in SB, the driver's Start in level 2
   --  requests the MA once the RBC acknowledged the Train Data (3.18.3.4)
   procedure Scenario_Start_After_Ack is
   begin
      Start_X;
      EVC_Core.Set_Mode_For_Test (M_SB, L2);
      Add_Group (Group (10, 100));
      EVC_Radio.Set_Peer (1, (NID_C => 123, NID_RBC => 1), 0);
      EVC_Radio.Set_State (1, EVC_Radio.Established);
      EVC_Radio.Set_Version (1, 48);
      EVC_Radio.Set_Roles (1, EVC_Radio.No_Session);
      Stand_X (200);
      Input (DMI, (16#40#, 3, 0, 0, 0, 5, 0, 0));
      Check (not Wait_Request (1000) and then RA.MA_Request_Reasons = 0,
             "start: in SB, Start before the Train Data are acknowledged "
             & "requests no MA (5.4.3.2 D15, S11)");
      Ack_Train_Data;
      Check (RA.MA_Requests_Sent = 1 and then RA.MA_Request_Reasons = 1,
             "start: the Train Data acknowledged, the MA requested with "
             & "the reason Start (5.4.3.2 S20, S21; 3.8.2.3.1)");
   end Scenario_Start_After_Ack;

   --  NID_BG of the packet 9 of the message 132 among the RTM outputs of
   --  the last Take; -1 when there is none
   function Request_LTR return Integer is
      M  : ETCS_Message.Message_T;
      S  : ETCS_Message.Status_T;
      R  : ETCS_Bits.Reader (ETCS_Bits.Max_Bytes);
      P  : ETCS_Train_Packets.P9.Packet_T;
      OK : Boolean;
      use type ETCS_Message.Status_T;
      use type ETCS_Catalogue.Packet_Kind_T;
   begin
      for N in 1 .. Radio_Outputs loop
         Decode_Radio_Message (N, M, S);
         if S = ETCS_Message.Accepted and then M.Kind = MCat.Train_M132
         then
            for I in 1 .. M.Count loop
               if M.Index (I).Kind = ETCS_Catalogue.Train_P9 then
                  ETCS_Message.Open_Packet (M, I, R);
                  ETCS_Train_Packets.P9.Decode (R, P, OK);
                  return (if OK then Integer (P.NID_BG) else -2);
               end if;
            end loop;
         end if;
      end loop;
      return -1;
   end Request_LTR;

   --  Level 1 in FS, the session established, a group 10 at 100 m (with
   --  the order to level 2 at 400 m when Announce), then a group 11 at
   --  200 m with packet 90 naming the group 44 of country 123
   procedure Start_TAF (Announce : Boolean) is
      W  : Writer_T;
      OK : Boolean;
   begin
      Start_X;
      EVC_Core.Set_Mode_For_Test (M_FS, L1);
      Add_Group (Group (10, 100));
      if Announce then
         Carry (Track_N, 0, Order_L2 (300));
      end if;
      Add_Group (Group (11, 200));
      ETCS_Track_Packets.P90.Encode
        ((Q_DIR => 1, Q_NEWCOUNTRY => 1, Has_NID_C => True, NID_C => 123,
          NID_BG => 44, others => <>), W, OK);
      Finish_Carry (Track_N, 0, W, OK);
      Establish;
      Run_X (15_000);
   end Start_TAF;

   procedure Scenario_TAF_Up_To_L2 is
      Got : Boolean := False;
   begin
      Start_TAF (Announce => True);
      Check (RA.MA_Request_Reasons = 0,
             "track ahead free: no request before the group");
      for I in 1 .. 20 loop
         Step_X (1000);
         if RA.MA_Requests_Sent > 0 then
            Got := True;
            exit;
         end if;
      end loop;
      Check (Got and then Request_Reason = 16 and then Request_LTR = 44,
             "track ahead free: message 132 with reason 16 and packet 9 of "
             & "the group 44 in level 1 (3.8.2.4.1, 3.8.2.4.2, 3.8.2.1.1 e)");
      Check (not Wait_Request (5_000) and then RA.MA_Requests_Sent = 1
             and then RA.MA_Request_Reasons = 0,
             "track ahead free: one request only (3.8.2.4.3)");
      --  4.8.3 [9]: without a level 2 transition order rejected
      Start_TAF (Announce => False);
      Run_X (25_000);
      Check (not Wait_Request (2_000) and then RA.MA_Requests_Sent = 0,
             "track ahead free: rejected without level 2 announced "
             & "(4.8.3 [9])");
   end Scenario_TAF_Up_To_L2;

   --  Message 34 referring to the group 10 of country 123: the display
   --  from Begin_M to Begin_M + Len_M metres beyond it
   function TAF_Message (Begin_M, Len_M : Natural) return Byte_Array is
      V : ETCS_Message.Value_Array := (others => 0);
   begin
      V (3) := Unsigned_64 (Stamp);
      V (5) := 123;
      V (6) := 10;
      V (7) := 1;
      V (9) := 1;
      V (10) := Unsigned_64 (Begin_M);
      V (11) := Unsigned_64 (Len_M);
      return Message_Of (MCat.Track_M34, V);
   end TAF_Message;

   --  The message 149 among the RTM outputs of the last Take
   function Has_149 return Boolean is
     (for some N in 1 .. Radio_Outputs =>
        not Radio_Output (N).Request and then Radio_Output (N).Kind = 149);

   --  3.15.5, messages 34 and 149: the track ahead free request
   procedure Scenario_Track_Ahead_Free is
      Sent : Boolean := False;
   begin
      Start_L2;
      Run_X (15_000);
      Give_Radio_Message (1, TAF_Message (200, 100));
      Stand_X (200);
      Check (not RA.TAF_Stored,
             "TAF: a request in FS rejected (4.8.4 'Track Ahead Free "
             & "Request', FS: R)");

      EVC_Core.Set_Mode_For_Test (M_SR, L2);
      Stand_X (200);
      Give_Radio_Message (1, TAF_Message (200, 100));
      Stand_X (200);
      Check (RA.TAF_Stored and then not RA.TAF_Shown,
             "TAF: the request in SR stored, not shown before its "
             & "beginning (3.15.5.2 a)");
      Run_X (32_000);
      Check (RA.TAF_Shown
             and then Byte_At (Find_DMI (EVC_DMI_Port.MSG_MODE_LEVEL), 12)
                      = 1,
             "TAF: shown to the driver from its beginning (3.15.5.2 a, "
             & "MSG_MODE_LEVEL taf)");
      Input (DMI, (16#40#, 3, 0, 0, 0, 0, 0, 0));
      for I in 1 .. 3 loop
         Stand_X (100);
         Sent := Sent or else Has_149;
      end loop;
      Check (Sent and then RA.TAF_Granted = 1 and then not RA.TAF_Shown
             and then not RA.TAF_Stored,
             "TAF: the driver's acknowledgement ends the display, message "
             & "149 to the RBC (3.15.5.3, 3.15.5.4)");

      Give_Radio_Message (1, TAF_Message (0, 50));
      Stand_X (200);
      Check (RA.TAF_Shown, "TAF: a new request replaces the stored one, "
             & "shown at once (3.15.5.6)");
      Run_X (45_000);
      Check (not RA.TAF_Shown and then not RA.TAF_Stored
             and then RA.TAF_Granted = 1,
             "TAF: passed its end unanswered, the request ends without "
             & "consequence (3.15.5.2 b, 3.15.5.5)");
   end Scenario_Track_Ahead_Free;

   --  A.3.5.1 9th bullet: the track ahead free request (message 34, its
   --  display from 200 m to 300 m beyond the group 10, 3.15.5.2) in SR;
   --  the train, 50 cm a cycle, rolls back 1.5 m in rear of the location
   --  where the request is shown and comes forward 5 m: shown in every
   --  cycle, never withdrawn; past its end, the same roll back does not
   --  show it again
   procedure Scenario_TAF_Roll_Back is
      X      : Integer_64;
      Kept   : Boolean := True;
      Again  : Boolean := False;

      --  50 cm a cycle to To, the request shown (Shown) in every cycle
      --  or never
      procedure Go_To (To : Integer_64; Shown : Boolean) is
      begin
         while Train_Cm /= To loop
            Run_X ((if To > Train_Cm then Train_Cm + 50 else Train_Cm - 50),
                   50);
            if Shown then
               Kept := Kept and then RA.TAF_Shown;
            else
               Again := Again or else RA.TAF_Shown;
            end if;
         end loop;
      end Go_To;
   begin
      Start_L2;
      Run_X (15_000);
      EVC_Core.Set_Mode_For_Test (M_SR, L2);
      Stand_X (200);
      Give_Radio_Message (1, TAF_Message (200, 100));
      Stand_X (200);
      while not RA.TAF_Shown and then Train_Cm < 35_000 loop
         Run_X (Train_Cm + 50, 50);
      end loop;
      X := Train_Cm;
      Check (RA.TAF_Shown, "TAF roll back: shown from its beginning "
             & "(3.15.5.2 a), at" & X'Image);
      Go_To (X - 150, Shown => True);
      Go_To (X + 500, Shown => True);
      Check (Kept and then RA.TAF_Stored,
             "TAF roll back: 1.5 m in rear of its beginning and forward "
             & "again, shown in every cycle, neither withdrawn nor shown a "
             & "second time (A.3.5.1 9th bullet)");
      while RA.TAF_Shown and then Train_Cm < 45_000 loop
         Run_X (Train_Cm + 50, 50);
      end loop;
      X := Train_Cm;
      Check (not RA.TAF_Shown, "TAF roll back: ended at its end "
             & "(3.15.5.2 b), at" & X'Image);
      Go_To (X - 150, Shown => False);
      Go_To (X + 500, Shown => False);
      Check (not Again and then RA.TAF_Granted = 0,
             "TAF roll back: 1.5 m in rear of its end and forward again, "
             & "not shown again (A.3.5.1 9th bullet)");
   end Scenario_TAF_Roll_Back;

   --  Message 24 referring to the group NID_BG with packet 64, the
   --  inhibition of revocable TSRs from balises in level 2
   function Inhibition_Message
     (NID_BG : Natural;
      Q_DIR  : ETCS_Variables.Q_DIR_T := 1) return Byte_Array
   is
      W  : Writer_T;
      V  : ETCS_Message.Value_Array := (others => 0);
      P  : T64.Packet_T;
      OK : Boolean;
   begin
      V (3) := Unsigned_64 (Stamp);
      V (5) := 123;
      V (6) := Unsigned_64 (NID_BG);
      Start_Message (W, MCat.Track_M24, V);
      P.Q_DIR := Q_DIR;
      T64.Encode (P, W, OK);
      Check (OK, "authority: packet 64 encoded");
      return Message_Bytes (W);
   end Inhibition_Message;

   procedure Scenario_TSR_Inhibition is
      --  a TSR of 40 km/h D_M m beyond its group over 50 m, identity Id
      --  (255: non revocable)
      function TSR_At (Id : Natural; D_M : Natural) return T65.Packet_T is
         P : T65.Packet_T;
      begin
         P.Q_DIR := 1;
         P.Q_SCALE := 1;
         P.NID_TSR := ETCS_Variables.NID_TSR_T (Id);
         P.D_TSR := ETCS_Variables.D_TSR_T (D_M);
         P.L_TSR := 50;
         P.Q_FRONT := 1;
         P.V_TSR := 8;
         return P;
      end TSR_At;
   begin
      Check (not EVC_Radio_Info.TSR_Inhibited,
             "TSR inhibition: none stored at the start");
      Start_L2;
      Add_Group (Group (20, 200));
      Add_Group (Group (30, 400));
      Carry (2, 0, TSR_At (5, 50));
      Carry (2, 0, TSR_At (255, 80));
      Carry (3, 0, TSR_At (6, 50));
      Run_X (11_000);
      Give_Radio_Message (1, Inhibition_Message (10));
      Stand_X (200);
      Check (EVC_Radio_Info.TSR_Inhibited,
             "TSR inhibition: packet 64 of message 24 in level 2 stored "
             & "(3.11.5.12, 3.11.5.13, 4.8.3 A in level 2)");
      Run_X (21_000);
      Check (EVC_Track_Description.TSR_Count = 1,
             "TSR inhibition: of the group read in level 2 the revocable "
             & "TSR rejected, the non revocable one (NID_TSR 255) taken "
             & "(4.8.3 [8], 3.11.5.13); TSRs"
             & Natural'Image (EVC_Track_Description.TSR_Count));
      EVC_Core.Set_Mode_For_Test (Legacy_Mode, L1);
      Stand_X (200);
      Check (not EVC_Radio_Info.TSR_Inhibited,
             "TSR inhibition: deleted on entering level 1 (4.9.1.3.1)");
      Run_X (41_000);
      Check (EVC_Track_Description.TSR_Count = 2,
             "TSR inhibition: deleted, the next group's revocable TSR "
             & "taken (4.9.1.3.1); TSRs"
             & Natural'Image (EVC_Track_Description.TSR_Count));
      --  3.11.5.14 a): the session with the RBC that ordered it ends
      Start_L2;
      Run_X (11_000);
      Give_Radio_Message (1, Inhibition_Message (10));
      Stand_X (200);
      Check (EVC_Radio_Info.TSR_Inhibited,
             "TSR inhibition: stored again in level 2");
      EVC_Core.Set_Mode_For_Test (M_SR, L2);
      Stand_X (200);
      Check (not EVC_Radio_Info.TSR_Inhibited,
             "TSR inhibition: deleted on entering SR (4.10.1.3, its row "
             & "of the table)");
      EVC_Core.Set_Mode_For_Test (Legacy_Mode, L2);
      Stand_X (200);
      Give_Radio_Message (1, Inhibition_Message (10));
      Stand_X (200);
      Check (EVC_Radio_Info.TSR_Inhibited,
             "TSR inhibition: stored again in FS, kept on entering FS "
             & "(4.10.1.3: U)");
      EVC_Radio.Set_State (1, EVC_Radio.Idle);
      Stand_X (200);
      Check (not EVC_Radio_Info.TSR_Inhibited,
             "TSR inhibition: deleted when the session with the RBC that "
             & "ordered it is terminated (3.11.5.14 a)");
      --  4.8.3, From RBC: R [2] in level 1
      Start_X;
      Establish;
      Give_Radio_Message (1, Inhibition_Message (10));
      Stand_X (200);
      Check (not EVC_Radio_Info.TSR_Inhibited,
             "TSR inhibition: packet 64 not taken in level 1 (4.8.3 R [2])");
      --  3.6.3.1.3: packet 64 valid for the reverse direction of the
      --  LRBG only is not for this train; both directions is
      Start_L2;
      Run_X (11_000);
      Give_Radio_Message (1, Inhibition_Message (10, Q_DIR => 0));
      Stand_X (200);
      Check (not EVC_Radio_Info.TSR_Inhibited,
             "TSR inhibition: packet 64 with Q_DIR reverse not taken "
             & "(3.6.3.1.3, 7.5.1.103)");
      Give_Radio_Message (1, Inhibition_Message (10, Q_DIR => 2));
      Stand_X (200);
      Check (EVC_Radio_Info.TSR_Inhibited,
             "TSR inhibition: packet 64 valid for both directions taken "
             & "(3.6.3.1.3)");
   end Scenario_TSR_Inhibition;

   --  Message 24 referring to the group NID_BG with packet 131, the order
   --  to switch to the RBC NID_RBC D_M metres beyond the group
   function Transition_Message (NID_BG, D_M, NID_RBC : Natural)
     return Byte_Array
   is
      W  : Writer_T;
      V  : ETCS_Message.Value_Array := (others => 0);
      OK : Boolean;
   begin
      V (3) := Unsigned_64 (Stamp);
      V (5) := 123;
      V (6) := Unsigned_64 (NID_BG);
      Start_Message (W, MCat.Track_M24, V);
      ETCS_Track_Packets.P131.Encode
        ((NID_PACKET     => 131,
          Q_DIR          => 2,
          L_PACKET       => 0,
          Q_SCALE        => 1,
          D_RBCTR        => ETCS_Variables.D_RBCTR_T (D_M),
          NID_C          => 123,
          NID_RBC        => ETCS_Variables.NID_RBC_T (NID_RBC),
          NID_RADIO      => 16#0077#,
          Q_SLEEPSESSION => 0), W, OK);
      Check (OK, "authority: packet 131 encoded");
      return Message_Bytes (W);
   end Transition_Message;

   procedure Scenario_TSR_Inhibition_Border is
      --  a revocable TSR of 40 km/h 50 m beyond its group over 50 m
      function Revocable return T65.Packet_T is
         P : T65.Packet_T;
      begin
         P.Q_DIR := 1;
         P.Q_SCALE := 1;
         P.NID_TSR := 7;
         P.D_TSR := 50;
         P.L_TSR := 50;
         P.Q_FRONT := 1;
         P.V_TSR := 8;
         return P;
      end Revocable;
   begin
      Start_L2;
      Add_Group (Group (20, 200));
      Add_Group (Group (40, 400));
      Carry (2, 0, Revocable);
      Carry (3, 0, Revocable);
      Run_X (11_000);
      --  the order to switch to the RBC 400 at the border 200 m beyond the
      --  group 10 (at 300 m), then the inhibition by the RBC 1
      Give_Radio_Message (1, Transition_Message (10, 200, 400));
      Stand_X (200);
      Give_Radio_Message (1, Inhibition_Message (10));
      Stand_X (200);
      Check (EVC_Radio_Info.TSR_Inhibited,
             "TSR inhibition at the border: stored with a handover order "
             & "(3.11.5.13)");
      Run_X (25_000);
      Check (EVC_Track_Description.TSR_Count = 0,
             "TSR inhibition at the border: the revocable TSR of the group "
             & "in rear of the border rejected (4.8.3 [8]); TSRs"
             & Natural'Image (EVC_Track_Description.TSR_Count));
      Run_X (32_000);
      Stand_X (200);
      Check (not EVC_Radio_Info.TSR_Inhibited,
             "TSR inhibition at the border: deleted when the max safe front "
             & "end crosses the RBC/RBC border (3.11.5.14 b), the session "
             & "with the RBC that ordered it established "
             & Boolean'Image (EVC_Radio.Established (1)));
      --  a roll-back behind the border and forward again: still deleted,
      --  the revocable TSR of the next group taken
      Run_X (27_000);
      Stand_X (200);
      Run_X (41_000);
      Stand_X (200);
      Check (not EVC_Radio_Info.TSR_Inhibited
             and then EVC_Track_Description.TSR_Count = 1,
             "TSR inhibition at the border: still deleted over a roll-back "
             & "behind the border, the next group's revocable TSR taken; "
             & "TSRs" & Natural'Image (EVC_Track_Description.TSR_Count));
   end Scenario_TSR_Inhibition_Border;

   --  3.6.3.1.3: packet 57 (7.4.2.14) valid for the reverse direction of
   --  the LRBG of its message only is not for this train and is ignored,
   --  the MA of the message taken; valid for both directions it is taken
   procedure Scenario_Parameters_Direction is
      P57 : T57.Packet_T;
   begin
      P57.T_MAR := 20;
      P57.T_TIMEOUTRQST := 10;
      P57.T_CYCRQST := 4;
      P57.Q_DIR := 0;
      Start_L2;
      Run_X (11_000);
      Give_Radio_Message
        (1, MA_Message (10, MA_Of ((300, 400), 600), Stamp,
                        With_57 => True, P57 => P57));
      Stand_X (200);
      Check (EVC_Movement_Authority.MA.Present
             and then not EVC_Radio_Info.MAR_Known,
             "packet 57 with Q_DIR reverse ignored, the MA of its message "
             & "taken (3.6.3.1.3, 7.5.1.103)");
      P57.Q_DIR := 2;
      Give_Radio_Message
        (1, MA_Message (10, MA_Of ((300, 400), 600), Stamp,
                        With_57 => True, P57 => P57));
      Stand_X (200);
      Check (EVC_Radio_Info.MAR_Known
             and then EVC_Radio_Info.T_MAR_Ms = 20_000,
             "packet 57 valid for both directions taken, T_MAR 20 s "
             & "(3.6.3.1.3)");
   end Scenario_Parameters_Direction;

   --  3.6.3.1.3: packet 63 (7.4.2.16) valid for the reverse direction of
   --  the LRBG of its message only is ignored: the SR authorisation of
   --  message 2 taken without a list; valid for both directions taken
   procedure Scenario_SR_List_Direction is
   begin
      Start_X;
      EVC_Core.Set_Mode_For_Test (M_SR, L2);
      Add_Group (Group (10, 100));
      Add_Group (Group (20, 300));
      Establish;
      Run_X (15_000);
      Give_Radio_Message
        (1, SR_Message (10, 32767, With_63 => True, List => (1 => 20),
                        Q_DIR => 0));
      Stand_X (200);
      Check (RA.RBC_SR_Given and then not RA.In_SR_List ((123, 20)),
             "packet 63 with Q_DIR reverse ignored, the SR authorisation "
             & "of message 2 taken without a list (3.6.3.1.3)");
      Give_Radio_Message
        (1, SR_Message (10, 32767, With_63 => True, List => (1 => 20),
                        Q_DIR => 2));
      Stand_X (200);
      Check (RA.In_SR_List ((123, 20)),
             "packet 63 valid for both directions taken (3.6.3.1.3)");
   end Scenario_SR_List_Direction;
   --  A relocation in rear of a location passed (A.3.5.1, 3.6.4.2.5 a)) in
   --  level 2, EVC_Test_Profiles.Scenario_Mode_Profile_Relocated's track:
   --  the group 10 at 100 m links the group 20 at 300 m (Q_LOCACC 12 m),
   --  the session established, with With_MA an MA of 3000 m from the RBC,
   --  else SR; from 150 m the odometer over-reads by 2 % without a
   --  confidence interval of its own, so the group 20 is read 6 m beyond
   --  its linked location and its reading puts the front ends 6 m back
   procedure Lay_Relocating_L2 (With_MA : Boolean) is
   begin
      Start_X;
      EVC_Core.Set_Mode_For_Test (Legacy_Mode, L2);
      Add_Group (With_Links (Group (10, 100),
                             Link_To ((1 => 300), (1 => 20), Locacc => 12)));
      Add_Group (Group (20, 400));
      Establish;
      Run_X (11_000);
      if With_MA then
         Give_Radio_Message (1, MA_Message (10, MA_Of ((1 => 3000)), Stamp));
      else
         EVC_Core.Set_Mode_For_Test (M_SR, L2);
      end if;
      Stand_X (100);
      Run_X (15_000);
      Error_Per_Mille := 20;
      Bound_Per_Mille := 0;
   end Lay_Relocating_L2;

   --  The SOLR's group
   function SOLR_Group return Natural is
     (Natural (EVC_Position.SOLR.Id.NID_BG));

   --  The estimated front end in cm from the group 10 as the position
   --  report gives it (D_LRBG), the group 20 counted at its linked 300 m
   function Front_From_10 return Integer_64 is
      P : constant Integer_64 :=
        Integer_64 (EVC_Position.Position_Report (EVC_Core.Mode, L2).D_LRBG);
      S : constant Integer_64 :=
        (case Natural (EVC_Position.Position_Report
                         (EVC_Core.Mode, L2).Q_SCALE) is
            when 0 => 10, when 1 => 100, when others => 1000);
   begin
      return P * S + (if SOLR_Group = 20 then 30_000 else 0);
   end Front_From_10;

   --  A.3.5.1 3rd bullet over a relocation: the text from 309 m of the
   --  group 10, shown when the estimated front end passes its start before
   --  the group 20 is read; the relocation on the group 20 puts that front
   --  end in rear of the start; forward over it again: the text neither
   --  removed nor shown a second time, no record of the texts
   procedure Scenario_Text_Relocated is
      M     : Natural := 0;
      Front : Integer_64;
   begin
      Lay_Relocating_L2 (With_MA => True);
      Give_Radio_Message (1, Text_At_Message (10, 309));
      Stand_X (100);
      while EVC_Text_Messages.Displayed = 0 and then Train_Cm < 41_000 loop
         Run_X (Train_Cm + 50, 50);
      end loop;
      Front := Front_From_10;
      Check (EVC_Text_Messages.Displayed = 1 and then SOLR_Group = 10
             and then Front >= 30_900,
             "text relocated: shown at its start before the group 20 is "
             & "read, the front at" & Front'Image & " cm from the group 10");
      while SOLR_Group /= 20 and then Train_Cm < 41_000 loop
         Run_X (Train_Cm + 50, 50);
         M := M + EVC_Text_Messages.Event_Count;
      end loop;
      Front := Front_From_10;
      Check (SOLR_Group = 20 and then Front < 30_900
             and then EVC_Text_Messages.Displayed = 1 and then M = 0,
             "text relocated: the estimated front end in rear of the start "
             & "after the relocation on the group 20 (3.6.4.2.5 a)), still "
             & "shown, not reverted (A.3.5.1 3rd bullet), the front at"
             & Front'Image & " cm, records" & M'Image);
      while Train_Cm < 42_000 loop
         Run_X (Train_Cm + 50, 50);
         M := M + EVC_Text_Messages.Event_Count;
      end loop;
      Check (EVC_Text_Messages.Displayed = 1 and then M = 0
             and then EVC_Core.Mode = M_FS,
             "text relocated: forward over the start again, not shown a "
             & "second time, no record of the texts (A.3.5.1 3rd bullet), "
             & "got" & M'Image);
   end Scenario_Text_Relocated;

   --  A.3.5.1 3rd bullet, the stop over a relocation: the text from 209
   --  to 309 m of the group 10, ended when the estimated front end passes
   --  its end before the group 20 is read (3.12.3.4.3, location); the
   --  relocation on the group 20 puts that front end in rear of the end;
   --  forward over it again: the text neither shown again nor ended a
   --  second time, no record of the texts
   procedure Scenario_Text_Stop_Relocated is
      M     : Natural := 0;
      Front : Integer_64;
   begin
      Lay_Relocating_L2 (With_MA => True);
      Give_Radio_Message (1, Text_At_Message (10, 209, L => 100));
      Stand_X (100);
      while EVC_Text_Messages.Displayed = 0 and then Train_Cm < 41_000 loop
         Run_X (Train_Cm + 50, 50);
      end loop;
      Check (EVC_Text_Messages.Displayed = 1,
             "text stop relocated: shown after its start");
      while EVC_Text_Messages.Displayed = 1 and then Train_Cm < 41_000 loop
         Run_X (Train_Cm + 50, 50);
      end loop;
      Front := Front_From_10;
      Check (EVC_Text_Messages.Displayed = 0 and then SOLR_Group = 10
             and then Front >= 30_900,
             "text stop relocated: ended at its end before the group 20 is "
             & "read, the front at" & Front'Image & " cm from the group 10");
      while SOLR_Group /= 20 and then Train_Cm < 41_000 loop
         Run_X (Train_Cm + 50, 50);
         M := M + EVC_Text_Messages.Event_Count
           + EVC_Text_Messages.Displayed;
      end loop;
      Front := Front_From_10;
      Check (SOLR_Group = 20 and then Front < 30_900
             and then EVC_Text_Messages.Displayed = 0 and then M = 0,
             "text stop relocated: the estimated front end in rear of the "
             & "end after the relocation on the group 20 (3.6.4.2.5 a)), "
             & "not shown again (A.3.5.1 3rd bullet), the front at"
             & Front'Image & " cm, records and cycles shown" & M'Image);
      while Train_Cm < 42_000 loop
         Run_X (Train_Cm + 50, 50);
         M := M + EVC_Text_Messages.Event_Count
           + EVC_Text_Messages.Displayed;
      end loop;
      Check (EVC_Text_Messages.Displayed = 0 and then M = 0
             and then EVC_Core.Mode = M_FS,
             "text stop relocated: forward over the end again, not shown, "
             & "no record of the texts (A.3.5.1 3rd bullet), got" & M'Image);
   end Scenario_Text_Stop_Relocated;

   --  Three texts of the RBC referring to the group 10 at 100 m: A from
   --  300 m and B from 320 m to be acknowledged (Q_TEXTCONFIRM 1), C from
   --  340 m without; the estimated front end passes the three starts
   --  while A awaits its acknowledgement. Shown (sent to the DMI, record
   --  of the display) one at a time: A alone; A acknowledged, B 1 s
   --  later; B acknowledged, C at once
   procedure Scenario_Texts_Held is
      Shown_N : Natural := 0;
      --  the on-board identifier of the text sent last
      Last_Id : Natural := 0;
      --  the displays recorded in the cycles of Count
      procedure Count is
      begin
         for I in 1 .. EVC_Text_Messages.Event_Count loop
            if Natural (EVC_Text_Messages.Event (I).Kind)
              = EVC_Text_Messages.Event_Displayed
            then
               Shown_N := Shown_N + 1;
               Last_Id := Natural (EVC_Text_Messages.Event (I).B3);
            end if;
         end loop;
      end Count;
      procedure Wait (Ms : Natural) is
      begin
         for C in 1 .. Ms / 100 loop
            Stand_X (100);
            Count;
         end loop;
      end Wait;
      procedure Ack (Id : Natural) is
      begin
         Input (DMI, Frame (16#40#, (2, 2, 0, Byte (Id mod 256), 0)));
      end Ack;
      A_Id : Natural;
   begin
      Start_L2;
      Run_X (11_000);
      Give_Radio_Message (1, MA_Message (10, MA_Of ((300, 400)), Stamp));
      Stand_X (100);
      Give_Radio_Message (1, Text_At_Message (10, 200, Confirm => 1));
      Stand_X (100);
      Give_Radio_Message (1, Text_At_Message (10, 220, Confirm => 1));
      Stand_X (100);
      Give_Radio_Message (1, Text_At_Message (10, 240));
      Stand_X (100);
      Run_X (29_000);
      while Train_Cm < 35_000 loop
         Run_X (Train_Cm + 50, 50);
         Count;
      end loop;
      Wait (500);
      A_Id := Last_Id;
      Check (EVC_Text_Messages.Displayed = 1 and then Shown_N = 1,
             "texts held: three started, A awaiting its acknowledgement "
             & "alone sent and recorded (ERA_ERTMS_015560 5.4.1.9, "
             & "5.4.1.10; SUBSET-027 4.3.1.1), got"
             & EVC_Text_Messages.Displayed'Image & Shown_N'Image);
      Ack (A_Id);
      Wait (500);
      Check (EVC_Text_Messages.Displayed = 0 and then Shown_N = 1,
             "texts held: A acknowledged and removed, B not sent before "
             & "1 s (5.4.1.9), got" & EVC_Text_Messages.Displayed'Image
             & Shown_N'Image);
      Wait (1000);
      Check (EVC_Text_Messages.Displayed = 1 and then Shown_N = 2
             and then Last_Id /= A_Id,
             "texts held: B sent and recorded 1 s after A's "
             & "acknowledgement, C still held (5.4.1.9, 5.4.1.10), got"
             & EVC_Text_Messages.Displayed'Image & Shown_N'Image);
      Ack (Last_Id);
      Wait (300);
      Check (EVC_Text_Messages.Displayed = 1 and then Shown_N = 3,
             "texts held: B acknowledged, C without acknowledgement sent "
             & "and recorded at once (5.4.1.10), got"
             & EVC_Text_Messages.Displayed'Image & Shown_N'Image);
   end Scenario_Texts_Held;

   --  Two texts of the RBC referring to the group 10 at 100 m: C from
   --  300 m without acknowledgement, A from 320 m to be acknowledged. C is
   --  sent and recorded; A sent, C revoked with the record of its end of
   --  display (the DMI shows A alone); A acknowledged, C sent and
   --  recorded again
   procedure Scenario_Texts_Hidden is
      Shown_N   : Natural := 0;
      Removed_N : Natural := 0;
      --  the on-board identifiers of the texts sent and revoked last
      Last_Id    : Natural := 0;
      Removed_Id : Natural := 0;
      --  the MSG_TEXT frames to the DMI by their flag bit 4 (shown before)
      Firsts, Agains : Natural := 0;
      procedure Count is
      begin
         for I in 1 .. Rec_Count loop
            if Recs (I).Port = DMI
              and then Rec_Length (I) > 7
              and then Out_Buf (Recs (I).First) = 16#03#
            then
               if (Out_Buf (Recs (I).First + 7) and 16) /= 0 then
                  Agains := Agains + 1;
               else
                  Firsts := Firsts + 1;
               end if;
            end if;
         end loop;
         for I in 1 .. EVC_Text_Messages.Event_Count loop
            if Natural (EVC_Text_Messages.Event (I).Kind)
              = EVC_Text_Messages.Event_Displayed
            then
               Shown_N := Shown_N + 1;
               Last_Id := Natural (EVC_Text_Messages.Event (I).B3);
            elsif Natural (EVC_Text_Messages.Event (I).Kind)
              = EVC_Text_Messages.Event_Removed
            then
               Removed_N := Removed_N + 1;
               Removed_Id := Natural (EVC_Text_Messages.Event (I).B3);
            end if;
         end loop;
      end Count;
      procedure Wait (Ms : Natural) is
      begin
         for C in 1 .. Ms / 100 loop
            Stand_X (100);
            Count;
         end loop;
      end Wait;
      C_Id, A_Id : Natural;
   begin
      Start_L2;
      Run_X (11_000);
      Give_Radio_Message (1, MA_Message (10, MA_Of ((300, 400)), Stamp));
      Stand_X (100);
      Give_Radio_Message (1, Text_At_Message (10, 200));
      Stand_X (100);
      Give_Radio_Message (1, Text_At_Message (10, 220, Confirm => 1));
      Stand_X (100);
      Run_X (29_000);
      while Train_Cm < 31_000 loop
         Run_X (Train_Cm + 50, 50);
         Count;
      end loop;
      C_Id := Last_Id;
      Check (EVC_Text_Messages.Displayed = 1 and then Shown_N = 1
               and then Removed_N = 0,
             "texts hidden: C without acknowledgement sent and recorded, "
             & "got" & EVC_Text_Messages.Displayed'Image & Shown_N'Image
             & Removed_N'Image);
      while Train_Cm < 35_000 loop
         Run_X (Train_Cm + 50, 50);
         Count;
      end loop;
      Wait (300);
      A_Id := Last_Id;
      Check (EVC_Text_Messages.Displayed = 1 and then Shown_N = 2
               and then A_Id /= C_Id and then Removed_N = 1
               and then Removed_Id = C_Id,
             "texts hidden: A to be acknowledged sent, C revoked and its "
             & "end of display recorded (ERA_ERTMS_015560 8.2.3.4.8 a); "
             & "SUBSET-027 4.3.1.1 record 17), got"
             & EVC_Text_Messages.Displayed'Image & Shown_N'Image
             & Removed_N'Image);
      Input (DMI, Frame (16#40#, (2, 2, 0, Byte (A_Id mod 256), 0)));
      Wait (300);
      Check (EVC_Text_Messages.Displayed = 1 and then Shown_N = 3
               and then Last_Id = C_Id and then Removed_N = 2
               and then Removed_Id = A_Id,
             "texts hidden: A acknowledged and removed, C sent and its "
             & "display recorded again (8.2.3.4.8 a), 5.4.1.10; record "
             & "16), got" & EVC_Text_Messages.Displayed'Image
             & Shown_N'Image & Removed_N'Image & Last_Id'Image
             & C_Id'Image);
      Check (Firsts = 2 and then Agains = 1,
             "texts hidden: C sent again carries the flag shown before of "
             & "MSG_TEXT, the first sendings of C and A do not "
             & "(ERA_ERTMS_015560 8.2.3.4.7 h), d)), got" & Firsts'Image
             & Agains'Image);
   end Scenario_Texts_Hidden;

   --  A.3.5.1 9th bullet over a relocation: the track ahead free request
   --  (message 34, its display from 309 m of the group 10 over 100 m,
   --  3.15.5.2) in SR, shown when the estimated front end reaches its
   --  beginning before the group 20 is read; the relocation on the group
   --  20 puts that front end in rear of the beginning; forward again: shown
   --  in every cycle, never withdrawn
   procedure Scenario_TAF_Relocated_In_Rear is
      Kept  : Boolean := True;
      Front : Integer_64;
   begin
      Lay_Relocating_L2 (With_MA => False);
      Give_Radio_Message (1, TAF_Message (309, 100));
      Stand_X (100);
      while not RA.TAF_Shown and then Train_Cm < 41_000 loop
         Run_X (Train_Cm + 50, 50);
      end loop;
      Front := Front_From_10;
      Check (RA.TAF_Shown and then SOLR_Group = 10 and then Front >= 30_900,
             "TAF relocated: shown from its beginning before the group 20 "
             & "is read, the front at" & Front'Image & " cm from the group 10");
      while SOLR_Group /= 20 and then Train_Cm < 41_000 loop
         Run_X (Train_Cm + 50, 50);
         Kept := Kept and then RA.TAF_Shown;
      end loop;
      Front := Front_From_10;
      Check (SOLR_Group = 20 and then Front < 30_900 and then Kept,
             "TAF relocated: the estimated front end in rear of the beginning "
             & "after the relocation on the group 20 (3.6.4.2.5 a)), still "
             & "shown (A.3.5.1 9th bullet), the front at" & Front'Image
             & " cm");
      while Train_Cm < 42_000 loop
         Run_X (Train_Cm + 50, 50);
         Kept := Kept and then RA.TAF_Shown;
      end loop;
      Check (Kept and then RA.TAF_Stored and then EVC_Core.Mode = M_SR,
             "TAF relocated: forward over the beginning again, shown in "
             & "every cycle, neither withdrawn nor shown a second time "
             & "(A.3.5.1 9th bullet)");
   end Scenario_TAF_Relocated_In_Rear;

   --  Message 24 referring to the group NID_BG with an adhesion factor
   --  (packet 71, the row Adhesion Factor, level 2: A) and a level
   --  crossing (packet 88, A [3] [17]) D m from it; or an RBC transition
   --  order (packet 131, A [3] [15] [17]) alone
   function Footnote_Message (NID_BG : Natural; D : Natural;
                              Order  : Boolean) return Byte_Array
   is
      W  : Writer_T;
      V  : ETCS_Message.Value_Array := (others => 0);
      AD : T71.Packet_T;
      LX : T88.Packet_T;
      OK : Boolean;
   begin
      V (3) := Unsigned_64 (Stamp);
      V (5) := 123;
      V (6) := Unsigned_64 (NID_BG);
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
         AD.Q_DIR := 1;
         AD.Q_SCALE := 1;
         AD.D_ADHESION := ETCS_Variables.D_ADHESION_T (D);
         AD.L_ADHESION := 300;
         AD.M_ADHESION := 0;
         T71.Encode (AD, W, OK);
         LX.Q_DIR := 1;
         LX.Q_SCALE := 1;
         LX.NID_LX := 7;
         LX.D_LX := ETCS_Variables.D_LX_T (D);
         LX.L_LX := 20;
         LX.Q_LXSTATUS := 1;
         LX.Has_V_LX := True;
         LX.V_LX := 4;
         LX.Q_STOPLX := 1;
         LX.Has_L_STOPLX := True;
         LX.L_STOPLX := 30;
         if OK then
            T88.Encode (LX, W, OK);
         end if;
      end if;
      Check (OK, "authority: packets 71 and 88, or 131, encoded");
      return Message_Bytes (W);
   end Footnote_Message;

   --  4.8.3 [3] per packet: the table's information is a packet (4.8.1.2,
   --  Figure 3), so before the RBC acknowledged the Train Data a general
   --  message's adhesion factor (A) is taken, its level crossing (A [3]
   --  [17]) rejected, an RBC transition order by radio (A [3] [15] [17])
   --  rejected; after the acknowledgement both taken
   procedure Scenario_Train_Data_Per_Packet is
   begin
      Start_X;
      Stand_X (100);
      EVC_Core.Set_Mode_For_Test (Legacy_Mode, L2);
      Add_Group (Group (10, 100));
      EVC_Radio.Set_Peer (1, (NID_C => 123, NID_RBC => 1), 0);
      EVC_Radio.Set_State (1, EVC_Radio.Established);
      EVC_Radio.Set_Version (1, 48);
      EVC_Radio.Set_Roles (1, EVC_Radio.No_Session);
      Run_X (11_000);
      Stand_X (1_000);
      Give_Radio_Message (1, Footnote_Message (10, 300, Order => False));
      Stand_X (200);
      Give_Radio_Message (1, Footnote_Message (10, 300, Order => True));
      Stand_X (200);
      Check (EVC_Sessions.Train_Data_Awaited
             and then SI.Current.Adhesion.Count = 1
             and then not LX_Stored
             and then not EVC_Sessions.RBC_Order_Stored,
             "per packet: before the Train Data are acknowledged the "
             & "adhesion factor taken, the level crossing of its message "
             & "and the RBC transition order rejected (4.8.3 [3]):"
             & Natural'Image (SI.Current.Adhesion.Count) & " "
             & Boolean'Image (LX_Stored) & " "
             & Boolean'Image (EVC_Sessions.RBC_Order_Stored));
      Ack_Train_Data;
      Give_Radio_Message (1, Footnote_Message (10, 300, Order => False));
      Stand_X (200);
      Give_Radio_Message (1, Footnote_Message (10, 300, Order => True));
      Stand_X (200);
      Check (LX_Stored and then EVC_Sessions.RBC_Order_Stored,
             "per packet: after the acknowledgement the level crossing and "
             & "the RBC transition order taken (4.8.3 [3])");
   end Scenario_Train_Data_Per_Packet;

   --  4.8.3 [3] second bullet: Train Data whose train category, axle load,
   --  loading gauge or traction system differ from the last acknowledged
   --  sent again: a track condition (packet 68, A [3] [17]) of a general
   --  message before their acknowledgement (message 8) rejected, after it
   --  taken; Train Data changed in their length only sent again: a level
   --  crossing (packet 88) before the acknowledgement taken
   procedure Scenario_Train_Data_Changed is
      --  the driver's Train Data (MSG_DRIVER_DATA kind 2): the length,
      --  135 %, 160 km/h, the categories with the axle load category
      function Data_Entry (Length_M : Natural; Axle_Load : Byte)
        return Byte_Array
      is (Frame (EVC_DMI_Port.MSG_DRIVER_DATA,
                 Byte_Array'(1 => 2)
                 & U16 (Unsigned_16 (Length_M)) & U16 (135) & U16 (160)
                 & Byte_Array'(1 => 2) & U16 (4)
                 & Byte_Array'(Axle_Load, 0, 1)));
   begin
      Start_X;
      Stand_X (100);
      EVC_Core.Set_Mode_For_Test (Legacy_Mode, L2);
      Add_Group (Group (10, 100));
      EVC_Radio.Set_Peer (1, (NID_C => 123, NID_RBC => 1), 0);
      EVC_Radio.Set_State (1, EVC_Radio.Established);
      EVC_Radio.Set_Version (1, 48);
      EVC_Radio.Set_Roles (1, EVC_Radio.No_Session);
      Input (DMI, Data_Entry (200, 0));
      Run_X (11_000);
      Stand_X (1_000);
      Ack_Train_Data;
      Input (DMI, Data_Entry (321, 0));
      Stand_X (300);
      Give_Radio_Message (1, LX_Message (10, 300));
      Stand_X (200);
      Check (EVC_Sessions.Train_Data_Awaited and then LX_Stored,
             "Train Data changed: the length only, sent again: the level "
             & "crossing taken before the acknowledgement (4.8.3 [3], the "
             & "four values the same)");
      Ack_Train_Data;
      Input (DMI, Data_Entry (321, 2));
      Stand_X (300);
      Give_Radio_Message (1, TC_Message (10, 300));
      Stand_X (200);
      Check (EVC_Sessions.Train_Data_Awaited
             and then EVC_Track_Conditions.Conditions.Count = 0,
             "Train Data changed: the axle load category, sent again: the "
             & "track condition rejected before the acknowledgement (4.8.3 "
             & "[3] second bullet)");
      Ack_Train_Data;
      Give_Radio_Message (1, TC_Message (10, 300));
      Stand_X (200);
      Check (not EVC_Sessions.Train_Data_Awaited
             and then EVC_Track_Conditions.Conditions.Count = 1,
             "Train Data changed: after the acknowledgement the track "
             & "condition taken (4.8.3 [3])");
   end Scenario_Train_Data_Changed;

   --  6.6.2.2.1, 6.6.2.2.2 (4.4.11.1.3 d), 4.6.3 [54]): in SR in level 2
   --  with an RBC of 1.0 (X = 1 operated, 3.17.2.8 b), the group 20 at
   --  300 m says "stop if in SR" and is in the RBC's list of expected
   --  groups (packet 63): the order trips the train all the same (with
   --  an RBC of 2.1 it passes, Scenario_SR_Stop_Listed)
   procedure Scenario_SR_Stop_Version is
      use type EVC_Procedures.Trip_Reason_T;
   begin
      Start_X;
      EVC_Core.Set_Mode_For_Test (M_SR, L2);
      Add_Group (Group (10, 100));
      Version (Track_N) := 16#10#;
      Add_Group (Group (20, 300));
      Version (Track_N) := 16#10#;
      Carry_SR_Stop (2);
      Establish;
      EVC_Radio.Set_Version (1, 16#10#);
      Run_X (15_000);
      Give_Radio_Message
        (1, SR_Message (10, 32767, With_63 => True, List => (1 => 20)));
      Stand_X (200);
      Check (EVC_System_Version.Operated = 1
             and then RA.In_SR_List ((123, 20)),
             "stop if in SR: X = 1 by the RBC of 1.0 in level 2, the "
             & "group 20 in its list (packet 63)");
      Run_X (40_000);
      Check (EVC_Core.Mode = M_TR
             and then EVC_Procedures.Trip_Reason
                        = EVC_Procedures.SR_Stop_Order,
             "stop if in SR: with X = 1, the group in the RBC's list "
             & "trips the train all the same (6.6.2.2.1, 6.6.2.2.2)");
      EVC_Core.Initialise;
   end Scenario_SR_Stop_Version;

   procedure Scenario_Radio_Text_Mode is
      type Mode_List is array (Positive range <>) of Mode_T;
   begin
      for M of Mode_List'(M_SH, M_FS) loop
         Start_L2;
         Run_X (11_000);
         EVC_Core.Set_Mode_For_Test (M, L2);
         Give_Radio_Message (1, Text_At_Message (10, 0));
         Run_X (13_000);
         Check (EVC_Text_Messages.Displayed = (if M = M_SH then 0 else 1),
                "radio text mode: a fixed text of a message 24 in level 2 "
                & M'Image & ": "
                & (if M = M_SH then "rejected, not stored (4.8.4, R in SH)"
                   else "accepted and shown (4.8.4, A in FS)")
                & ", got" & EVC_Text_Messages.Displayed'Image);
         Run_X (14_000);
         EVC_Core.Set_Mode_For_Test (M_FS, L2);
         Run_X (15_000);
         Check (EVC_Text_Messages.Displayed = (if M = M_SH then 0 else 1),
                "radio text mode: the text rejected in SH not kept for a "
                & "later mode (4.8.4), " & M'Image);
      end loop;
      EVC_Core.Initialise;
   end Scenario_Radio_Text_Mode;

   --  The message 132 of the last Take read by the version V of its RBC:
   --  St its status, Q its Q_TRACKDEL (V of X = 1) or Q_MARQSTREASON,
   --  -1 without one; Packet True when its packet 0 or 1 was read
   procedure Request_Of (V      : Natural;
                         St     : out ETCS_Message.Status_T;
                         Q      : out Integer;
                         Packet : out Boolean)
   is
      M : ETCS_Message.Message_T;
      use type ETCS_Message.Status_T;
   begin
      St := ETCS_Message.Truncated;
      Q := -1;
      Packet := False;
      for N in 1 .. Radio_Outputs loop
         Decode_Radio_Message (N, M, St, V);
         if St in ETCS_Message.Accepted | ETCS_Message.Old_Layout
           and then M.Kind = MCat.Train_M132
         then
            Q := Integer (ETCS_Message.Value
                            (M, (if V < 32 then ETCS_Variables.Q_TRACKDEL
                                 else ETCS_Variables.Q_MARQSTREASON)));
            Packet := M.Count >= 1 and then M.Index (1).NID in 0 | 1;
            return;
         end if;
      end loop;
   end Request_Of;

   --  6.6.3.4.5 [4], 6.6.3.4.1.4 (3.8.2.1.7 replaced): to an RBC of 1.0
   --  the 132 in the layout of X = 1 (6.5.1.6.6.3), Q_TRACKDEL 1 when the
   --  reason "track description deleted" (Q_MARQSTREASON x1xxx,
   --  7.5.1.118.3) is applicable, else 0: the driver's Start (reason 1)
   --  gives 0, the section time-out (3.8.2.5, reason 8) 1; to an RBC of
   --  2.0 and 3.0 the 132 of 4.0.0 (6.6.5.3.7 to 6.6.5.6.3: U)
   procedure Scenario_MA_Request_Version is
      use type ETCS_Message.Status_T;
      type Versions_T is array (1 .. 3) of Natural;
      Versions : constant Versions_T := (16, 32, 48);
      Timed    : T12.Packet_T := MA_Of ((300, 400), 600);
      St       : ETCS_Message.Status_T;
      Q        : Integer;
      Packet   : Boolean;
   begin
      Timed.L_SECTION_List (1).Q_SECTIONTIMER := 1;
      Timed.L_SECTION_List (1).Has_T_SECTIONTIMER := True;
      Timed.L_SECTION_List (1).T_SECTIONTIMER := 30;
      Timed.L_SECTION_List (1).D_SECTIONTIMERSTOPLOC := 250;
      for V of Versions loop
         Start_L2;
         EVC_Radio.Set_Version (1, ETCS_Variables.M_VERSION_T (V));
         Input (DMI, (16#40#, 3, 0, 0, 0, 5, 0, 0));
         Check (Wait_Request (500), "MA request to an RBC of" & V'Image
                & ": sent at the driver's Start");
         Request_Of (V, St, Q, Packet);
         Check ((if V < 32 then St = ETCS_Message.Old_Layout
                 else St = ETCS_Message.Accepted)
                and then Packet and then Q = (if V < 32 then 0 else 1),
                "MA request to an RBC of" & V'Image & ": the Start "
                & (if V < 32 then "with Q_TRACKDEL 0 in the layout of X = 1"
                   & " (6.6.3.4.5 [4])"
                   else "with Q_MARQSTREASON 1 (3.8.2.1.7)") & ", got "
                & St'Image & Packet'Image & Q'Image);
         Run_X (11_000);
         Give_Radio_Message (1, MA_Message (10, Timed, Stamp));
         Check (Wait_Request (35_000), "MA request to an RBC of" & V'Image
                & ": sent at the section time-out");
         Request_Of (V, St, Q, Packet);
         Check ((if V < 32 then St = ETCS_Message.Old_Layout
                 else St = ETCS_Message.Accepted)
                and then Packet and then Q = (if V < 32 then 1 else 8),
                "MA request to an RBC of" & V'Image & ": the track "
                & "description deleted "
                & (if V < 32 then "as Q_TRACKDEL 1 (6.6.3.4.5 [4], "
                   & "6.6.3.4.1.4)"
                   else "as Q_MARQSTREASON 8 (3.8.2.5.1)") & ", got "
                & St'Image & Packet'Image & Q'Image);
      end loop;
      EVC_Core.Initialise;
   end Scenario_MA_Request_Version;

   --  A conditional emergency stop (message 15) of an RBC of X = 1, its
   --  layout without D_REF (6.6.3.3.2 [1]), stopping at D_M metres
   --  from the LRBG of Emergency_Message
   function Old_Stop_Message (NID_EM : Natural; D_M : Natural)
     return Byte_Array
   is
      W : Writer_T;
   begin
      ETCS_Bits.Clear (W);
      ETCS_Bits.Write (W, 8, 15);
      ETCS_Bits.Write (W, 10, 0);
      ETCS_Bits.Write (W, 32, Unsigned_64 (Stamp));
      ETCS_Bits.Write (W, 1, 0);
      ETCS_Bits.Write (W, 10, 123);
      ETCS_Bits.Write (W, 14, 10);
      ETCS_Bits.Write (W, 4, Unsigned_64 (NID_EM));
      ETCS_Bits.Write (W, 2, 1);
      ETCS_Bits.Write (W, 2, 2);
      ETCS_Bits.Write (W, 15, Unsigned_64 (D_M));
      return Message_Bytes (W);
   end Old_Stop_Message;

   --  6.6.3.4.5 [5]: the acknowledgement 147 to an RBC of 1.0 with
   --  Q_EMERGENCYSTOP by the table of X = 1 (6.5.1.5.34.4): the
   --  rejection (3.10.2.2 a), 3 of 7.5.1.107) as 1, both acceptances (0
   --  and 1, 3.10.2.2 b)) as 0, the unconditional stop's "not relevant"
   --  (2, 3.10.2.3) as 2; to an RBC of 3.0 as elaborated (6.6.5.6.3: U).
   --  The stops of Scenario_Emergency_Stops at standstill at 200 m
   procedure Scenario_Emergency_Stop_Version is
      type Versions_T is array (1 .. 2) of Natural;
      M      : constant T12.Packet_T := MA_Of ((300, 400), 600);
      NID, Q : Integer;

      function Stop (V : Natural; NID_EM, D_M : Natural) return Byte_Array
      is (if V < 32 then Old_Stop_Message (NID_EM, D_M)
          else Emergency_Message (MCat.Track_M15, NID_EM, D_M));
   begin
      for V of Versions_T'(16, 48) loop
         Start_L2;
         EVC_Radio.Set_Version (1, ETCS_Variables.M_VERSION_T (V));
         Run_X (11_000);
         Give_Radio_Message (1, MA_Message (10, M, Stamp));
         Run_X (20_000);
         Stand_X (1_000);

         Give_Radio_Message (1, Stop (V, 3, 50));
         Stand_X (100);
         Stop_Ack (NID, Q, V);
         Check (NID = 3 and then Q = (if V < 32 then 1 else 3)
                and then RA.Emergency_Stops = 0,
                "emergency stop to an RBC of" & V'Image & ": rejected "
                & "(3.10.2.2 a)) as " & (if V < 32 then "1 (6.6.3.4.5 [5])"
                                         else "3 (7.5.1.107)")
                & ", got" & NID'Image & Q'Image);

         Give_Radio_Message (1, Stop (V, 4, 400));
         Stand_X (100);
         Stop_Ack (NID, Q, V);
         Check (NID = 4 and then Q = 0 and then RA.Emergency_Stops = 1,
                "emergency stop to an RBC of" & V'Image & ": accepted, the "
                & "EOA updated (3.10.2.2 b) 1st bullet) as 0, got"
                & NID'Image & Q'Image);

         Give_Radio_Message (1, Stop (V, 5, 600));
         Stand_X (100);
         Stop_Ack (NID, Q, V);
         Check (NID = 5 and then Q = (if V < 32 then 0 else 1)
                and then RA.Emergency_Stops = 2,
                "emergency stop to an RBC of" & V'Image & ": accepted "
                & "beyond the SvL, the EOA kept (3.10.2.2 b) 3rd bullet) as "
                & (if V < 32 then "0 (6.6.3.4.5 [5])" else "1 (7.5.1.107)")
                & ", got" & NID'Image & Q'Image);

         Give_Radio_Message (1, Emergency_Message (MCat.Track_M16, 7));
         Stand_X (100);
         Stop_Ack (NID, Q, V);
         Check (NID = 7 and then Q = 2,
                "emergency stop to an RBC of" & V'Image & ": the "
                & "unconditional stop not relevant (3.10.2.3) as 2, got"
                & NID'Image & Q'Image);
      end loop;
      EVC_Core.Initialise;
   end Scenario_Emergency_Stop_Version;

   --  Level 1 FS: the group 10 at 100 m gives an MA of two sections, to
   --  500 m and to the EOA at 1000 m, and links the next main signal's
   --  group 20 at 1000 m and the group 30 at 1200 m; session 1 is
   --  established with an RIU. Its message 37 (LRBG 10, a packet 136
   --  naming 20, a packet 12 of two sections of 300 m) extends the MA
   --  from the group 20 on, as the infill balise group of
   --  Scenario_Infill_MA does: four sections, to 500, 1000, 1300, 1600 m.
   --  Then, each one not taken (the EOA kept at 1600 m): a second 37 with
   --  an older time stamp (3.16.3.3.3), a 37 naming the group 40 the
   --  linking does not hold (3.8.4.6.4), a 37 naming the group 20 once
   --  it is read (3.9.3.15), a 37 in level 2 (3.8.4.6, 4.8.3)
   procedure Scenario_Infill_MA_By_Radio is
      function M37 (NID_BG : Natural; Lengths : Nat_List;
                    T      : ETCS_Variables.T_TRAIN_T) return Byte_Array
      is
         W  : Writer_T;
         V  : ETCS_Message.Value_Array := (others => 0);
         OK : Boolean;
         P  : ETCS_Track_Packets.P136.Packet_T;
      begin
         V (3) := Unsigned_64 (T);
         V (5) := 123;
         V (6) := 10;
         Start_Message (W, MCat.Track_M37, V);
         P.Q_DIR := 2;
         P.NID_BG := ETCS_Variables.NID_BG_T (NID_BG);
         ETCS_Track_Packets.P136.Encode (P, W, OK);
         T12.Encode (MA_Of (Lengths), W, OK);
         Check (OK, "infill MA by radio: message 37 encoded");
         return Message_Bytes (W);
      end M37;

      function Last_Finish return Integer_64 is
        (if EVC_Movement_Authority.MA.Count > 0
         then Est (EVC_Movement_Authority.MA.Sections
                     (EVC_Movement_Authority.MA.Count).Finish)
         else -1);

      function Finish (I : Positive) return Integer_64 is
        (if I <= EVC_Movement_Authority.MA.Count
         then Est (EVC_Movement_Authority.MA.Sections (I).Finish)
         else -1);

      First : ETCS_Variables.T_TRAIN_T;
   begin
      Start_X;
      Add_Group (With_Links (Group (10, 100),
                             Link_To ((900, 200), (20, 30), Locacc => 12)));
      Add_Group (Group (20, 1000));
      Add_Group (Group (30, 1200));
      Carry (1, 0, SSP ((1 => (0, 100, False))));
      Carry (1, 0, Grad ((1 => (0, 0))));
      Carry (1, 1, MA_Of ((400, 500)));
      Run_X (15_000);
      EVC_Radio.Set_Peer (1, (NID_C => 123, NID_RBC => 77), 0,
                          ETCS_Catalogue.RIU);
      EVC_Radio.Set_State (1, EVC_Radio.Established);
      EVC_Radio.Set_Version (1, 48);
      Check (EVC_Movement_Authority.MA.Count = 2
             and then Last_Finish = 100_000,
             "infill MA by radio: the MA of the group 10 to 1000 m");
      First := Stamp;
      Give_Radio_Message (1, M37 (20, (300, 300), First));
      Stand_X (300);
      Check (EVC_Movement_Authority.MA.Count = 4
             and then Finish (1) = 50_000 and then Finish (2) = 100_000
             and then Finish (3) = 130_000 and then Finish (4) = 160_000,
             "infill MA by radio: the message 37 joined from the next main "
             & "signal's group on (3.8.4.6.5 c), 3.8.5.1 b), 3.9.3.14), got"
             & EVC_Movement_Authority.MA.Count'Image & Finish (1)'Image
             & Finish (2)'Image & Finish (3)'Image & Finish (4)'Image);

      Give_Radio_Message
        (1, M37 (20, (300, 600),
                 ETCS_Variables.T_TRAIN_T'Pred (First)));
      Stand_X (300);
      Check (Last_Finish = 160_000,
             "infill MA by radio: an older time stamp rejected "
             & "(3.9.3.14, 3.16.3.3.3), got" & Last_Finish'Image);

      Give_Radio_Message (1, M37 (40, (300, 600), Stamp));
      Stand_X (300);
      Check (Last_Finish = 160_000,
             "infill MA by radio: a group the linking does not hold, the "
             & "MA kept (3.8.4.6.4), got" & Last_Finish'Image);

      Run_X (105_000);
      Give_Radio_Message (1, M37 (20, (300, 600), Stamp));
      Stand_X (300);
      Check (Last_Finish = 160_000,
             "infill MA by radio: the next main signal's group read, its "
             & "infill ignored (3.9.3.15), got" & Last_Finish'Image);

      EVC_Core.Set_Mode_For_Test (M_FS, L2);
      Give_Radio_Message (1, M37 (30, (300, 600), Stamp));
      Stand_X (300);
      Check (Last_Finish = 160_000,
             "infill MA by radio: not taken in level 2 (3.8.4.6, 4.8.3), "
             & "got" & Last_Finish'Image);
      EVC_Core.Initialise;
   end Scenario_Infill_MA_By_Radio;

   --  Level 1 FS: the group 10 at 100 m gives an MA to 1000 m and links
   --  the next main signal's group 20 at 1000 m and the group 30 at
   --  1500 m (no linking reaction); session 1 is established with an RIU.
   --  Its message 37 names the group 20 and carries a packet 12 and a
   --  packet 5 linking the group 40 at 600 m after the group 20 (the
   --  service brake as its reaction): the stored linking then holds 20
   --  at 900 m from the group 10, unchanged, then 40 at 1500 m, the group
   --  30 gone (3.7.3.1 n)); the group 20 read, the group 40 missing in
   --  its window brings the reaction of the 37's linking (3.16.2.6). A 37
   --  naming the group 50 the linking does not hold, and a 37 in level
   --  2: the linking of the group 10 kept
   procedure Scenario_Infill_Linking_By_Radio is
      function M37 (NID_BG : Natural) return Byte_Array is
         W  : Writer_T;
         V  : ETCS_Message.Value_Array := (others => 0);
         OK : Boolean;
         P  : ETCS_Track_Packets.P136.Packet_T;
      begin
         V (3) := Unsigned_64 (Stamp);
         V (5) := 123;
         V (6) := 10;
         Start_Message (W, MCat.Track_M37, V);
         P.Q_DIR := 2;
         P.NID_BG := ETCS_Variables.NID_BG_T (NID_BG);
         ETCS_Track_Packets.P136.Encode (P, W, OK);
         T12.Encode (MA_Of ((300, 600)), W, OK);
         Put (W, Link_To ((1 => 600), (1 => 40), Locacc => 12,
                          Reaction => 1));
         Check (OK, "infill linking by radio: message 37 encoded");
         return Message_Bytes (W);
      end M37;

      procedure Lay is
      begin
         Start_X;
         Add_Group (With_Links (Group (10, 100),
                                Link_To ((900, 500), (20, 30),
                                         Locacc => 12, Reaction => 2)));
         Add_Group (Group (20, 1000));
         Carry (1, 0, SSP ((1 => (0, 100, False))));
         Carry (1, 0, Grad ((1 => (0, 0))));
         Carry (1, 1, MA_Of ((400, 500)));
         Run_X (15_000);
         EVC_Radio.Set_Peer (1, (NID_C => 123, NID_RBC => 77), 0,
                             ETCS_Catalogue.RIU);
         EVC_Radio.Set_State (1, EVC_Radio.Established);
         EVC_Radio.Set_Version (1, 48);
      end Lay;

      function Is_Link (I : Positive; Id : Natural; D_Cm : Integer_64)
        return Boolean
      is (I <= EVC_Position.Linking.Count
          and then Natural (EVC_Position.Linking.Links (I).Id.NID_BG) = Id
          and then Integer_64 (EVC_Position.Linking.Links (I).D) = D_Cm);

      function Link_Image return String is
         L : constant EVC_Linking.Linking_T := EVC_Position.Linking;
         function Rest (I : Positive) return String is
           (if I > L.Count then ""
            else " " & L.Links (I).Id.NID_BG'Image & "@"
                 & L.Links (I).D'Image & Rest (I + 1));
      begin
         return EVC_Core.Mode'Image & ", links" & L.Count'Image
           & ", SOLR" & L.Solr'Image & ", expected" & L.Expected'Image
           & ":" & Rest (1);
      end Link_Image;

      function Own_Kept return Boolean is
        (EVC_Position.Linking.Count = 2 and then Is_Link (1, 20, 90_000)
         and then Is_Link (2, 30, 140_000));

      X        : Integer_64 := 105_000;
      Reaction : Boolean := False;
   begin
      Lay;
      Check (Own_Kept, "infill linking by radio: the linking of the group "
             & "10, " & Link_Image);
      Give_Radio_Message (1, M37 (20));
      Stand_X (300);
      Check (EVC_Position.Linking.Count = 2 and then Is_Link (1, 20, 90_000)
             and then Is_Link (2, 40, 150_000),
             "infill linking by radio: the linking of the message 37 "
             & "replaces the stored one from the group its packet 136 "
             & "names (3.7.3.1 n)), " & Link_Image);
      Run_X (X);
      Check (Natural (EVC_Position.SOLR.Id.NID_BG) = 20,
             "infill linking by radio: the group 20 read, " & Link_Image);
      while X < 170_000 and then not Reaction loop
         X := X + 1_000;
         Run_X (X);
         Reaction := EVC_Position.Linking_Reaction_Requested
                       and then Natural (EVC_Position.Reaction) = 1;
      end loop;
      Check (Reaction,
             "infill linking by radio: the group 40 missing in its window, "
             & "the reaction of the 37's linking (3.16.2.6), at"
             & X'Image & ", " & Link_Image);

      Lay;
      Give_Radio_Message (1, M37 (50));
      Stand_X (300);
      Check (Own_Kept, "infill linking by radio: a group the linking does "
             & "not hold, the linking not taken, " & Link_Image);

      Lay;
      EVC_Core.Set_Mode_For_Test (M_FS, L2);
      Give_Radio_Message (1, M37 (20));
      Stand_X (300);
      Check (Own_Kept, "infill linking by radio: not taken in level 2 "
             & "(4.8.3), " & Link_Image);
      EVC_Core.Initialise;
   end Scenario_Infill_Linking_By_Radio;

   --  A.3.4.1.3 [8] against 3.12.3.4.7.1: the MA of the RBC to 800 m,
   --  the train standing at 120 m. A fixed text starting at 100 + Start_D
   --  metres or in FS, one of the two enough (3.12.3.4.3.1): shown at
   --  once in FS; ended after 3 s without the driver's acknowledgement,
   --  its service brake (Q_TEXTCONFIRM 2, 3.12.3.4.7). The MA then
   --  shortened to 400 m: decision: A.3.4.1.3 [8] to its letter, the
   --  start location alone judged, so a text starting beyond the new SvL
   --  is deleted with its brake, unacknowledged; one starting in rear of
   --  it stays shown and braking until acknowledged (3.12.3.4.7.1,
   --  3.14.1.7.5)
   procedure Scenario_Text_Braking_Shortened is
      SBC : constant Natural := Natural (TIU_SBC);
      function Commanded return Boolean is ((Last_TIU / SBC) mod 2 = 1);
      function Image return String is
        ("texts" & EVC_Text_Messages.Displayed'Image & " brake "
         & EVC_Text_Messages.Service_Brake'Image & " TIU"
         & Natural'Image (Last_TIU mod 256) & " EOA"
         & SI.Current.MA.EOA'Image);
      procedure Braking (Start_D : Natural; Deleted : Boolean) is
         Name : constant String :=
           "braking text from" & Natural'Image (100 + Start_D) & " m: ";
         Id   : Natural := 0;
      begin
         Start_L2;
         Run_X (11_000);
         Give_Radio_Message (1, MA_Message (10, MA_Of ((300, 400)), Stamp));
         Stand_X (100);
         Run_X (12_000);
         Give_Radio_Message
           (1, Text_At_Message (10, Start_D, L => 32_767, Confirm => 2,
                                Start_Mode => 0, T_S => 3));
         Stand_X (200);
         Check (EVC_Text_Messages.Displayed = 1
                and then not EVC_Text_Messages.Service_Brake
                and then EVC_Text_Messages.Shown (1),
                Name & "shown in FS before its start location, one start "
                & "sub-condition enough (3.12.3.4.3.1); " & Image);
         if EVC_Text_Messages.Shown (1) then
            Id := Natural (EVC_Text_Messages.Shown_Output (1).Id);
         end if;
         Stand_X (4_000);
         Check (EVC_Text_Messages.Displayed = 1
                and then EVC_Text_Messages.Service_Brake and then Commanded,
                Name & "its time ended, not acknowledged: still shown, its "
                & "service brake commanded (3.12.3.4.7, 3.12.3.4.7.1); "
                & Image);
         Give_Radio_Message (1, MA_Message (10, MA_Of ((200, 100)), Stamp));
         Stand_X (200);
         if Deleted then
            Check (SI.Current.MA.EOA = 40_000
                   and then EVC_Text_Messages.Displayed = 0
                   and then not EVC_Text_Messages.Service_Brake
                   and then not Commanded,
                   Name & "the MA shortened to 400 m: the text, starting "
                   & "beyond the new SvL, deleted and its brake released "
                   & "without an acknowledgement (A.3.4.1.2 b), A.3.4.1.3 "
                   & "[8]); " & Image);
         else
            Check (SI.Current.MA.EOA = 40_000
                   and then EVC_Text_Messages.Displayed = 1
                   and then EVC_Text_Messages.Service_Brake
                   and then Commanded,
                   Name & "the MA shortened to 400 m: the text, starting "
                   & "in rear of the new SvL, unchanged: shown, its brake "
                   & "kept (A.3.4.1.3 [8], 3.12.3.4.7.1, 3.14.1.8); "
                   & Image);
            Input (DMI, Frame (16#40#, (2, 2, 0, Byte (Id mod 256), 0)));
            Stand_X (200);
            Check (EVC_Text_Messages.Displayed = 0
                   and then not EVC_Text_Messages.Service_Brake
                   and then not Commanded,
                   Name & "acknowledged: removed, its brake released "
                   & "(3.12.3.4.3.2 a), 3.14.1.7.5); " & Image);
         end if;
      end Braking;
   begin
      Braking (Start_D => 500, Deleted => True);
      Braking (Start_D => 200, Deleted => False);
      EVC_Core.Initialise;
   end Scenario_Text_Braking_Shortened;

   --  5.11.4.3: a transition to level 0 while in PT goes to D085 of
   --  5.11.2.2: valid Train Data, the level 0: UN (D090, A145, 4.6.3
   --  [77]). In level 2 the RBC, after the recognition of the exit from
   --  TR (message 6, 4.8.4 [1]), sends the announcement of a transition
   --  to level 0 (an immediate order is rejected in PT, 4.8.4 [5]); the
   --  train rolls forward over its location within D_NVROLL
   procedure Scenario_PT_Level_0 is
      --  message 24 with packet 41: level 0 at D_M metres from the group
      --  10, the LRBG
      function Level_0_Order (D_M : Natural) return Byte_Array is
         W  : Writer_T;
         V  : ETCS_Message.Value_Array := (others => 0);
         OK : Boolean;
         P  : TP41.Packet_T := Order_L2 (D_M);
      begin
         V (3) := Unsigned_64 (Stamp);
         V (5) := 123;
         V (6) := 10;
         Start_Message (W, MCat.Track_M24, V);
         P.Q_DIR := 2;
         P.M_LEVELTR := ETCS_Variables.M_LEVELTR_Level_0;
         TP41.Encode (P, W, OK);
         Check (OK, "PT, level 0: packet 41 encoded");
         return Message_Bytes (W);
      end Level_0_Order;
      Front : Integer_64;
   begin
      Start_L2;
      Run_X (15_000);
      EVC_Core.Set_Mode_For_Test (M_TR, L2);
      Stand_X (200);
      Input (DMI, Frame (EVC_DMI_Port.MSG_DRIVER_ACTION, (2, 1, 0, 0, 0)));
      Stand_X (200);
      Give_Radio_Message (1, Header_Message (MCat.Track_M6));
      Stand_X (200);
      Check (EVC_Core.Mode = M_PT and then EVC_Train_Data.Valid,
             "PT, level 0: PT in level 2, the exit from TR recognised");
      Give_Radio_Message
        (1, Level_0_Order (Natural (ETCS_Variables.D_LEVELTR_Now_The_Level_Transition)));
      Stand_X (200);
      Check (EVC_Levels.Level = L2 and then not EVC_Levels.Announced
             and then EVC_Core.Mode = M_PT,
             "PT, level 0: the immediate order rejected in PT (4.8.4 [5])");
      --  the location 1 m ahead of the estimated front end
      Front := Integer_64 (EVC_Position.Estimated_Front);
      Give_Radio_Message (1, Level_0_Order (Natural (Front / 100) + 1));
      Stand_X (200);
      Check (EVC_Levels.Announced and then EVC_Levels.Announced_Level = L0
             and then EVC_Levels.Level = L2 and then EVC_Core.Mode = M_PT,
             "PT, level 0: the announcement taken in PT (4.8.4 [1] [5])");
      Step_X (150);
      Stand_X (300);
      Check (EVC_Levels.Level = L0 and then EVC_Core.Mode = M_UN,
             "5.11.4.3, 5.11.2.2 D085, D090, A145, 4.6.3 [77]: the level 0 "
             & "taken in PT, mode UN, got " & EVC_Core.Mode'Image);
      Check (DMI_Mode_Byte = Natural (EVC_DMI_Port.Mode_Code (M_UN))
             and then EVC_Levels.Valid
             and then DMI_Level_Byte
                      = Natural (EVC_DMI_Port.Level_Code
                                   (EVC_Levels.Status, L0)),
             "5.11.4.3: the driver is shown UN in level 0, got mode"
             & Img (DMI_Mode_Byte) & ", level" & Img (DMI_Level_Byte));
      EVC_Core.Initialise;
   end Scenario_PT_Level_0;

   --  Message 24 referring to the group NID_BG with packet 180, the
   --  toggle on order after Delay_S or the toggle off order
   function Toggle (On      : Boolean;
                    Delay_S : Natural := 1;
                    NID_BG  : Natural := 10) return Byte_Array
   is
      W  : Writer_T;
      V  : ETCS_Message.Value_Array := (others => 0);
      OK : Boolean;
   begin
      V (3) := Unsigned_64 (Stamp);
      V (5) := 123;
      V (6) := Unsigned_64 (NID_BG);
      Start_Message (W, MCat.Track_M24, V);
      if On then
         ETCS_Track_Packets.P180.Encode
           ((Q_DIR => 2, Q_LSSMA => ETCS_Variables.Q_LSSMA_Toggle_On,
             Has_T_LSSMA => True,
             T_LSSMA => ETCS_Variables.T_LSSMA_T (Delay_S),
             others => <>), W, OK);
      else
         ETCS_Track_Packets.P180.Encode
           ((Q_DIR => 2, Q_LSSMA => ETCS_Variables.Q_LSSMA_Toggle_Off,
             others => <>), W, OK);
      end if;
      Check (OK, "LSSMA under a stop: packet 180 encoded");
      return Message_Bytes (W);
   end Toggle;

   procedure Scenario_Store_Full_Radio is
      MA_0   : EVC_Movement_Authority.MA_T;
      G_0    : Natural;
      Count, Error, Acks : Natural := 0;
      --  the reaction (the service brake) requested in the message's
      --  cycle, and the service brake on the train interface then
      Req_1  : Boolean := False;
      SB_1   : Boolean := False;

      --  The service brake commanded on the train interface
      function SB_On return Boolean is
        (TIU_Out /= 16#FFFF# and then TIU_Out mod 256 / 2 mod 2 = 1);

      --  Message 3 of the group 10: the MA of (150, 100) m (within its
      --  gradients, 310 m), an SSP and Packets packets 21 of 31 gradients
      --  each from the group on, and Last gradients more in a packet of
      --  their own if Last is not 0 (the store holds
      --  EVC_Track_Description.Gradient_Capacity, 100: three packets and
      --  7 fill it, three and 8 are one beyond); without With_MA a
      --  message 24 of the same packets without the MA
      function Message (Packets : Positive; Ack : Boolean := True;
                        Ago_Ms  : Natural := 0;
                        Last    : Natural := 0;
                        With_MA : Boolean := True) return Byte_Array is
         W  : Writer_T;
         V  : ETCS_Message.Value_Array := (others => 0);
         OK : Boolean;
         L  : Grad_List (1 .. 32) := (others => (10, 1));
         R  : Grad_List (1 .. Last + 1) := (others => (10, 1));
      begin
         L (1) := (0, 1);
         L (32) := (10, End_Mark);
         R (1) := (0, 1);
         R (R'Last) := (10, End_Mark);
         V (3) := Unsigned_64 (Stamp (Ago_Ms));
         V (4) := (if Ack then 1 else 0);
         V (5) := 123;
         V (6) := 10;
         if With_MA then
            Start_Message (W, MCat.Track_M3, V);
            T15.Encode (To_P15 (MA_Of ((150, 100))), W, OK);
            Check (OK, "store full, radio: packet 15 encoded");
         else
            Start_Message (W, MCat.Track_M24, V);
         end if;
         T27.Encode (SSP ((1 => (0, 100, False))), W, OK);
         for K in 1 .. Packets loop
            T21.Encode (Grad (L), W, OK);
         end loop;
         if Last > 0 then
            T21.Encode (Grad (R), W, OK);
         end if;
         Check (OK, "store full, radio: the packets encoded");
         return Message_Bytes (W);
      end Message;

      --  Two cycles at standstill, the error reports and the
      --  acknowledgements (message 146) of each added up
      procedure Step is
         C, E : Natural;
         M    : ETCS_Message.Message_T;
         St   : ETCS_Message.Status_T;
         use type ETCS_Message.Status_T;
      begin
         for K in 1 .. 2 loop
            Stand;
            if K = 1 then
               Req_1 := EVC_Position.Linking_Reaction_Requested;
               SB_1 := SB_On;
            end if;
            for N in 1 .. Radio_Outputs loop
               Decode_Radio_Message (N, M, St);
               if St = ETCS_Message.Accepted
                 and then M.Kind = MCat.Train_M146
               then
                  Acks := Acks + 1;
               end if;
            end loop;
            Balise_Error_Reports (0, C, E);
            Count := Count + C;
            if C > 0 then
               Error := E;
            end if;
         end loop;
      end Step;
   begin
      Start_L2;
      Run_X (11_000);
      Give_Radio_Message (1, Radio_MA (10, (1_000, 1_000)));
      Run_X (12_000);
      MA_0 := EVC_Movement_Authority.MA;
      G_0 := EVC_Track_Description.Gradients_Count;
      --  the control: the same gradients without room in a message 24
      --  without an MA, received at standstill: refused and reported,
      --  no brake, nothing shortened (3.16.3.1.1.2)
      Give_Radio_Message (1, Message (3, Last => 8, With_MA => False));
      Step;
      Check (Count = 1 and then Error = 3 and then not Req_1
             and then not SB_1 and then not SB_On
             and then not EVC_Movement_Authority.MA.Withdrawn
             and then EVC_Movement_Authority."=" (EVC_Movement_Authority.MA,
                                                 MA_0)
             and then EVC_Track_Description.Gradients_Count = G_0,
             "store full, radio: the control, a refused message without a "
             & "shortening at standstill: reported, no brake, the MA kept; "
             & "reports" & Natural'Image (Count) & ", withdrawn "
             & Boolean'Image (EVC_Movement_Authority.MA.Withdrawn));
      Count := 0;
      Give_Radio_Message (1, Message (3, Last => 8));
      Step;
      --  its MA to 250 m shortens the one to 2000 m (3.8.5.1.3): no room
      --  even after its deletion, so the service brake too (decision: the
      --  user, 2026-12-17), "Balise read error" shown
      Check (Req_1,
             "store full, radio: refused with a shortened MA, the service "
             & "brake requested besides the report (decision: the user, "
             & "2026-12-17)");
      Check (EVC_Movement_Authority.MA.Msg = MA_0.Msg
             and then EVC_Track_Description.Gradients_Count = G_0
             and then EVC_Track_Description.Lost = 0,
             "store full, radio: 101 gradients for a store of 100, the "
             & "message refused as a whole, its shorter MA not taken "
             & "(3.16.1.1, 3.16.1.4); gradients"
             & Natural'Image (EVC_Track_Description.Gradients_Count)
             & ", before" & Natural'Image (G_0));
      Check (Count = 1 and then Error = 3 and then Acks = 0,
             "store full, radio: the RBC informed, packet 4 M_ERROR 3 "
             & "(3.16.3.1.1.2, 7.5.1.64), the acknowledgement it asked for "
             & "not sent (3.16.3.5.1); reports" & Natural'Image (Count)
             & ", M_ERROR" & Natural'Image (Error) & ", acknowledgements"
             & Natural'Image (Acks));
      --  received at standstill: the location based information
      --  shortened to the train by the next cycle (3.16.2.4.4.2 by
      --  analogy, A.3.4.1.3 [11]), no service brake on the train
      --  interface for a train that stands (decision: the user,
      --  2026-12-17, "a shortening never gets ignored"; 4.4.21.1.12
      --  shortens a train at standstill at once, without the brake)
      Check (not SB_1 and then EVC_Movement_Authority.MA.Withdrawn
             and then not SB_On,
             "store full, radio: a refused shortening received at "
             & "standstill, the MA withdrawn to the train by the next "
             & "cycle, no brake; brake in the message's cycle "
             & Boolean'Image (SB_1) & ", withdrawn "
             & Boolean'Image (EVC_Movement_Authority.MA.Withdrawn));
      --  the driver moves off: the withdrawn EOA at the train is
      --  supervised, not the longer MA: the brakes and the traction cut
      --  off at once (the target speed monitoring of 3.13.10.4, the EOA
      --  withdrawn without a release speed, A.3.4.1.3 [11]), the mode
      --  kept
      Stand;
      Step_X (300);
      Check (TIU_Out /= 16#FFFF#
             and then TIU_Out mod 256 mod 8 = 7
             and then EVC_Core.Mode = M_FS,
             "store full, radio: moving off after the withdrawal, the "
             & "emergency and service brakes and the traction cut-off "
             & "commanded; TIU" & Natural'Image (TIU_Out));
      Stand;
      Give_Radio_Message (1, Message (3, Last => 7));
      Step;
      Check (not EVC_Movement_Authority."=" (EVC_Movement_Authority.MA, MA_0)
             and then EVC_Track_Description.Gradients_Count = 100
             and then EVC_Track_Description.Lost = 0 and then Count = 1
             and then Acks = 1,
             "store full, radio: the control, 100 gradients taken with the "
             & "shorter MA, the store full, no report; gradients"
             & Natural'Image (EVC_Track_Description.Gradients_Count)
             & ", reports" & Natural'Image (Count) & ", acknowledgements"
             & Natural'Image (Acks) & ", MA of message"
             & Natural'Image (EVC_Movement_Authority.MA.Msg));
      Check (not Req_1,
             "store full, radio: the control taken, no service brake");
      --  two messages refused in one cycle (their time stamps in order,
      --  3.16.3.3.3): each reported, neither acknowledged (3.16.3.1.1.2,
      --  3.16.3.5.1)
      Count := 0;
      Acks := 0;
      Run_X (14_000);
      Give_Radio_Message (1, Message (4, Ago_Ms => 200));
      Give_Radio_Message (1, Message (4, Ago_Ms => 100));
      Step;
      Check (Count = 2 and then Error = 3 and then Acks = 0
             and then EVC_Track_Description.Lost = 0,
             "store full, radio: two messages refused in one cycle, two "
             & "reports, no acknowledgement (3.16.3.1.1.2, 3.16.3.5.1); "
             & "reports" & Natural'Image (Count) & ", acknowledgements"
             & Natural'Image (Acks));
      --  the control: one accepted asking for an acknowledgement, one
      --  refused asking for none in the same cycle: the accepted one's
      --  sent
      Count := 0;
      Acks := 0;
      Run_X (16_000);
      Give_Radio_Message (1, Message (1, Ago_Ms => 200));
      Give_Radio_Message (1, Message (4, Ack => False, Ago_Ms => 100));
      Step;
      Check (Count = 1 and then Acks = 1
             and then EVC_Track_Description.Lost = 0,
             "store full, radio: a message refused, one accepted in the same "
             & "cycle acknowledged, the refused one reported (3.16.3.5.1); "
             & "reports" & Natural'Image (Count)
             & ", acknowledgements" & Natural'Image (Acks));
   end Scenario_Store_Full_Radio;

   --  Message 3 referring to the group 10 with the MA M, an SSP, a
   --  gradient and a mode profile LS from the group over 1000 m
   function LS_MA (M : T12.Packet_T) return Byte_Array is
      W  : Writer_T;
      V  : ETCS_Message.Value_Array := (others => 0);
      OK : Boolean;
      P  : ETCS_Track_Packets.P80.Packet_T;
   begin
      V (3) := Unsigned_64 (Stamp);
      V (5) := 123;
      V (6) := 10;
      Start_Message (W, MCat.Track_M3, V);
      T15.Encode (To_P15 (M), W, OK);
      T21.Encode (Grad ((1 => (0, 0))), W, OK);
      T27.Encode (SSP ((1 => (0, 100, False))), W, OK);
      P.Q_DIR := 1;
      P.Q_SCALE := 1;
      P.D_MAMODE := 0;
      P.M_MAMODE := ETCS_Variables.M_MAMODE_Limited_Supervision;
      P.V_MAMODE := 8;
      P.L_MAMODE := 1000;
      P.L_ACKMAMODE := 100;
      P.Q_MAMODE := 0;
      P.N_ITER := 0;
      ETCS_Track_Packets.P80.Encode (P, W, OK);
      Check (OK, "LSSMA under a stop: the MA encoded");
      return Message_Bytes (W);
   end LS_MA;

   --  4.8.3, the row "LSSMA display toggle on order", From RBC, level 2:
   --  A [3] [5], note [5] "rejected if emergency stop(s) have been
   --  accepted and are not yet revoked or deleted onboard"; the row of
   --  the toggle off order is A without [5]. In LS at standstill at 200
   --  m with an MA to 800 m: a toggle on order (T_LSSMA 1 s) taken; a
   --  conditional stop beyond the SvL accepted (3.10.2.2 b 3rd bullet,
   --  Q_EMERGENCYSTOP 1); a toggle off order taken; a toggle on order
   --  rejected; the stop revoked (message 18), a toggle on order taken
   procedure Scenario_LSSMA_Under_Stop is
      M      : constant T12.Packet_T := MA_Of ((300, 400), 600);
      NID, Q : Integer;
   begin
      EVC_LS_Display.Clear;
      Start_L2;
      Run_X (11_000);
      Give_Radio_Message (1, LS_MA (M));
      Run_X (20_000);
      Stand_X (1_000);
      EVC_Core.Set_Mode_For_Test (M_LS, L2);
      Stand_X (100);
      Give_Radio_Message (1, Toggle (True));
      Stand_X (2_100);
      Check (EVC_Core.Mode = M_LS and then EVC_LS_Display.Toggled_On,
             "LSSMA under a stop: without a stop the toggle on order of the "
             & "RBC taken in level 2 (4.8.3, A)");

      Give_Radio_Message (1, Emergency_Message (MCat.Track_M15, 5, 800));
      Stand_X (100);
      Stop_Ack (NID, Q);
      Stand_X (100);
      Check (NID = 5 and then Q = 1 and then RA.Emergency_Stops = 1
             and then SI.Current.MA.EOA = 80_000,
             "LSSMA under a stop: a conditional stop beyond the SvL "
             & "accepted, the EOA unchanged (3.10.2.2 b 3rd bullet)");
      Give_Radio_Message (1, Toggle (False));
      Stand_X (200);
      Check (not EVC_LS_Display.Toggled_On,
             "LSSMA under a stop: the toggle off order taken (4.8.3, A "
             & "without [5])");
      Give_Radio_Message (1, Toggle (True));
      Stand_X (2_000);
      Check (EVC_Core.Mode = M_LS and then not EVC_LS_Display.Toggled_On
             and then not EVC_LS_Display.Order_Pending,
             "LSSMA under a stop: the toggle on order rejected while the "
             & "stop is accepted and not revoked (4.8.3 [5])");

      Give_Radio_Message (1, Emergency_Message (MCat.Track_M18, 5));
      Stand_X (200);
      Give_Radio_Message (1, Toggle (True));
      Stand_X (2_000);
      Check (RA.Emergency_Stops = 0 and then EVC_Core.Mode = M_LS
             and then EVC_LS_Display.Toggled_On,
             "LSSMA under a stop: after the revocation the toggle on order "
             & "taken again (4.8.3 [5])");
      EVC_LS_Display.Clear;
      EVC_Core.Initialise;
   end Scenario_LSSMA_Under_Stop;

   --  4.8.3, the row "LSSMA display toggle on order", From RBC: R [2] in
   --  level 1, A [3] [5] in level 2; 4.8.5.6 b): the order released at
   --  the transition judged by the rules of new information, so by [5].
   --  A conditional stop beyond the SvL accepted in level 2 LS (3.10.2.2
   --  b) and kept through the transition to level 1 (no mode entered:
   --  the stops are deleted only by the entries of the modes, 4.10.1.3,
   --  EVC_Radio_Authority.Mode_Changed); the group 20 at 250 m announces
   --  level 2 at 400 m, the RBC's toggle on order (T_LSSMA 1 s) is held;
   --  at the transition in LS it is rejected: the LSSMA stays off. The
   --  same with the stop revoked (message 18) before: shown
   procedure Scenario_LSSMA_Held_Under_Stop is
      procedure Run (With_Stop : Boolean; Held, Shown : out Boolean) is
      begin
         EVC_LS_Display.Clear;
         Start_L2;
         Run_X (11_000);
         Give_Radio_Message (1, LS_MA (MA_Of ((300, 400), 600)));
         Run_X (20_000);
         Stand_X (1_000);
         EVC_Core.Set_Mode_For_Test (M_LS, L2);
         Stand_X (100);
         Give_Radio_Message (1, Emergency_Message (MCat.Track_M15, 5, 800));
         Stand_X (200);
         if not With_Stop then
            Give_Radio_Message (1, Emergency_Message (MCat.Track_M18, 5));
            Stand_X (200);
         end if;
         Check (RA.Emergency_Stops = (if With_Stop then 1 else 0),
                "LSSMA held under a stop: the conditional stop accepted "
                & "(3.10.2.2 b), revoked when asked; stops"
                & Natural'Image (RA.Emergency_Stops));
         EVC_Core.Set_Mode_For_Test (M_LS, L1);
         Add_Group (Group (20, 250));
         Carry (Track_N, 0, Order_L2 (150));
         Run_X (30_000);
         Give_Radio_Message (1, Toggle (True, 1, 20));
         Stand_X (200);
         Held := EVC_LS_Display.Order_Held
                 and then EVC_Levels.Level = L1
                 and then RA.Emergency_Stops = (if With_Stop then 1 else 0);
         Run_X (45_000);
         Stand_X (2_000);
         Shown := EVC_LS_Display.Toggled_On;
         Check (EVC_Levels.Level = L2 and then EVC_Core.Mode = M_LS,
                "LSSMA held under a stop: level 2 in LS reached; level "
                & Level_T'Image (EVC_Levels.Level) & ", mode "
                & Mode_T'Image (EVC_Core.Mode));
      end Run;
      Held, Shown : Boolean;
   begin
      Run (With_Stop => False, Held => Held, Shown => Shown);
      Check (Held and then Shown,
             "LSSMA held: without a stop the RBC's toggle on order held "
             & "in level 1 (4.8.3 [2]) and taken at the transition in LS "
             & "(4.8.5.5)");
      Run (With_Stop => True, Held => Held, Shown => Shown);
      Check (Held and then not Shown,
             "LSSMA held under a stop: the order held, rejected at its "
             & "release while the stop accepted in level 2 is not revoked "
             & "(4.8.3 [5], 4.8.5.6 b)); shown " & Boolean'Image (Shown));
      EVC_LS_Display.Clear;
      EVC_Core.Initialise;
   end Scenario_LSSMA_Held_Under_Stop;

   --  4.8.3, the row "LSSMA display toggle on order": From RBC No (a
   --  balise group, loop or RIU, 4.8.3.1.1) A in level 1 without [5];
   --  From RBC A [3] [5] in level 2. A conditional stop beyond the SvL
   --  accepted in level 2 LS (3.10.2.2 b): the RBC's toggle on order
   --  rejected (the control); the stop kept through the transition to
   --  level 1 (no mode entered, 4.10.1.3), an RIU's message 24 with the
   --  toggle on order (T_LSSMA 1 s) on a session of its own: taken, the
   --  LSSMA shown under the stop
   procedure Scenario_LSSMA_RIU_Under_Stop is
   begin
      EVC_LS_Display.Clear;
      Start_L2;
      Run_X (11_000);
      Give_Radio_Message (1, LS_MA (MA_Of ((300, 400), 600)));
      Run_X (20_000);
      Stand_X (1_000);
      EVC_Core.Set_Mode_For_Test (M_LS, L2);
      Stand_X (100);
      Give_Radio_Message (1, Emergency_Message (MCat.Track_M15, 5, 800));
      Stand_X (200);
      Give_Radio_Message (1, Toggle (True));
      Stand_X (2_000);
      Check (RA.Emergency_Stops = 1 and then EVC_Core.Mode = M_LS
             and then not EVC_LS_Display.Toggled_On,
             "LSSMA of an RIU under a stop: the RBC's toggle on order in "
             & "level 2 rejected while the stop is accepted (4.8.3 [5]); "
             & "stops" & Natural'Image (RA.Emergency_Stops));
      EVC_Core.Set_Mode_For_Test (M_LS, L1);
      EVC_Radio.Set_Peer (2, (NID_C => 123, NID_RBC => 77), 0,
                          ETCS_Catalogue.RIU);
      EVC_Radio.Set_State (2, EVC_Radio.Established);
      EVC_Radio.Set_Version (2, 48);
      Stand_X (100);
      Give_Radio_Message (2, Toggle (True));
      Stand_X (2_000);
      Check (RA.Emergency_Stops = 1 and then EVC_Levels.Level = L1
             and then EVC_Core.Mode = M_LS
             and then EVC_LS_Display.Toggled_On,
             "LSSMA of an RIU under a stop: the RIU's toggle on order in "
             & "level 1 taken under the stop kept from level 2 (4.8.3, From "
             & "RBC No: A without [5]); stops"
             & Natural'Image (RA.Emergency_Stops) & ", level "
             & Level_T'Image (EVC_Levels.Level) & ", shown "
             & Boolean'Image (EVC_LS_Display.Toggled_On));
      EVC_LS_Display.Clear;
      EVC_Core.Initialise;
   end Scenario_LSSMA_RIU_Under_Stop;

end EVC_Test_Authority;
