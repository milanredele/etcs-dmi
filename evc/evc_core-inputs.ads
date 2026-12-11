--  ETCS on-board (EVC)
--  The first step of the cycle: what the hosts latched since the last
--  cycle (Latch_RTM, Latch_SCL from Handle_Input) is read by Read_Ports
--  in the order the ports delivered it: the telegrams to the position,
--  the radio events and messages to the sessions, the released messages
--  to the authority, the driver's VBC requests. Writes the latched
--  slots and counters of the parent, EVC_Received, EVC_Position,
--  EVC_Sessions and what the ports' readers own.

pragma Unevaluated_Use_Of_Old (Allow);

with EVC_Acceptance;
private package EVC_Core.Inputs
  with SPARK_Mode => On
is

   --  An RTM input of the documented shape (EVC_Ports): a connection
   --  event or a message, latched with its session for the next cycle
   procedure Latch_RTM (Payload : EVC_Bytes.Byte_Array)
     with Global => (In_Out => (Latched_RTM, Latched_RTM_Count,
                                Latched_Events, Latched_Event_Count,
                                Overflow_Count, Latched_Order,
                                Latched_RTM_Order)),
          Pre => Valid_RTM_Input (Payload);

   --  3.8.5.1.5: the number in the order of reception of the cycle of
   --  the telegram or radio message being latched
   procedure Note_Order (O : out Latched_Order_T)
     with Global => (In_Out => Latched_Order);
   --  none at the power-up
   procedure Clear_Order
     with Global => (Output => (Latched_Order, Latched_BTM_Order,
                                Latched_RTM_Order));

   --  A TIU input of the safe consist length, latched for Read_Ports
   --  (its lengths when available, EVC_Ports.Valid_TIU_SCL)
   procedure Latch_SCL (Payload : EVC_Bytes.Byte_Array)
     with Global => (Output => Latched_SCL_Fresh, In_Out => Latched_SCL),
          Pre => Valid_TIU_SCL (Payload);

   --  1b. The telegrams latched since the last cycle, in the order the
   --  BTM delivered them: parsed (EVC_Received, chapter 7, 8), those
   --  accepted recorded on the JRU port (event 2, the balise group,
   --  NID_C and NID_BG) and handed, with the stamp of their balise, to
   --  the position (EVC_Position, 3.6, which takes them at its next
   --  Update: the reference and the confidence interval do not change
   --  here); 3.17.3.5, 4.6.3 [65]: a telegram of a system version not
   --  supported noted for the procedures. 3.17.3.5: X = 0 (a) and an X of
   --  the envelope without a layout (c: X = 1, chapter 6) refused by the
   --  decoder, their content left out, no reaction; X above the highest
   --  (d, e) the trip of [65] in levels 1 and 2 only (EVC_Procedures),
   --  not for a balise read during a movement opposite to the authorised
   --  direction (3.17.3.3, 3.14.3.6: Brake_State's direction protection
   --  watching or braking, as EVC_Position ignores the passage).
   --  3.17.3.11 a): an unknown packet passed over by the decoder.
   --  Decision (3.17.3.5 b): the lowest X of the envelope is 1, so no X
   --  other than 0 is below it.
   --  @req 3.17.3.5, 3.17.3.5 a), 3.17.3.5 c), 3.17.3.5 d), 3.17.3.5 e)
   --  @req 3.17.3.11 a), 3.17.3.3
   procedure Read_Telegrams
     with Global => (Input  => (Latched_BTM, Latched_BTM_Order, Clock_Ms,
                                Brake_State,
                                EVC_Odometry.State, EVC_VBC.State),
                     In_Out => (Latched_BTM_Count, EVC_Received.Store,
                                EVC_Outbox.Queue, EVC_Position.State,
                                EVC_Procedures.State)),
          Post => EVC_Position.LRBG = EVC_Position.LRBG'Old
                  and then EVC_Position.Orientation
                             = EVC_Position.Orientation'Old
                  and then EVC_Position.Manoeuvre_Orientation
                             = EVC_Position.Manoeuvre_Orientation'Old
                  and then EVC_Position.Doubt_Over
                             = EVC_Position.Doubt_Over'Old
                  and then EVC_Position.Doubt_Under
                             = EVC_Position.Doubt_Under'Old;

   --  1c. The connection events of the RTM port latched since the last
   --  cycle, in their order, to the session and link half
   --  1b'. The loop messages latched since the last cycle (EVC_Ports,
   --  LTM), in the order the loop reader delivered them: each recorded
   --  on the JRU port as received, accepted or not (SUBSET-027 4.2.4.7,
   --  4.3.1.1: record 7, its bits after their count), and parsed
   --  (EVC_Received, ETCS_Loop_Message): the last one accepted is held
   --  for this cycle, none when none came. 3.17.3.6 c): X above the
   --  highest of the on-board ignored, no reaction; a message refused
   --  has no reaction either (3.16.1.4, 3.16 giving none for a loop
   --  message). Nothing takes its packets here: the NID_LOOP rule
   --  (3.4.5.2.1) and the readers are later steps'
   --  @req 3.17.3.6 c)
   procedure Read_Loop_Messages
     with Global => (Input  => (Latched_LTM, Clock_Ms),
                     In_Out => (Latched_LTM_Count, EVC_Received.Store,
                                EVC_Outbox.Queue)),
          Post => Latched_LTM_Count = 0;

   procedure Read_Radio_Events
     with Global => (Input  => (Latched_Events, Clock_Ms),
                     In_Out => (Latched_Event_Count, EVC_Sessions.State,
                                EVC_Radio.State));

   --  The message 9 (SUBSET-027 4.2.4.9), or 8 (4.2.4.8) when the peer of
   --  the session is an RIU: the RBC (the RIU) of the session and the
   --  message as received
   procedure Put_From_RBC (Slot : RTM_Slot_T)
     with Global => (Input  => (Clock_Ms, EVC_Radio.State),
                     In_Out => EVC_Outbox.Queue);

   --  The M_VERSION code by which a message of the session S is read
   --  (6.6.3.1.1): the version of its RBC once it is known and in the
   --  envelope (ETCS_Telegram.Supported); else 3.0: message 32, which
   --  brings the version, has one layout in every version, and message 39
   --  of an RBC not compatible ends its session (3.5.3.7 d))
   --  @req 6.6.3.1.1
   function Message_Version (S : RTM_Session_T) return Natural
     with Global => EVC_Radio.State;

   --  JRU record 13 (EVC_JRU_Records) for a radio
   --  message found inconsistent and reported (3.16.3.1.1.2)
   --  @req 3.16.3.1.1.2
   procedure Record_Radio_Error
     with Global => (Input  => (EVC_Sessions.State, EVC_Radio.State,
                                Clock_Ms),
                     In_Out => EVC_Outbox.Queue);

   --  1d. The radio messages latched since the last cycle, in the order
   --  the RTM delivered them: recorded on the JRU port (event 3:
   --  NID_MESSAGE, L_MESSAGE), parsed (EVC_Received, chapter 8)
   --  and given, with their session, to the session and link half; the
   --  messages it passes go on to the authority half
   --  @req 3.6.5.1.4 l), 3.16.3.1.1.2, 3.17.3.11, 3.17.3.11 b), 3.17.3.11 c)
   --  @req 8.4.4.1.1
   procedure Read_Radio_Messages (Ranks : out EVC_Position.Radio_Ranks_T)
     with Global => (Input  => (Latched_RTM, Latched_RTM_Order, Clock_Ms,
                                Current_Mode,
                                EVC_Position.State, EVC_Odometry.State,
                                EVC_Levels.State),
                     In_Out => (Latched_RTM_Count, EVC_Received.Store,
                                EVC_Mission.State,
                                EVC_Outbox.Queue, EVC_Sessions.State,
                                EVC_Sessions.Contact, EVC_Radio.State,
                                EVC_Radio_Authority.State,
                                EVC_Origins.State, EVC_Radio_Info.State)),
          --  3.14.1.7: the service brake of T_NVCONTACT released by a new
          --  message only (EVC_Sessions.Take_Message)
          Post => EVC_Sessions.Contact_By_Message
                    (EVC_Sessions.Contact_Brake'Old);

   --  1e. 4.8.5: the messages the transition buffer of the
   --  session half releases, parsed again (in the first slot of the
   --  latch, free now) and given to the authority half as received in
   --  this cycle; at most RTM_Latch_Size in a cycle
   --  @req 4.8.5.5, 4.8.5.6 a), 3.18.4.5.3
   procedure Read_Released_Messages (Ranks : in out EVC_Position.Radio_Ranks_T)
     with Global => (Input  => (Clock_Ms, EVC_Position.State,
                                EVC_Odometry.State, Current_Mode,
                                EVC_Radio.State),
                     In_Out => (Latched_RTM, EVC_Received.Store,
                                EVC_Mission.State,
                                EVC_Sessions.State,
                                EVC_Radio_Authority.State,
                                EVC_Origins.State, EVC_Radio_Info.State));

   --  1a. The Virtual Balise Covers of the cycle, before the telegrams:
   --  the periods elapsed (3.15.9.5 b), from the reception or the entry,
   --  3.15.9.6), then the driver's Set VBC and Remove VBC (DMI 11.3.12.5,
   --  11.3.13.5: the codes split as MSG_DRIVER_DATA carries them), each
   --  with its juridical record (SUBSET-027 4.2.4.28, 4.2.4.29).
   --  Taken when VBC_Entry_Taken (SB at the steps S1, S10 and S20 of the
   --  start of mission), the reading MSG_ONBOARD national bit 5 gives the
   --  DMI; decision: a code entered at another step is dropped without a
   --  record (SUBSET-027 4.3.1.1: the records are written when the driver
   --  sets or removes a VBC, and none is set or removed).
   --  @req 3.15.9.2, 3.15.9.5 c), 5.4.5.3 i)
   procedure Take_VBC_Requests
     with Global => (Input  => (Clock_Ms, UTC_Known, UTC_Seconds,
                                Current_Mode, EVC_Driver_Requests.State,
                                EVC_Mission.State, EVC_Levels.State,
                                EVC_Sessions.State, EVC_Train_Data.State,
                               EVC_Radio.State, EVC_Procedures.State),
                     In_Out => (EVC_VBC.State, EVC_Outbox.Queue));

   --  4.10 column NP (unchanged): the language the driver selected in the
   --  cycle (MSG_DRIVER_DATA kind 10, taken by EVC_Driver_Requests), the
   --  one kept (Driver_Language, saved by EVC_Core.Modes.Save_Retained)
   --  @req 4.10.1.3 Table
   procedure Take_Language
     with Global => (Input  => EVC_Driver_Requests.State,
                     In_Out => Driver_Language);

   --  1. Read the ports: take the inputs latched since the last cycle,
   --  parse the telegrams and radio messages (EVC_Received) and record
   --  those accepted on the JRU port; hand the telegrams accepted, with
   --  the stamp of their balise, to the position; in SB and TR with the
   --  desk closed by the cycle's own TIU input the driver's requests of
   --  the cycle are dropped right after they are taken, isolation
   --  excepted, so that no later step reads them (4.4.7.1.4, 4.4.13.1.6)
   --  @req 4.4.7.1.4, 4.4.13.1.6
   procedure Read_Ports
     with Global => (Input  => (Latched_Odometer, Latched_TIU, Latched_BTM,
                                Latched_SCL, Clock_Ms, UTC_Known,
                                UTC_Seconds, Current_Mode, Brake_State,
                                EVC_Odometry.State, Latched_TIU_Value,
                                Latched_TIU_Known, Latched_Events,
                                Latched_LTM, Latched_BTM_Order,
                                Latched_RTM_Order),
                     Output => (Odometer_Now, Odometer_Fresh, TIU_Now,
                                Latched_Order,
                                TIU_Value_Now,
                                TIU_Known_Now, Brake_Ack_Now,
                                EVC_Train_Inputs.State),
                     In_Out => (Latched_Odometer_Fresh,
                                Latched_Brake_Ack, Latched_Integrity,
                                Latched_SCL_Fresh, EVC_Train_Data.State,
                                Latched_BTM_Count, Latched_LTM_Count,
                                Latched_RTM, Latched_RTM_Count,
                                Latched_Event_Count, EVC_Received.Store,
                                EVC_Outbox.Queue, EVC_Position.State,
                                EVC_Driver_Requests.State, EVC_Mission.State,
                                EVC_Levels.State, EVC_Procedures.State,
                                EVC_Sessions.State, EVC_Sessions.Contact,
                                EVC_Radio.State,
                                EVC_Radio_Authority.State,
                                EVC_Origins.State, EVC_Radio_Info.State,
                                EVC_VBC.State, Driver_Language)),
          Post => EVC_Driver_Requests.Isolation_Selected
                    = EVC_Driver_Requests.Isolation_Latched'Old
                  and then not EVC_Driver_Requests.Isolation_Latched
                  and then EVC_Position.LRBG = EVC_Position.LRBG'Old
                  and then EVC_Position.Orientation
                             = EVC_Position.Orientation'Old
                  and then EVC_Position.Manoeuvre_Orientation
                             = EVC_Position.Manoeuvre_Orientation'Old
                  and then EVC_Position.Doubt_Over
                             = EVC_Position.Doubt_Over'Old
                  and then EVC_Position.Doubt_Under
                             = EVC_Position.Doubt_Under'Old
                  --  3.14.1.7: the service brake of T_NVCONTACT released
                  --  by a new message only (Read_Radio_Messages)
                  and then EVC_Sessions.Contact_By_Message
                             (EVC_Sessions.Contact_Brake'Old);

   --  4.8: the context of the filters in the cycle, for the
   --  information the position takes itself (the linking) and the
   --  information of the procedures and the text messages; Infill: of
   --  information after a packet 136 (4.8.4.1.1)
   function Acceptance_Context (Infill : Boolean := False)
     return EVC_Acceptance.Context_T
     with Global => (Current_Mode, EVC_Levels.State, EVC_Train_Inputs.State,
                     EVC_Train_Data.State, EVC_Mission.State);

   --  5.4.5.3 a), e): "only at S10 and S20": the start of mission is at
   --  a step of the level 2 radio or after 'Start', so neither at S10
   --  nor at S20: the session of the start of mission opened or the
   --  registration awaited (5.4.3.2 S4, A31) as long as the DMI is told
   --  to wait for them (EVC_Core.Outputs: a registration timed out is
   --  A42, whence D9 and S10), the RBC's acknowledgement of the Train
   --  Data awaited (S11), 'Start' waiting for the RBC (S21) or a mode
   --  proposed (S22 to S24); the extent Override is refused in SB
   --  (EVC_Procedures.Override_Allowed, its context of EVC_Core.Modes)
   --  and the level entry with it; SoM_Radio_Wait its steps S4 and A31
   function SoM_Radio_Wait return Boolean is
     ((EVC_Sessions.SoM_Opening
       and then (EVC_Sessions.Network_Ready
                 or else not EVC_Sessions.Registration_Timed_Out))
      or else (EVC_Sessions.SoM_Awaiting_Registration
               and then not EVC_Sessions.Network_Ready
               and then not EVC_Sessions.Registration_Timed_Out))
     with Global => (EVC_Sessions.State, EVC_Radio.State);

   function SoM_Not_At_S10_S20 return Boolean is
     (EVC_Mission.Waiting_For_RBC
      or else EVC_Mission.Proposed
      or else EVC_Sessions.Train_Data_Awaited
      or else SoM_Radio_Wait)
     with Global => (EVC_Mission.State, EVC_Sessions.State,
                     EVC_Radio.State);

   --  5.4.5.3 e): the driver re-enters the level only at S10 and S20.
   --  decision: the level entry is refused in SB during the start of
   --  mission in the extent of SoM_Not_At_S10_S20, and while the
   --  acknowledgement of On Sight, Limited Supervision or Shunting the
   --  MA of S21 asks is owed (S25, EVC_Procedures.Ack_Requested); also
   --  while a mode is proposed outside SB (the Staff Responsible of
   --  5.11.2.2 in PT); outside the start of mission a level selected at
   --  standstill is taken (3.18.4.2.4). Read by EVC_Core.Inputs.Read_Ports
   --  on the state the last cycle left, and sent to the DMI as MSG_ONBOARD
   --  national bit 6 at the end of the cycle (EVC_Core.Outputs), so that
   --  the DMI's 'Level' is disabled when a press would be refused
   --  @req 5.4.5.3 e)
   function Level_Entry_Refused return Boolean is
     (EVC_Mission.Proposed
      or else (Current_Mode = EVC_Modes.M_SB
               and then EVC_Mission.SoM_Engaged
               and then (SoM_Not_At_S10_S20
                         or else EVC_Procedures.Ack_Requested)))
     with Global => (Current_Mode, EVC_Mission.State, EVC_Sessions.State,
                     EVC_Radio.State, EVC_Procedures.State);

   --  The on-board takes a Set VBC / Remove VBC entry now: SB at the
   --  steps S1, S10 and S20 of the start of mission (3.15.9.2, 5.4.3.2
   --  S1, 5.4.5.3 i), EVC_Mission.VBC_Step); its level 2 radio steps and
   --  'Start' to S25 are the extent of the level entry (SoM_Not_At_S10_S20
   --  and EVC_Procedures.Ack_Requested), so that a registration timed out
   --  (A42 -> D9 -> S10) ends the refusal and the acknowledgement of S25
   --  does not; one reading for the taking (Take_VBC_Requests) and the
   --  DMI's enabling of the two buttons (MSG_ONBOARD national bit 5, DMI
   --  Table 36 #5, #6), so that a press is never refused
   --  @req 5.4.5.3 i)
   function VBC_Entry_Taken return Boolean is
     (Current_Mode = EVC_Modes.M_SB
      and then EVC_Mission.VBC_Step
                 (Level_Valid => EVC_Levels.Valid,
                  Radio_Step  => SoM_Not_At_S10_S20
                                 or else EVC_Procedures.Ack_Requested))
     with Global => (Current_Mode, EVC_Mission.State, EVC_Levels.State,
                     EVC_Sessions.State, EVC_Radio.State,
                     EVC_Procedures.State, EVC_Train_Data.State);

end EVC_Core.Inputs;
