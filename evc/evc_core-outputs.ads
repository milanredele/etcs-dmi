--  ETCS on-board (EVC)
--  The last step of the cycle, Produce_Outputs: the DMI frames (the
--  mode and level, the status, the on-board data, the texts and
--  indications), the TIU outputs, the key told to the loop reader (LTM
--  port), the radio messages drained to the RTM port and the juridical
--  records of the cycle's end. Writes
--  EVC_Outbox.Queue and the parent's "sent" state.

pragma Unevaluated_Use_Of_Old (Allow);

private package EVC_Core.Outputs
  with SPARK_Mode => On
is

   --  The local time at the on-board time Ms, seconds since 2000-01-01
   --  00:00:00 of the local calendar, for the time of day the driver is
   --  shown (MSG_STATUS, the text messages)
   function Local_Seconds (Ms : Unsigned_64) return Unsigned_64
     with Global => (UTC_Known, UTC_Seconds, EVC_Position.State,
                     EVC_Config.State);

   --  8a. JRU: the mode changed since the last report (event 1); the
   --  events of the levels (5.10, event 40) and of the mission (5.4,
   --  5.5, event 41) of the cycle
   procedure Record_Mode_Levels_Mission
     with Global => (Input  => (Current_Mode, Clock_Ms,
                                EVC_Levels.State, EVC_Mission.State,
                                EVC_Train_Data.State,
                                EVC_Driver_Requests.State),
                     In_Out => (Reported_Mode, EVC_Outbox.Queue));

   --  8b. DMI: the system status messages of the modes and of the
   --  protections of 3.14 (MSG_SYSTEM_STATUS): 4.4.15.1.1.3 the
   --  non-leading operation no longer permitted, 4.4.9.1.4 "Entering FS",
   --  4.4.12.1.7 "Entering OS"; 3.14.2.6, 3.14.3.4, 4.4.7.1.5.4 "Runaway
   --  movement"; 3.6.8.5, 3.6.8.6.2 "Odometer impaired"
   --  @req 3.6.8.5, 3.6.8.6.2, 3.18.3.3.1
   procedure Show_Mode_Indications
     with Global => (Input  => (Current_Mode, Brake_Output,
                                EVC_Mission.State, EVC_Odometry.State,
                                EVC_Stored_Information.State),
                     In_Out => (Entering_Shown, Runaway_Shown,
                                Odometer_Shown, EVC_Outbox.Queue));

   --  8b'. DMI: 3.12.2.4, the driver informed about every unsuitability
   --  of the route suitability data stored (the system status messages
   --  "Route unsuitable", 3.12.2.3 a) to c)), until its data are deleted
   --  @req 3.12.2.4
   procedure Show_Route_Unsuitable
     with Global => (Input  => (EVC_Track_Description.State,
                                EVC_Train_Data.State),
                     In_Out => (Unsuitable_Shown, EVC_Outbox.Queue));

   --  8b''. DMI: 3.16.2.4.9, the driver informed ("Trackside malfunction",
   --  the DMI's catalogue entry 3, 30 s from its start) when a balise
   --  group message taken in the cycle holds "default balise information"
   --  (packet 254). Decision: A.3.3.3, the message consistent (a group
   --  taken by EVC_Position is), the packet valid for the train's
   --  direction (Q_DIR) and accepted by the filters: 4.8.3 in every
   --  level, 4.8.4 not in NP, SF and IS, in SB only with a cab active
   --  (footnote [2]); the rest of the message is used as it is
   --  (3.16.2.4.9 asks only for the driver's information). The same for
   --  "default loop information" (3.16.2.4.8): a packet 254 of the loop
   --  message accepted in the cycle (3.4.5.2.1: the stored EOLM's
   --  NID_LOOP), valid for the train's orientation by the loop's
   --  (3.6.3.1.1 c)). Decision: a 254 after a packet 136 counts as well
   --  (the row of 4.8.3 has no infill line: it tells of the message)
   --  @req 3.16.2.4.9
   procedure Show_Trackside_Malfunction
     with Global => (Input  => (Current_Mode, EVC_Position.State,
                                EVC_Received.Store, EVC_Loop.State),
                     In_Out => EVC_Outbox.Queue);

   --  8c. DMI: the mode and the level (MSG_MODE_LEVEL; 4.4.2.1: a clear
   --  indication of the mode when the desk is open); 4.7.2: the
   --  acknowledgement of a mode proposed (the start of mission, 5.4.3.2
   --  S22 to S24) or asked by a procedure (5.7, 5.9, 5.11, 5.13, 5.19; the
   --  start of mission's first, which takes the driver's acknowledgement
   --  first), the level transition announced (5.10.1.3) and its
   --  acknowledgement (5.10.4), "override active" (5.8.3.7)
   --  @req 4.4.19.1.4
   procedure Send_Mode_Level
     with Global => (Input  => (Current_Mode, EVC_Levels.State,
                                EVC_Mission.State, EVC_Procedures.State,
                                EVC_Radio_Authority.State,
                                EVC_LS_Display.State),
                     In_Out => EVC_Outbox.Queue);

   --  8d. DMI: the system status messages of the procedures
   --  (the reason of a trip, 5.11; the reverse movement distances, 5.13;
   --  5.17), the text messages (3.12.3: shown with the hour and the
   --  minute of the on-board time, or removed)
   --  After the DMI's hello (DMI_Restarted, read before Send_VBC_List,
   --  its last reader, clears it): the texts displayed (Resend_Texts) in
   --  place of the cycle's starts of a text, then the system status
   --  messages the on-board sees displayed (Resend_Status_Entries)
   procedure Send_Procedure_Messages
     with Global => (Input  => (Clock_Ms, UTC_Known, UTC_Seconds,
                                EVC_Position.State, EVC_Config.State,
                                EVC_Procedures.State,
                                EVC_Text_Messages.State,
                                EVC_Sessions.State,
                                EVC_Radio_Authority.State,
                                EVC_JRU_Records.State, DMI_Restarted),
                     In_Out => EVC_Outbox.Queue);

   --  DMI MSG_DMI_HELLO: every text message displayed and not removed
   --  (EVC_Text_Messages.Shown), with the hour and the minute it was
   --  first shown at and the request for acknowledgement while one is
   --  awaited, so that the brake of 3.12.3.4.7 is released by the
   --  driver of the restarted DMI
   procedure Resend_Texts
     with Global => (Input  => (UTC_Known, UTC_Seconds, EVC_Position.State,
                                EVC_Config.State, EVC_Text_Messages.State),
                     In_Out => EVC_Outbox.Queue);

   --  DMI MSG_DMI_HELLO: the start of every entry displayed at the end of
   --  the last cycle (EVC_JRU_Records.Entry_Shown: the starts and ends
   --  sent, the acknowledgements and the ends the DMI reported) and not
   --  started or ended again in this cycle (EVC_Outbox.Status_Event)
   procedure Resend_Status_Entries
     with Global => (Input  => EVC_JRU_Records.State,
                     In_Out => EVC_Outbox.Queue);

   --  The SUBSET-027 message of the I-th text message record of the
   --  cycle when it is the start or the stop of a display: 16 and 17
   --  with Q_TEXT for a fixed text, 18 and 19 with L_TEXT and X_TEXT for
   --  a plain one (4.2.4.16 to 4.2.4.19); the record 255 of event 24
   --  follows it with the message's id and the other kinds (4.1.1.5)
   procedure Record_Text_Display (I : Positive)
     with Global => (Input  => (Clock_Ms, EVC_Text_Messages.State),
                     In_Out => EVC_Outbox.Queue),
          Pre => I <= EVC_Text_Messages.Event_Count;

   --  8e. JRU: the records of the procedures of chapter 5
   --  (event 23) and of the text messages (3.12.3, event 24)
   procedure Record_Procedures
     with Global => (Input  => (Clock_Ms, EVC_Procedures.State,
                                EVC_Text_Messages.State),
                     In_Out => EVC_Outbox.Queue);

   --  8f. DMI: MSG_STATUS. SUBSET-026 3.6.6: the geographical position,
   --  while it is known, and once "unknown" when it stops (the DMI shows
   --  it on request); the brake indication (3.14.1.9, 3.14.2.6,
   --  3.14.3.4) and the time to Indication (3.13.10.3.10), whenever they
   --  change; the reversing possible (5.13), the tunnel stopping area
   --  (5.18.8). D, Text_SB, Text_EB: the brake demands of the procedures
   --  and of the text messages. The release request of the protections'
   --  brake is not sent while a text to be acknowledged started before
   --  it awaits the driver (EVC_Text_Messages.Ack_Awaited), the brake
   --  shown as awaiting an acknowledgement meanwhile: the DMI queues by
   --  arrival and the text came first (DMI 5.4.1.9); a text started
   --  after the request does not keep it back; once sent it stays, and
   --  the texts wait behind it (Asked). Not for the procedures' request
   --  (D.Ack_Required), which holds the texts whatever was sent: both
   --  would wait
   --  @req 3.5.7.1, 5.22.4.1
   procedure Send_Status (D                : EVC_Procedures.Brake_Demand_T;
                          Text_SB, Text_EB : Boolean)
     with Global => (Input  => (Current_Mode, Clock_Ms, UTC_Known,
                                UTC_Seconds, EVC_Config.State,
                                Brake_Output, SDM_Result, EVC_Levels.State,
                                EVC_Procedures.State, EVC_Text_Messages.State,
                                EVC_Stored_Information.State,
                                EVC_Position.State, EVC_Sessions.State,
                                EVC_Sessions.Contact),
                     In_Out => (Geo_Sent, Status_Brake_Sent,
                                Status_TTI_Sent, Status_Rev_Sent,
                                Status_Slip_Sent, Status_BMM_Sent,
                                Status_SM_Sent,
                                Status_Tunnel_Sent, Status_Radio_Sent,
                                EVC_Outbox.Queue));

   --  The train bits of MSG_ONBOARD (dmi_protocol.ads): standstill and
   --  the speed not above the limit for triggering the override (5.8,
   --  Update_Position), the non-leading and passive shunting inputs
   --  (4.4.15, 4.4.20), the "BTM alarm reaction inhibition" (5.22.4.1)
   --  and the type of Train Data entry (SUBSET-034 2.6.1.1, DMI 11.3.9.6)
   function Train_Bits return Bits_T
     with Global => (Standstill, Below_Override, TIU_Now,
                     TIU_Known_Now, TIU_Value_Now,
                     EVC_Procedures.State);

   --  The national bits of MSG_ONBOARD: the room for a VBC and a VBC
   --  stored (3.15.9, DMI Table 36 #5, #6), the driver
   --  ID changeable while running (M_NVDERUN) and the adhesion by the
   --  driver (Q_NVDRIVER_ADHES), A.3.2
   function National_Bits return Bits_T
     with Global => (EVC_National_Values.State, EVC_VBC.State);

   --  The session byte of MSG_ONBOARD: a session established with the
   --  supervising RBC (2), or one being established (1, 3.5.3.8)
   --  and 3 when that session is the only one and the RBC's system version
   --  is above 2.2 (M_VERSION 2#010_0010#; DMI Table 33 #11)
   function Session_Byte return EVC_Bytes.Byte
     with Global => EVC_Radio.State;

   --  8g. DMI: MSG_ONBOARD (dmi_protocol.ads) every cycle, from what the
   --  on-board knows: the validity of the level, the position and the
   --  data of the start of mission (5.4), the train and national bits;
   --  the fields of the later phases are 0, "nothing known"
   --  @req 5.4.3.2 S21, 5.4.3.2 D2, 5.17.2.2 S6, 5.11.2.2 D130, 5.11.2.2 S130
   --  @req 5.11.2.2 S140, 5.4.5.3 i)
   procedure Send_Onboard
     with Global => (Input  => (Current_Mode, Standstill, Below_Override,
                                 TIU_Now, TIU_Known_Now, TIU_Value_Now,
                                EVC_Procedures.State,
                                EVC_National_Values.State,
                                EVC_Levels.State, EVC_Position.State,
                                EVC_Mission.State, EVC_Train_Data.State,
                                EVC_Radio_Authority.State,
                                EVC_Radio.State, EVC_Sessions.State,
                                EVC_Level_Sessions.State,
                                 EVC_Odometry.State, EVC_VBC.State),
                     In_Out => EVC_Outbox.Queue);

   --  SUBSET-026 3.18.4.3.6.2: the list of GSM-R
   --  networks offered to the driver, in the cycle the driver elected
   --  to modify the network (DMI MSG_RADIO_NETWORKS)
   --  @req 3.18.4.3.6.2
   procedure Send_Networks
     with Global => (Input  => (EVC_Radio.State, EVC_Sessions.State),
                     In_Out => EVC_Outbox.Queue);

   --  3.15.9: the Virtual Balise Covers stored, to the DMI's data view
   --  when the store changed (DMI MSG_VBC_LIST, DMI Table 45) and after
   --  the DMI's hello (DMI_Restarted, cleared here: the last reader)
   procedure Send_VBC_List
     with Global => (In_Out => (EVC_VBC.State, EVC_Outbox.Queue,
                                DMI_Restarted)),
          Post   => not DMI_Restarted;

   --  DMI 11.7.1.4: the RBC contact stored on-board (3.18.4.3,
   --  EVC_Radio.Contact), sent to the DMI when it changes (from none
   --  stored at the power-up), so that the RBC data window proposes it
   --  (the DMI opens the window itself: the on-board does not learn
   --  when). Its status
   --  goes with MSG_ONBOARD; a change of the status alone is not sent.
   --  Decision: NID_C 1023 with NID_RBC 16383 ("contact last known RBC",
   --  7.5.1.96) is no RBC ID the window can show (16 777 215, above
   --  A.3.11): sent as no contact stored
   --  @req 3.18.6.1
   procedure Send_RBC_Contact
     with Global => (Input  => EVC_Radio.State,
                     In_Out => (Contact_Sent, EVC_Outbox.Queue));

   --  3.18.6.1: the Driver ID, the train running number, the Train
   --  Data and the GSM-R network ID stored on-board, sent to the DMI when
   --  any of them changes (the first cycle included), so that its data
   --  view shows them whoever wrote them (the driver, the RBC, the train
   --  interface, the store over No Power) and after a restart of the
   --  DMI; their status goes with MSG_ONBOARD
   --  @req 3.18.6.1
   procedure Send_Stored_Values
     with Global => (Input  => (EVC_Mission.State, EVC_Train_Data.State,
                                EVC_Radio.State),
                     In_Out => (Stored_Sent, Values_Sent,
                                EVC_Outbox.Queue));

   --  MSG_LANGUAGE: the language the driver selected (Driver_Language,
   --  kept without power; none selected included), sent to the DMI as
   --  the stored values are: in the first cycle, at a change, and after
   --  the DMI's hello, so that a DMI that restarts (it has no store)
   --  shows the driver's language again (A.3.4; DMI 5.5.1.1 its default
   --  until then)
   procedure Send_Language
     with Global => (Input  => Driver_Language,
                     In_Out => (Language_Sent, EVC_Outbox.Queue)),
          Post => Language_Sent = Integer (Driver_Language);

   --  MSG_TRAIN_TYPES: the pre-configured train types of the fixed Train
   --  Data entry (DMI 11.3.9.6 a, Table 39), EVC_Train_Data.Driver_Type
   --  (the image's keys, else the defaults), once after the start
   --  @req 3.18.3.2
   procedure Send_Train_Types
     with Global => (In_Out => (Types_Sent, EVC_Outbox.Queue),
                     Input  => EVC_Config.State);

   --  MSG_SYSTEM_VERSION: the operated system version X.Y (3.17.2.1.1)
   --  for the DMI's System version window (DMI 11.5.2), sent at the
   --  start and again when the operated X changes (Y follows from X)
   procedure Send_System_Version
     with Global => (Input  => EVC_System_Version.State,
                     In_Out => (Version_Sent, EVC_Outbox.Queue));

   --  The commands of the TIU output (EVC_Ports): the speed and distance
   --  monitoring and the protections (3.13, 3.14); the service brake of
   --  5.10.4.2 (the levels), in SF the emergency brake,
   --  permanently (4.4.5.1.2), the brakes of the procedures and of the
   --  text messages (D, Text_SB, Text_EB); on a train without the service
   --  brake interface every service brake as the emergency brake, and so
   --  every service brake triggered while its use was not allowed
   --  (SB_Given); in IS no command (4.4.3.1.1)
   --  @req 3.13.10.2.3, 3.14.1.2, 4.4.5.1.2
   function TIU_Commands (D                : EVC_Procedures.Brake_Demand_T;
                          Text_SB, Text_EB : Boolean)
     return EVC_Bytes.Byte
     with Global => (Current_Mode, Brake_Output, EVC_Levels.State,
                     EVC_Text_Messages.State, EVC_Sessions.Contact,
                     EVC_Config.State, SB_Given),
          Post =>
            ((TIU_Commands'Result and TIU_EBC) /= 0)
              = EB_Demanded (D, Text_SB, Text_EB)
            and then ((TIU_Commands'Result and TIU_SBC) /= 0)
                       = SB_Demanded (D)
            and then ((TIU_Commands'Result and TIU_TCO) /= 0) = TCO_Demanded
            and then (TIU_Commands'Result
                      and not (TIU_EBC or TIU_SBC or TIU_TCO)) = 0;

   --  The reasons of the TIU output, each its bit (EVC_Ports), the same
   --  sources as TIU_Commands; none in IS (4.4.3.1.1)
   function TIU_Reasons (D                : EVC_Procedures.Brake_Demand_T;
                         Text_SB, Text_EB : Boolean)
     return TIU_Reasons_T
     with Global => (Current_Mode, Brake_Output, EVC_Levels.State);

   --  How a source's service brake command is triggered: Old as before,
   --  Spec whether it is specified now. In the cycle it is first
   --  specified, as the emergency brake instead when the use of the
   --  service brake command is not allowed (3.13.10.2.3), else as the
   --  service brake; then so until it is no longer specified (3.13.10.2.2:
   --  applied until its revocation condition, the source's own, 3.14.1.7)
   function Triggered (Spec : Boolean; Old : SB_Given_T) return SB_Given_T
   is (if not Spec then Not_Specified
       elsif Old /= Not_Specified then Old
       elsif SB_Not_Allowed then As_Emergency
       else As_Service)
     with Global => (SDM_Result, Snapshot);

   --  3.13.10.2.2, 3.13.10.2.3 for one source, Specified whether it
   --  specifies its service brake command in this cycle, Before and After
   --  how that command was triggered up to the cycle and in it: not
   --  specified, none; newly specified, the emergency brake instead while
   --  the use of the service brake command is not allowed, else the
   --  service brake; specified before, as it was triggered (applied until
   --  its own revocation condition)
   function Source_By_Rule (Specified     : Boolean;
                            Before, After : SB_Given_T) return Boolean
     with Ghost,
          Global => (SDM_Result, Snapshot),
          Post => Source_By_Rule'Result
                    = ((if not Specified then After = Not_Specified)
                       and then (if Specified and then Before = Not_Specified
                                   and then SB_Not_Allowed
                                 then After = As_Emergency)
                       and then (if Specified and then Before = Not_Specified
                                   and then not SB_Not_Allowed
                                 then After = As_Service)
                       and then (if Specified
                                   and then Before /= Not_Specified
                                 then After = Before));

   --  The rule for every source: the level, each source of the
   --  procedures, each text message (3.12.3.4.7, by its slot), the safe
   --  radio connection
   function Sources_By_Rule
     (Level         : Boolean;
      Procedures    : EVC_Procedures.Procedure_SBs_T;
      Texts         : EVC_Text_Messages.Slot_Brakes_T;
      Contact       : Boolean;
      Before, After : SB_Sources_T) return Boolean
     with Ghost,
          Global => (SDM_Result, Snapshot),
          Post => Sources_By_Rule'Result
                    = (Source_By_Rule (Level, Before.Level, After.Level)
                       and then (for all P in EVC_Procedures.Procedure_SB_T =>
                                   Source_By_Rule (Procedures (P),
                                                   Before.Procedures (P),
                                                   After.Procedures (P)))
                       and then (for all I in EVC_Text_Messages.Slot_T =>
                                   Source_By_Rule (Texts (I), Before.Texts (I),
                                                   After.Texts (I)))
                       and then Source_By_Rule (Contact, Before.Contact,
                                                After.Contact));

   --  How the service brake command of the level, of each source of the
   --  procedures, of each text message and of the safe radio connection
   --  is triggered in this cycle (SB_Given), before 8f and 8h give the
   --  commands
   --  @req 3.13.10.2.2, 3.13.10.2.3, 3.14.1.7.5
   procedure Trigger_Service_Brakes
     (Level      : Boolean;
      Procedures : EVC_Procedures.Procedure_SBs_T;
      Texts      : EVC_Text_Messages.Slot_Brakes_T;
      Contact    : Boolean)
     with Global => (Input  => (SDM_Result, Snapshot),
                     In_Out => SB_Given),
          Post => Sources_By_Rule (Level, Procedures, Texts, Contact,
                                   SB_Given'Old, SB_Given);

   --  8h. The speed and distance monitoring and the brake commands
   --  (3.13, 3.14): MSG_SPEED_STATE every cycle; the JRU records
   --  of what changed (events 20 the brake commands, 21 the supervision
   --  or any of the information displayed to the driver (record 20 of
   --  SUBSET-027 4.2.3, 4.2.4.20; at most one a cycle), 22 an overrun of
   --  the EOA or the SvL); the commands to the train
   --  interface (the TIU output) every cycle, the zero command included:
   --  the heartbeat the platform's watchdog supervises (EVC_Ports, the
   --  TIU output). D, Text_SB, Text_EB: as Send_Status.
   procedure Send_Supervision
     (D                : EVC_Procedures.Brake_Demand_T;
      Text_SB, Text_EB : Boolean)
     with Global => (Input  => (Current_Mode, Clock_Ms,
                                SDM_Result, Brake_Output, Speed_State,
                                Status_TTI_Sent, EVC_Levels.State,
                                EVC_Procedures.State, EVC_Config.State,
                                EVC_Text_Messages.State, EVC_Sessions.Contact,
                                SB_Given),
                     In_Out => (TIU_Sent, TIU_Reasons_Sent,
                                Supervision_Reported, SDM_Shown_Reported,
                                Overrun_Reported, EVC_Outbox.Queue,
                                EVC_Outbox.Command)),
          --  the command record queued every cycle is the one of
          --  TIU_Commands, never dropped (EVC_Outbox.Put_TIU_Command)
          Post => TIU_Sent = TIU_Commands (D, Text_SB, Text_EB)
                  and then EVC_Outbox.Holds_TIU_Command
                             (TIU_Output (TIU_Sent, TIU_Reasons_Sent));

   --  5.20.2.4: a distance, cm, within the i32 range below TIU_TC_None,
   --  or TIU_TC_None when Present is False, little endian at Last + 1
   procedure Put_I32 (Frame   : in out TIU_TC_Frame_T;
                      Last    : in out Natural;
                      Present : Boolean;
                      V       : EVC_Distances.Dist_T)
     with Global => null,
          Pre  => Last <= TIU_Out_Max_Length - 4,
          Post => Last = Last'Old + 4;

   --  8i. TIU (5.20): the information for an external function
   --  (EVC_Ports, the TIU track condition output), every cycle while an
   --  item is generated and once when none is any more
   procedure Send_External_Info
     with Global => (Input  => EVC_Stored_Information.State,
                     In_Out => (TC_Sent, EVC_Outbox.Queue));

   --  8j. TIU: the remote shunting information (EVC_Ports.TIU_RS_Tag),
   --  when it changes: in Shunting the on-board is ready for remote
   --  shunting (4.4.8.1.4); in Supervised Manoeuvre too, with the engine
   --  orientation the same as or opposite to the direction of its
   --  Movement Authority (4.4.21.1.13: the train orientation of the
   --  authorisation against the active cab's side,
   --  EVC_Position.Manoeuvre_Direction; no active cab, "the same").
   --  Decision: the mode is the condition, the clauses name none other
   --  @req 4.4.8.1.4, 4.4.21.1.13
   procedure Send_Remote_Shunting
     with Global => (Input  => (Current_Mode, EVC_Position.State),
                     In_Out => (TIU_RS_Sent, EVC_Outbox.Queue));

   --  8k. LTM: the spread spectrum key the loop reader shall receive on
   --  (3.4.5.1.3): the Q_SSCODE of the stored EOLM, from the cycle it is
   --  stored in (3.4.5.2.2), a new EOLM's at once (3.4.5.1.4), and
   --  EVC_Ports.LTM_No_Key while none is stored. Decision: sent when it
   --  changes and in the first cycle after the start of the on-board
   --  (Initialise, Power_Up), so that the loop reader, which keeps the
   --  key last told, never receives on a key of an EOLM the on-board
   --  does not hold; the port delivers every record, as the TIU's
   --  @req 3.4.5.2.2
   procedure Send_LTM_Key
     with Global => (Input  => EVC_Loop.State,
                     In_Out => (LTM_Key_Sent, EVC_Outbox.Queue)),
          Post   => LTM_Key_Sent
                    = (if EVC_Loop.Stored then EVC_Bytes.Byte (EVC_Loop.Key)
                       else LTM_No_Key);

   --  8l. RTM: the messages and requests of the session half,
   --  then of the authority half (EVC_Radio.Send), moved to the RTM port
   --  as far as they fit (EVC_Radio.Drain)
   procedure Send_Radio
     with Global => (Input  => (Current_Mode, Clock_Ms,
                                EVC_Position.State, EVC_Odometry.State,
                                EVC_Levels.State, EVC_Train_Data.State,
                                EVC_Track_Conditions.State,
                                EVC_Text_Messages.State, EVC_Mission.State),
                     In_Out => (EVC_Sessions.State,
                                EVC_Radio_Authority.State, EVC_Radio.State,
                                EVC_Radio.Queue, EVC_Outbox.Queue));

   --  The outputs of a failed on-board that the driver isolated
   --  (EVC_Core.Tick, 4.6.2 SF to IS by [1]), once, as a cycle entering
   --  IS gives them: the juridical record of the mode change and of the
   --  brake commands it changes, the mode to the DMI (4.4.3.1.2: the
   --  indication of the isolation), the TIU command record without any
   --  command (4.4.3.1.1: isolated from the brakes); the failed on-board
   --  runs no cycle after it: only a further isolation request has the
   --  mode told again (Tell_Isolation_Again)
   --  @req 4.4.3.1.2
   procedure Tell_Isolation
     with Global => (Input  => (Current_Mode, Clock_Ms,
                                UTC_Known, UTC_Seconds, SDM_Result,
                                EVC_Position.State, EVC_Odometry.State,
                                EVC_Levels.State, EVC_Mission.State,
                                EVC_Radio.State, EVC_System_Version.State),
                     Output => Reported_Mode,
                     In_Out => (TIU_Sent, TIU_Reasons_Sent,
                                EVC_Outbox.Queue, EVC_Outbox.Command)),
          Pre  => Current_Mode = M_IS,
          Post => Reported_Mode = M_IS and then TIU_Sent = 0
                  and then TIU_Reasons_Sent = 0
                  and then EVC_Outbox.Holds_TIU_Command (TIU_Output (0, 0));

   --  A failed on-board in IS that took a further isolation request
   --  (EVC_Core.Tick; the user's decision of 2026-12-13: a message lost
   --  on its way is recovered by pressing the key again): the mode IS to
   --  the DMI again (4.4.3.1.2), with the level and its status as
   --  Tell_Isolation sends them, and nothing else: no mode changes, so
   --  no juridical record; the train interface keeps its record without
   --  a command (4.4.3.1.1)
   --  @req 4.4.3.1.2
   procedure Tell_Isolation_Again
     with Global => (Input  => (Current_Mode, EVC_Levels.State),
                     In_Out => EVC_Outbox.Queue),
          Pre  => Current_Mode = M_IS,
          Post => EVC_Outbox.Used >= EVC_Outbox.Used'Old;

   --  8. Produce the outputs of the cycle, port by port in this order
   --  (the goldens are their byte stream)
   --  @req 3.6.6.1, 4.4.2.1, 4.4.5.1.2
   procedure Produce_Outputs
     with Global => (Input  => (Current_Mode, Clock_Ms,
                                UTC_Known, UTC_Seconds,
                                EVC_System_Version.State, EVC_Config.State,
                                Standstill, Below_Override, TIU_Now,
                                TIU_Known_Now, TIU_Value_Now,
                                EVC_National_Values.State,
                                EVC_Position.State,
                                SDM_Result, Brake_Output, Speed_State,
                                EVC_Levels.State, EVC_Mission.State,
                                EVC_Train_Data.State,
                                EVC_Stored_Information.State,
                                EVC_Procedures.State,
                                EVC_Text_Messages.State,
                                EVC_LS_Display.State,
                                EVC_Driver_Requests.State,
                                EVC_Odometry.State,
                                EVC_Track_Conditions.State,
                                EVC_Track_Description.State,
                                EVC_Loop.State, EVC_Received.Store,
                                Snapshot, EVC_Sessions.Contact,
                                 EVC_Level_Sessions.State, Driver_Language),
                     In_Out => (SB_Given,
                                Reported_Mode, Geo_Sent, EVC_Outbox.Queue,
                                EVC_Outbox.Command,
                                LTM_Key_Sent,
                                General_Ms, General_Version, General_Level,
                                General_Mode, Started_Up,
                                EVC_JRU_Records.State,
                                Status_Brake_Sent, Status_TTI_Sent,
                                TIU_Sent, TIU_Reasons_Sent, TIU_RS_Sent,
                                Supervision_Reported, SDM_Shown_Reported,
                                Overrun_Reported,
                                Entering_Shown, Runaway_Shown,
                                Odometer_Shown, Unsuitable_Shown,
                                Status_Rev_Sent, Status_Slip_Sent,
                                Status_BMM_Sent, Status_SM_Sent,
                                Status_Tunnel_Sent,
                                Status_Radio_Sent, TC_Sent, EVC_Sessions.State,
                                Contact_Sent, Version_Sent, Types_Sent,
                                Stored_Sent, Values_Sent, DMI_Restarted,
                                Language_Sent,
                                EVC_Radio_Authority.State,
                                EVC_Radio.State, EVC_Radio.Queue,
                                EVC_VBC.State)),
          --  3.14.1, 4.4.5.1.2, 4.4.3.1.1: the TIU command record of the
          --  cycle's demands (TIU_Commands, the brake demands of the
          --  procedures and of the texts as the cycle read them) is queued
          --  every cycle, the zero command included; the safe radio
          --  connection's service brake is the one of the command (the
          --  radio's outputs do not change it, EVC_Sessions.Produce)
          Post => TIU_Sent
                    = TIU_Commands
                        (EVC_Procedures.Brake_Demand,
                         EVC_Text_Messages.Service_Brake
                         or else EVC_Sessions.Service_Brake,
                         EVC_Text_Messages.Emergency_Brake)
                  and then EVC_Outbox.Holds_TIU_Command
                             (TIU_Output (TIU_Sent, TIU_Reasons_Sent))
                  --  3.13.10.2.2, 3.13.10.2.3: each source's service
                  --  brake triggered by this cycle's specification
                  and then Sources_By_Rule
                             (EVC_Levels.Ack_Brake,
                              EVC_Procedures.Brake_Demand.SB,
                              EVC_Text_Messages.Service_Brakes,
                              EVC_Sessions.Service_Brake,
                              SB_Given'Old, SB_Given);

end EVC_Core.Outputs;
