--  ETCS on-board (EVC)
--  Phase E5, the radio (see the specification).

with ETCS_Bits;
with ETCS_Message;
with ETCS_Message_Catalogue;
with ETCS_Variables;
with EVC_Config;
with EVC_Core;
with EVC_Modes;
with EVC_Ports;           use EVC_Ports;
with EVC_Radio;
with EVC_Radio_Acceptance;
with EVC_Radio_Authority;
with EVC_Received;
with EVC_Sessions;
with EVC_Test_Modes;
with EVC_Test_Support;    use EVC_Test_Support;
with Interfaces;          use Interfaces;

package body EVC_Test_Radio is

   package MCat renames ETCS_Message_Catalogue;
   use type ETCS_Message.Status_T;
   use type ETCS_Message_Catalogue.Message_Kind_T;
   use type ETCS_Variables.M_ERROR_T;
   use type ETCS_Variables.NID_RADIO_T;
   use type ETCS_Variables.T_TRAIN_T;
   use type EVC_Modes.Mode_T;
   use type EVC_Radio.RBC_Id_T;
   use type EVC_Radio.Session_Info_T;

   --  The joint: the port and the stubs. A connection event and messages
   --  go in (untagged, tagged on each session), nothing comes out, the
   --  halves are given what the port carried; inputs of a wrong shape
   --  are refused. Then the outbox: a message and the requests of the
   --  test leave on the RTM port and decode. The RBC contact information
   --  is kept over No Power, to be revalidated (4.10, 4.11). The
   --  single-session configuration (EVC_Config.Radio_Config_T, decision 2
   --  of doc/EVC-PLAN.md §13) is accepted and refuses what is sent on
   --  session 2.
   procedure Scenario_Radio_Joint is
      --  message 24 (general): no effect in either half (message 16
      --  would trip the train, 3.10.2.3)
      M24 : constant Byte_Array := Message_Of (MCat.Track_M24);
      --  the same, one time stamp later (3.16.3.3.3, e5/session)
      M24_Later : constant Byte_Array :=
        Message_Of (MCat.Track_M24, (3 => 1, others => 0));
      V   : ETCS_Message.Value_Array := (others => 0);
      M   : ETCS_Message.Message_T;
      S   : ETCS_Message.Status_T;
      Bad : Natural;
   begin
      --  the port's counts: no answer to the registration of 3.5.6.1 a)
      Auto_Register := False;
      EVC_Core.Initialise;
      EVC_Core.Tick (100);
      Take;
      Check (EVC_Radio.Sessions = 2
             and then EVC_Radio.Info (1) = EVC_Radio.No_Info
             and then not EVC_Radio.In_Communication,
             "radio: two sessions by default, none established");

      Give_Radio_Event (1, Connection_Set_Up);
      Input (RTM, M24);                        -- untagged: session 1
      Give_Radio_Message (1, M24_Later);
      Give_Radio_Message (2, M24);
      Bad := EVC_Core.Rejected (RTM);
      Give_Radio_Event (3, Connection_Lost);   -- no session 3
      Input (RTM, (RTM_Tag_Event, 1, 9));      -- no event 9
      Give_Radio_Message (0, M24);             -- no session 0
      Input (RTM, (RTM_Tag_Request, 1, 2));    -- a request is an output
      Check (EVC_Core.Rejected (RTM) = Bad + 4
             and then EVC_Core.Accepted (RTM) = 4
             and then EVC_Core.Overflowed (RTM) = 0,
             "radio: the port takes the event and the three messages,"
             & " refuses four inputs of a wrong shape");
      EVC_Core.Tick (100);
      Take;
      Check (Parsed and then Radio_Outputs = 0,
             "radio: nothing leaves on the RTM port (the stubs)");
      Check (EVC_Sessions.Events_Taken = 1
             and then EVC_Sessions.Messages_Taken = 3
             and then EVC_Radio_Authority.Messages_Taken = 3
             and then EVC_Received.Message_Count (ETCS_Message.Accepted) = 3,
             "radio: the event and the messages reach the session half,"
             & " the messages it passes the authority half");
      Check (EVC_Sessions.Cycles_Produced = 2
             and then EVC_Radio_Authority.Cycles_Produced = 2
             and then EVC_Sessions.Mode_Changes_Taken = 1
             and then EVC_Radio_Authority.Mode_Changes_Taken = 1
             and then EVC_Core.Mode = EVC_Modes.M_SB,
             "radio: the halves run every cycle, hear NP -> SB");

      --  the outbox: 156 Termination of a communication session, T_TRAIN
      --  1234, and the requests, as the halves will queue them
      V (3) := 1234;
      EVC_Radio.Send (1, Message_Of (MCat.Train_M156, V));
      EVC_Radio.Request_Set_Up (2, (NID_C => 5, NID_RBC => 300),
                                16#1234_5678_9ABC_DEF0#, False);
      EVC_Radio.Request_Release (1);
      EVC_Radio.Request_Registration (2, 16#ABCDEF#);
      Check (EVC_Radio.Info (1).Sent
             and then EVC_Radio.Info (1).Last_Sent = 1234,
             "radio: Send keeps T_TRAIN of the message sent (3.16.3)");
      EVC_Core.Tick (100);
      Take;
      Decode_Radio_Message (1, M, S);
      Check (Parsed and then Radio_Outputs = 4
             and then not Radio_Output (1).Request
             and then Radio_Output (1).Session = 1
             and then Radio_Output (1).Kind = 156
             and then S = ETCS_Message.Accepted
             and then M.Kind = MCat.Train_M156
             and then ETCS_Message.Value (M, ETCS_Variables.T_TRAIN) = 1234,
             "radio: message 156 on session 1 leaves and decodes");
      Check (Radio_Output (2).Request and then Radio_Output (2).Session = 2
             and then Radio_Output (2).Kind = 1
             and then Rec_Length (Radio_Output (2).Rec) = 16
             and then Request_Byte (2, 1) = 5
             and then Request_Byte (2, 2) = 0
             and then Request_Byte (2, 3) = 300 mod 256
             and then Request_Byte (2, 4) = 1
             and then Request_Byte (2, 5) = 16#F0#
             and then Request_Byte (2, 12) = 16#12#
             and then Request_Byte (2, 13) = 0,
             "radio: the set-up request (RBC, number, GSM-R)");
      Check (Radio_Output (3).Request and then Radio_Output (3).Kind = 2
             and then Rec_Length (Radio_Output (3).Rec) = 3
             and then Radio_Output (4).Kind = 3
             and then Request_Byte (4, 1) = 16#EF#
             and then Request_Byte (4, 3) = 16#AB#
             and then EVC_Radio.Queued = 0 and then EVC_Radio.Refused = 0,
             "radio: the release and the registration requests");

      --  4.10, 4.11: the RBC contact kept over No Power, invalid
      EVC_Radio.Set_Contact ((Known => True, Valid => True,
                              RBC   => (NID_C => 7, NID_RBC => 42),
                              Radio => 99));
      EVC_Core.Tick (100);
      EVC_Core.Power_Up;
      Check (EVC_Radio.Contact.Known and then not EVC_Radio.Contact.Valid
             and then EVC_Radio.Contact.RBC = (NID_C => 7, NID_RBC => 42)
             and then EVC_Radio.Contact.Radio = 99,
             "radio: the RBC contact kept over No Power, to be revalidated");
      --  4.11.1.1 table, RBC contact information (e5/onboard-misc, B272):
      --  no cold movement occurred (1 m, 3.15.8.1.1), the contact valid;
      --  4.11.1.3: a cold movement, it stays invalid
      Input (Odometer, Odometer_Payload (0, 0, 0, 0, 0, 0, 0, 1, 100));
      Cycle;
      Check (EVC_Radio.Contact.Known and then EVC_Radio.Contact.Valid
             and then EVC_Radio.Contact.RBC = (NID_C => 7, NID_RBC => 42)
             and then EVC_Radio.Contact.Radio = 99,
             "radio: no cold movement, the kept RBC contact valid "
             & "(4.11.1.1)");
      EVC_Core.Power_Up;
      Input (Odometer, Odometer_Payload (0, 0, 0, 0, 0, 0, 0, 1, 250));
      Cycle;
      Check (EVC_Radio.Contact.Known and then not EVC_Radio.Contact.Valid,
             "radio: a cold movement, the kept RBC contact stays invalid "
             & "(4.11.1.3)");
      EVC_Core.Initialise;
      Check (not EVC_Radio.Contact.Known,
             "radio: a new on-board has no RBC contact");

      --  one session only, by configuration
      EVC_Config.Set_Radio_For_Test ((Sessions => 1, others => <>));
      EVC_Core.Initialise;
      Check (EVC_Radio.Sessions = 1
             and then EVC_Radio.Usable (1) and then not EVC_Radio.Usable (2)
             and then EVC_Core.Configuration.Radio.Sessions = 1,
             "radio: the single-session configuration is accepted");
      EVC_Core.Tick (100);
      --  the registration request of 3.5.6.1 a) (e5/registration)
      Take;
      Give_Radio_Message (2, M24);
      EVC_Radio.Send (2, Message_Of (MCat.Train_M156, V));
      EVC_Radio.Request_Set_Up (2, (NID_C => 5, NID_RBC => 300), 1, True);
      EVC_Radio.Send (1, Message_Of (MCat.Train_M156, V));
      EVC_Core.Tick (100);
      Take;
      Check (EVC_Radio.Refused = 2 and then Radio_Outputs = 1
             and then Radio_Output (1).Session = 1
             and then EVC_Sessions.Messages_Taken = 1,
             "radio: one session: session 2 refused when sending, its"
             & " messages handed to the session half to judge");
      EVC_Config.Set_Radio_For_Test (EVC_Config.Default_Radio);
      EVC_Core.Initialise;
      Check (EVC_Radio.Sessions = 2, "radio: back to two sessions");
      Auto_Register := True;
   end Scenario_Radio_Joint;

   --  8.4.4.2.1: the receiver checks the length against L_MESSAGE; a
   --  message that fails is inconsistent (3.16.3.1.1 c) and the trackside
   --  is informed (3.16.3.1.1.2, M_ERROR 3, 7.5.1.64). The port takes the
   --  frame (EVC_Ports.Valid_RTM_Frame); EVC_Core records it as received
   --  (JRU event 3, SUBSET-027 record 9) and its refusal (JRU event 13),
   --  and gives it to no consumer (SUBSET-076 8040400_01 step 65: message
   --  24 with L_MESSAGE 1023)
   procedure Scenario_Radio_Length_Check is
      M24  : constant Byte_Array := Message_Of (MCat.Track_M24);
      Long : Byte_Array (1 .. M24'Length + 1) := (others => 0);
      Accepted, Taken : Natural;
   begin
      EVC_Core.Initialise;
      EVC_Core.Tick (100);
      Take;
      Give_Radio_Event (1, Connection_Set_Up);
      EVC_Core.Tick (100);
      Take;
      Accepted := EVC_Core.Accepted (RTM);
      Taken := EVC_Sessions.Messages_Taken;
      --  one byte more than its L_MESSAGE says
      Long (1 .. M24'Length) := M24;
      Check (not Valid_RTM (Long) and then Valid_RTM_Frame (Long),
             "length check: the frame's L_MESSAGE disagrees with it");
      Give_Radio_Message (1, Long);
      Check (EVC_Core.Accepted (RTM) = Accepted + 1,
             "length check: the port takes the frame (8.4.4.2.1 is the "
             & "on-board's check)");
      EVC_Core.Tick (100);
      Take;
      Check (JRU_Count (3) = 1 and then JRU_Count (13) = 1
             and then EVC_Sessions.Error_Noted
             and then EVC_Sessions.Error_Noted_Code = 3,
             "length check: recorded as received (record 9) and as "
             & "refused with M_ERROR 3 (3.16.3.1.1 c, 3.16.3.1.1.2), got"
             & Img (JRU_Count (3)) & Img (JRU_Count (13)));
      Check (EVC_Sessions.Messages_Taken = Taken
             and then EVC_Radio_Authority.Messages_Taken = 0,
             "length check: the message given to no consumer");
      --  the same message with its own length: taken
      Give_Radio_Message (1, M24);
      EVC_Core.Tick (100);
      Take;
      Check (JRU_Count (3) = 1 and then JRU_Count (13) = 0
             and then EVC_Sessions.Messages_Taken = Taken + 1,
             "length check: a consistent message 24 is taken");
   end Scenario_Radio_Length_Check;

   --  3.17.3.11 b): an unknown radio message from an RBC of 3.Y, Y above
   --  0, is not a message data consistency error: recorded as received (SUBSET-027 record 9),
   --  its content ignored, no JRU 13 and no report (SUBSET-076 8040400_01
   --  step 64, NID_MESSAGE 254). 3.16.1.1.1: a spare value in a known
   --  message is one: reported with M_ERROR 3 and recorded as refused
   procedure Scenario_Radio_Unknown_Message is
      Unknown : Byte_Array := Message_Of (MCat.Track_M24);
      Taken   : Natural;
   begin
      EVC_Core.Initialise;
      EVC_Core.Tick (100);
      Take;
      Give_Radio_Event (1, Connection_Set_Up);
      EVC_Core.Tick (100);
      Take;
      Taken := EVC_Sessions.Messages_Taken;
      --  the RBC of the sequence, M_VERSION 3.15 (8.4.4.1.1: from an RBC
      --  of 3.0 the message is an invalid value, EVC_Test_Sessions)
      EVC_Radio.Set_Version (1, 63);
      Unknown (Unknown'First) := 254;
      Give_Radio_Message (1, Unknown);
      EVC_Core.Tick (100);
      Take;
      Check (JRU_Count (3) = 1 and then JRU_Count (13) = 0
             and then not EVC_Sessions.Error_Noted,
             "unknown message: recorded as received (record 9), no "
             & "radio error and no report (3.17.3.11 b), got"
             & Img (JRU_Count (3)) & Img (JRU_Count (13)));
      Check (EVC_Sessions.Messages_Taken = Taken
             and then EVC_Radio_Authority.Messages_Taken = 0,
             "unknown message: its content ignored");
      declare
         W : Writer_T;
      begin
         Start_Message (W, MCat.Track_M24, (others => 0));
         ETCS_Bits.Write (W, 8, 200);   -- NID_PACKET
         ETCS_Bits.Write (W, 2, 3);     -- Q_DIR spare
         ETCS_Bits.Write (W, 13, 40);   -- L_PACKET
         ETCS_Bits.Fill (W, 17, One => True);
         Give_Radio_Message (1, Message_Bytes (W));
      end;
      EVC_Core.Tick (100);
      Take;
      Check (JRU_Count (3) = 1 and then JRU_Count (13) = 1
             and then EVC_Sessions.Error_Noted
             and then EVC_Sessions.Error_Noted_Code = 3,
             "spare value: recorded and reported with M_ERROR 3 "
             & "(3.16.1.1.1, 3.16.3.1.1.2), got"
             & Img (JRU_Count (3)) & Img (JRU_Count (13)));
   end Scenario_Radio_Unknown_Message;

   --  4.8.3.1.1 Table: "Acknowledgement of Train Data" and
   --  "Acknowledgement of session termination" A in every level, "Train
   --  Rejected", "Train Accepted", "SoM Position Report Confirmed by
   --  RBC" A in level 2 alone; 4.8.4.2 Table: the 8 A [2] in SB, A in FS,
   --  AD, LS, SR, OS, UN, TR, PT, SN, RV, R in PS, SH, SM, SL, NL; the
   --  39 A in every mode it can come in; the 40, 41 and 43 A [2] in SB
   --  alone. Through the on-board: in SB with the cab active, a session
   --  open and no level 2, the 8 is taken and the 41 rejected, the time
   --  stamp of both noted (3.16.3.4.1)
   procedure Scenario_Session_Rows is
      package A renames EVC_Radio_Acceptance;
      use type A.Verdict_T;
      function L2_SB (Mode  : EVC_Modes.Mode_T := EVC_Modes.M_SB;
                      Level : EVC_Modes.Level_T := EVC_Modes.L2;
                      Cab   : Boolean := True;
                      Valid : Boolean := True) return A.Context_T
      is ((Mode => Mode, Level_Valid => Valid, Level => Level,
           Cab_Active => Cab, others => <>));
      function V (K : MCat.Message_Kind_T; C : A.Context_T)
        return A.Verdict_T is (A.Verdict (A.Info_Of (K), C));
      Rejected, Taken : Natural;
      Stamp : Unsigned_64;
   begin
      for K in MCat.Message_Kind_T loop
         if K in MCat.Track_M40 | MCat.Track_M41 | MCat.Track_M43 then
            Check (V (K, L2_SB) = A.Accepted
                   and then V (K, L2_SB (Cab => False))
                            = A.Rejected
                   and then V (K, L2_SB (EVC_Modes.M_FS))
                            = A.Rejected
                   and then V (K, L2_SB (Level => EVC_Modes.L1))
                            = A.Rejected,
                   "session rows: " & K'Image & " A [2] in SB in level 2, R "
                   & "without a cab, in FS, in level 1 (4.8.3, 4.8.4)");
         end if;
      end loop;
      Check (V (MCat.Track_M8, L2_SB (EVC_Modes.M_FS, EVC_Modes.L1))
             = A.Accepted
             and then V (MCat.Track_M8, L2_SB (EVC_Modes.M_SH))
                      = A.Rejected
             and then V (MCat.Track_M8, L2_SB (EVC_Modes.M_TR))
                      = A.Accepted
             and then V (MCat.Track_M8, L2_SB (Cab => False))
                      = A.Rejected,
             "session rows: the 8 A in FS in level 1 and in TR, R in SH, "
             & "R in SB without a cab ([2])");
      Check (V (MCat.Track_M39, L2_SB (Cab => False, Valid => False))
             = A.Accepted
             and then V (MCat.Track_M39, L2_SB (EVC_Modes.M_SH))
                      = A.Accepted,
             "session rows: the 39 A in every level and in SB without a "
             & "cab, in SH");
      --  through the on-board: SB, the cab active, no level 2
      EVC_Test_Modes.Start_E4;
      Take;
      Establish_Session (1);
      Rejected := EVC_Sessions.Messages_Rejected;
      Taken := EVC_Sessions.Messages_Taken;
      Give_Radio_Message (1, Radio_Msg (MCat.Track_M8, Radio_Now));
      EVC_Core.Tick (100);
      Take;
      Check (EVC_Sessions.Messages_Taken = Taken + 1
             and then EVC_Sessions.Messages_Rejected = Rejected,
             "session rows: the 8 taken in SB with a cab (A [2])");
      Stamp := Radio_Now;
      Give_Radio_Message (1, Radio_Msg (MCat.Track_M41, Stamp));
      EVC_Core.Tick (100);
      Take;
      Check (EVC_Sessions.Messages_Rejected = Rejected + 1
             and then EVC_Radio.Info (1).Received
             and then Unsigned_64 (EVC_Radio.Info (1).Last_Received)
                      = Stamp,
             "session rows: the 41 rejected outside level 2 (4.8.3), its "
             & "time stamp noted (3.16.3.4.1), got"
             & Img (EVC_Sessions.Messages_Rejected - Rejected));
   end Scenario_Session_Rows;

end EVC_Test_Radio;
