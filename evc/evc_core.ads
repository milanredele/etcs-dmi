--  ETCS on-board (EVC)
--  Core of the ETCS on-board (SUBSET-026), independent of any transport.
--
--  Same shape as DMI_Core. The host calls Initialise (or Power_Up),
--  Configure with the installation configuration, Handle_Input with what
--  arrives on a port (latched until the next cycle), Tick once per
--  period and Take_Outputs for what the on-board sends. No tasking, no
--  allocation, no exception propagation: an input of the wrong shape is
--  ignored, and every operation is proven free of run-time errors.
--
--  One Tick, in this order (doc/EVC-PLAN.md §2):
--  1. read the ports: the telegrams (EVC_Received, the VBCs), the RTM
--     connection events and messages (EVC_Sessions, which passes what
--     it accepts to EVC_Radio_Authority), the driver's requests
--     (EVC_Driver_Requests) and the train inputs (EVC_Train_Inputs);
--  2. update the position (EVC_Position) with the cab and the odometer;
--  3. evaluate the stored information (EVC_Stored_Information, filtered
--     by level and mode per 4.8; the level orders go to EVC_Levels);
--  4. the speed and distance monitoring and the brake commands
--     (EVC_SDM, EVC_Brake_Commands) on the snapshot of 3.13.2;
--  5. the levels and the mission (EVC_Levels, EVC_Mission), the sessions
--     and the authority, the procedures (EVC_Procedures,
--     EVC_Text_Messages), each evaluating the conditions of 4.6.3 it owns;
--  6. the mode machine (EVC_Modes, EVC_Transition_Conditions), then what
--     entering the mode means for each unit (4.10, 4.12, 5.4.3.2, 5.5);
--  7. the outputs: the DMI, TIU and JRU ports, the RTM port last
--     (EVC_Radio.Drain).

--  The postconditions name the state before the call ('Old) of query
--  functions behind "and then" and "if": allowed, and evaluated at entry
pragma Unevaluated_Use_Of_Old (Allow);

with EVC_Brake_Commands;
with EVC_Bytes;
with EVC_Config;
with EVC_Distances;
with EVC_Driver_Requests;
with EVC_JRU_Messages;
with EVC_JRU_Records;
with EVC_Levels;
with EVC_Level_Sessions;
with EVC_Mission;
with EVC_Modes;    use EVC_Modes;
with EVC_Movement_Authority;
with EVC_National_Values;
with EVC_Odometry;
with EVC_Origins;
with EVC_Outbox;
with EVC_Ports;    use EVC_Ports;
with EVC_Location;
with EVC_Position;
with EVC_Procedures;
with EVC_Radio;
with EVC_Radio_Authority;
with EVC_Radio_Info;
with EVC_Received;
with EVC_Retained; use type EVC_Retained.Copy_T;
with EVC_Sessions;
with EVC_System_Version;
with EVC_SDM;
with EVC_Stored_Information;
with EVC_Supervision_Input;
with EVC_Text_Messages;
with EVC_LS_Display;
with EVC_Loop;
with EVC_Track_Conditions;
with EVC_Track_Description;
with EVC_Train_Data;
with EVC_Train_Inputs;
with EVC_VBC;
with Interfaces;

use type EVC_Config.Config_T;
use type EVC_Bytes.Byte;
use type EVC_Config.Status_T;
use type EVC_Distances.Cm_T;
use type EVC_Distances.Sense_T;
use type EVC_Location.Anchor_T;
use type EVC_Position.Cab_T;
use type EVC_Position.Status_T;

with EVC_DMI_Port; use EVC_DMI_Port;

--  @req 3.5.6.2, 3.12.1.5 a), 3.14.1.8, 3.14.1.10, 3.15.1.3.6, A.3.5.2
--  @req 4.4.9.1.4, 4.4.11.1.5.1, 4.4.12.1.7, 4.4.18.1.6, 4.5.1.4, 5.4.3.2 A35
--  @req 5.11.2.2 A035
package EVC_Core
  with SPARK_Mode => On,
       Abstract_State => State,
       Initializes => State
is

   type Cycle_T is mod 2**32;    -- wraps after 13 years at 10 Hz
   type Time_Ms_T is mod 2**64;  -- on-board time, ms since Initialise

   --  State, for the contracts, the tests and the hosts

   function Mode return Mode_T
     with Global => State;

   --  The level and its status (EVC_Levels)
   function Level_Status return Level_Status_T
     with Global => EVC_Levels.State;

   --  The stored level; meaningful when Level_Status is Valid
   function Level return Level_T
     with Global => EVC_Levels.State;

   function Failed return Boolean
     with Global => State;

   --  4.11.1.3: the data kept over No Power read as after a cold movement
   --  (Power_Up): nothing of them is made valid by the cold movement
   --  detection, the table of priority of the trackside supported levels
   --  is deleted at the first odometer sample (Modes.Revalidate_Kept)
   function Kept_Read_As_Moved return Boolean
     with Ghost, Global => State;

   --  4.10 column NP (unchanged): the language used to display
   --  information to the driver, the last the driver selected
   --  (MSG_DRIVER_DATA kind 10), kept over No Power (EVC_Retained);
   --  EVC_Retained.No_Language before any
   --  @req 4.10.1.3 Table
   function Language return EVC_Retained.Language_T
     with Global => State;

   --  4.4.6.1.6, 4.4.15.1.5, 4.4.20.1.10: the modes of a sleeping, non
   --  leading or Passive Shunting engine, which a safety critical fault
   --  shall not stop if possible: the fault is memorised there. A fault
   --  memorised in Passive Shunting stays memorised when the mode changes
   --  to Sleeping by [14] (4.6.2: no cell from SL to SF; 4.4.20.1.10
   --  "handled when PS is left" read with 4.4.6.1.6: SL keeps it too),
   --  and is handled when the engine leaves the three modes. Decision:
   --  the user, 2026-12-13
   function Fault_Kept_Mode (M : Mode_T) return Boolean is
     (M in M_SL | M_NL | M_PS)
     with Global => null;

   --  A safety critical fault occurred in one of those modes and is
   --  memorised, to be handled when the engine leaves them (Enter_Failure,
   --  Tick)
   function Fault_Memorised return Boolean
     with Global => State;

   --  Cycles run since Initialise
   function Cycle return Cycle_T
     with Global => State;

   function Time_Ms return Time_Ms_T
     with Global => State;

   --  The local time of the driver now (3.18.5.1, 3.18.5.2), seconds
   --  since 2000-01-01 00:00:00 of the local calendar: UTC from the
   --  calendar clock (Set_UTC) plus the offset of the installation's
   --  time zone of the country or region of the LRBG (EVC_Config's
   --  zones); UTC while no zone holds it or no LRBG is known; the
   --  on-board clock since time 0 while UTC is unknown. The time of day
   --  of MSG_STATUS and of the text messages
   function Local_Time return Interfaces.Unsigned_64
     with Global => (State, EVC_Position.State, EVC_Config.State);

   --  The driver isolated the on-board (a MSG_DRIVER_ACTION 20 on the
   --  DMI port) since the last cycle: 4.6.3 condition [1] holds at the
   --  next Tick
   function Isolation_Requested return Boolean
     with Global => EVC_Driver_Requests.State;

   --  Inputs accepted and rejected on each port since Initialise
   --  (saturating)
   function Accepted (Port : Port_T) return Natural
     with Global => State;
   function Rejected (Port : Port_T) return Natural
     with Global => State;

   --  Inputs accepted on a port but dropped because the latch of the
   --  cycle was full (BTM: the 8 telegrams of a balise group, RTM: 4
   --  radio messages and 4 connection events), since Initialise
   --  (saturating)
   function Overflowed (Port : Port_T) return Natural
     with Global => State;

   --  Operations

   --  The power-up of a new on-board: it starts in No Power (SUBSET-026
   --  4.4.4.1.1) and nothing is stored, the store of the data kept over
   --  No Power (EVC_Retained) is empty. The installation configuration
   --  (Configure) stays, as the installation does over a power-up.
   --  @req 4.4.4.1.2
   procedure Initialise
     with Global => (Output => (State, EVC_Received.Store,
                                EVC_Retained.State,
                                EVC_Position.State, EVC_Odometry.State,
                                EVC_Origins.State,
                                EVC_Stored_Information.State,
                                EVC_Track_Description.State,
                                EVC_Movement_Authority.State,
                                EVC_Track_Conditions.State,
                                EVC_National_Values.State,
                                EVC_Train_Data.State,
                                EVC_Driver_Requests.State,
                                EVC_Train_Inputs.State,
                                EVC_Levels.State,
                                EVC_Mission.State,
                                EVC_Procedures.State,
                                EVC_Text_Messages.State,
                                EVC_LS_Display.State,
                                EVC_JRU_Records.State,
                                EVC_Radio.State, EVC_Radio.Queue,
                                EVC_Sessions.State, EVC_Sessions.Contact,
                                EVC_Level_Sessions.State,
                                EVC_Radio_Authority.State,
                                EVC_Radio_Info.State,
                                EVC_System_Version.State,
                                EVC_VBC.State, EVC_Loop.State),
                     Input  => EVC_Config.State,
                     In_Out => (EVC_Outbox.Queue, EVC_Outbox.Command,
                                EVC_Outbox.Room)),
          Post => Mode = M_NP
                  and then not Failed
                  and then not Fault_Memorised
                  and then Room_Kept
                  and then Level_Status = Unknown
                  and then Cycle = 0
                  and then Time_Ms = 0
                  and then not Isolation_Requested
                  and then EVC_Outbox.Used = 0
                  and then not EVC_Received.Has_Telegram
                  and then not EVC_Received.Has_Message
                  and then EVC_Position.Status = EVC_Position.Unknown
                  and then not EVC_Position.LRBG.Valid
                  and then Installed;

   --  4.11.1.3: whether Power_Up reads the kept image as after a cold
   --  movement, by the host's Kind and the mark the store held before it:
   --  at a reset with the power on, or an image with a mark
   function Read_As_Moved (Kind   : EVC_Retained.Start_T;
                           Before : EVC_Retained.Mark_T) return Boolean is
     (EVC_Retained."=" (Kind, EVC_Retained.Reset_With_Power)
      or else EVC_Retained."/=" (Before, EVC_Retained.No_Mark))
     with Ghost, Global => null;

   --  The mode after Power_Up, by the host's Kind and the mark before it
   --  (4.6.2: SF left by [29] or [1] only; 4.4.3.1.3: no transition from
   --  IS): at a reset with the power on the mark of Isolation brings IS
   --  back, the mark of System Failure SF, and so does the mark of a
   --  fault memorised in SL, NL or PS (decision, the restrictive side:
   --  the reset leaves the mode, the fault is handled, 4.4.20.1.10); else
   --  No Power is left to NP
   function Mode_After_Power_Up (Kind   : EVC_Retained.Start_T;
                                 Before : EVC_Retained.Mark_T)
                                 return Mode_T is
     (if EVC_Retained."=" (Kind, EVC_Retained.Reset_With_Power)
        and then EVC_Retained."=" (Before, EVC_Retained.Isolation_Mark)
      then M_IS
      elsif EVC_Retained."=" (Kind, EVC_Retained.Reset_With_Power)
        and then Before in EVC_Retained.Failure_Mark
                         | EVC_Retained.Fault_Mark
      then M_SF
      else M_NP)
     with Ghost, Global => null;

   --  The power-up after a No Power period: as Initialise, but the data
   --  kept over No Power (4.10 column NP, EVC_Retained: the train
   --  position, the level and the table of priority of the trackside
   --  supported levels) are restored with the status "invalid"
   --  (3.6.1.3.3), the kept LRBG the SOLR (3.6.4.2.2.1); the cold
   --  movement detection read at the first odometer sample then makes
   --  them valid or leaves them invalid (4.11.1.1, 4.11.1.3). The first
   --  power-up of an on-board is Initialise. Kind, the host's: after a
   --  reset with the power on, the mark of System Failure kept brings
   --  the on-board up in SF (Enter_Failure), the mark of Isolation in IS
   --  (nothing sent here: the first cycle is a cycle in IS), the mark of
   --  a fault memorised in SL, NL or PS in SF (decision, the restrictive
   --  side: the reset leaves the mode, so the fault is handled); after
   --  the power was off the mark is dropped and no fault is kept. Only
   --  what was valid when kept may become valid again, and nothing of an
   --  image with a mark (kept before System Failure, marked Isolation
   --  whatever the way into it, or kept with a memorised fault: the
   --  user's decisions of 2026-12-13) or at a reset with the power on
   --  (Kept_Read_As_Moved: read as a cold movement, 4.11.1.3). The order
   --  of SH, PS or SM is evaluated (4.11.1.4) only from an image without
   --  a mark or with the mark of a fault (PS was the mode left to No
   --  Power). The postcondition is one record compared
   --  (Power_Up_Outcome, Power_Up_Expected). The store then holds the
   --  image of
   --  this power-up (the restored data as they are, the mark only when
   --  SF or IS), for the
   --  host to write before the first cycle.
   --  @req 3.6.4.2.2.1, 3.15.8.2, 4.11.1.1, 4.11.1.3, 4.4.5.1.2, 4.6.2 Table
   --  @req 4.11.1.4
   procedure Power_Up
     (Kind : EVC_Retained.Start_T := EVC_Retained.Power_Was_Off)
     with Global => (Output => (State, EVC_Received.Store,
                                EVC_Odometry.State,
                                EVC_Origins.State,
                                EVC_Stored_Information.State,
                                EVC_Track_Description.State,
                                EVC_Movement_Authority.State,
                                EVC_Track_Conditions.State,
                                EVC_National_Values.State,
                                EVC_Train_Data.State,
                                EVC_Driver_Requests.State,
                                EVC_Train_Inputs.State,
                                EVC_Mission.State,
                                EVC_Procedures.State,
                                EVC_Text_Messages.State,
                                EVC_LS_Display.State,
                                EVC_JRU_Records.State,
                                EVC_Position.State, EVC_Levels.State,
                                EVC_Radio.State, EVC_Radio.Queue,
                                EVC_Sessions.State, EVC_Sessions.Contact,
                                EVC_Level_Sessions.State,
                                EVC_Radio_Authority.State,
                                EVC_Radio_Info.State,
                                EVC_System_Version.State,
                                EVC_VBC.State, EVC_Loop.State),
                     Input  => EVC_Config.State,
                     In_Out => (EVC_Outbox.Queue, EVC_Outbox.Command,
                                EVC_Outbox.Room, EVC_Retained.State)),
          --  4.6.2: SF left by [29] or [1] only; 4.4.3.1.3: no transition
          --  from IS: the mark of either honoured at a reset with the
          --  power on, dropped after the power was off (the user's
          --  decision); 4.11.1.3: an image with a mark or at a reset read
          --  as after a cold movement
          Post => Power_Up_Outcome
                    = Power_Up_Expected (Kind, EVC_Retained.Mark'Old);

   --  For a host that keeps the data over No Power (4.10 column NP):
   --  the image of what Power_Up would restore, as the last cycle left
   --  it (EVC_Retained.Image_Length bytes encoded and copied once, its
   --  CRC computed once), and the copy of the host's two it overwrites.
   --  Taken after a cycle (Tick), as often as the host writes.
   procedure Take_Retained (Image : out EVC_Retained.Image_T;
                            Copy  : out EVC_Retained.Copy_T)
     with Global => (Input  => EVC_Retained.State,
                     In_Out => EVC_Retained.Sequence),
          Post => Copy /= EVC_Retained.None;

   --  At the host's start, before Power_Up (or Initialise for a new
   --  on-board): the host's two copies, either empty or damaged. The
   --  valid one with the newer counter is restored at Power_Up; with
   --  none, nothing is kept (4.11.1.3: nothing becomes valid without
   --  the information): the power-up of an on-board that kept nothing,
   --  the level and the position unknown.
   --  @req 4.11.1.1, 4.11.1.3
   procedure Give_Retained (First, Second : EVC_Bytes.Byte_Array;
                            Used          : out EVC_Retained.Copy_T)
     with Global => (Output => EVC_Retained.State,
                     In_Out => EVC_Retained.Sequence),
          Post => (if Used = EVC_Retained.None
                   then not EVC_Retained.Saved);

   --  The UTC time at the on-board time 0, seconds since 2000-01-01
   --  00:00:00 UTC, for the date and time of the juridical messages
   --  (SUBSET-027 4.1.1.2 a, 4.2.3.3, 4.2.3.4): given by the port from
   --  its clock; without it the date and the time are recorded
   --  "unknown". Initialise and Power_Up forget it.
   procedure Set_UTC (Seconds : Interfaces.Unsigned_32)
     with Global => (In_Out => State);

   --  The installation configuration (EVC_Config): data, not code

   --  A valid image was loaded (else the configuration is
   --  EVC_Config.Default)
   function Configured return Boolean
     with Global => EVC_Config.State;

   --  The configuration in use: always valid (the ranges and Table 3 of
   --  3.13.2.2.6.1)
   function Configuration return EVC_Config.Config_T
     with Global => EVC_Config.State,
          Post => EVC_Config.Valid (Configuration'Result);

   --  The position uses the antenna of the configuration
   function Installed return Boolean is
     (EVC_Position.Front_Offset (EVC_Distances.Plus)
        = EVC_Config.Current.Antenna_To_Cab_A
      and then EVC_Position.Front_Offset (EVC_Distances.Minus)
                 = EVC_Config.Current.Antenna_To_Cab_B)
     with Global => (EVC_Config.State, EVC_Position.State);

   --  The installation configuration as a byte image (EVC_Config: the
   --  layout, the CRC, the checks). The host calls it before or at
   --  Initialise: it is accepted while the on-board is in No Power
   --  (before the first cycle after the power-up), refused in any other
   --  mode (an installation does not change under a running on-board);
   --  it stays over Initialise. A valid image becomes the configuration;
   --  an invalid or refused one is counted (EVC_Config.Rejections) and
   --  leaves the previous configuration. Either is recorded on the JRU
   --  at the next cycle (EVC_Ports, event 33).
   --  @req 3.13.2.2.6.1
   procedure Configure (Bytes : EVC_Bytes.Byte_Array)
     with Global => (Input  => State,
                     In_Out => (EVC_Config.State, EVC_Position.State)),
          Post => (if Mode = M_NP
                     and then EVC_Config.Decoded (Bytes).Status
                                = EVC_Config.Accepted
                   then Configured
                        and then Configuration
                                   = EVC_Config.Decoded (Bytes).Config
                   else Configured = Configured'Old
                        and then Configuration = Configuration'Old)
                  and then EVC_Config.Valid (Configuration)
                  and then Installed
                  and then EVC_Config.Report_Pending
                  and then EVC_Position.Status = EVC_Position.Status'Old
                  and then EVC_Position.LRBG = EVC_Position.LRBG'Old;

   --  One input on a port. It is checked against the documented shape
   --  (EVC_Ports) and ignored when it does not match; otherwise it is
   --  latched for the next cycle. Nothing changes the mode here. A failed
   --  on-board takes the driver's isolation in SF (4.6.2: SF left to IS
   --  by [1], at the next Tick) and in IS (the mode told again at the
   --  next Tick, 4.4.3.1.2), counted; every other input dropped
   --  uncounted.
   procedure Handle_Input (Port : Port_T; Payload : EVC_Bytes.Byte_Array)
     with Global => (In_Out   => (State, EVC_Driver_Requests.State),
                     Proof_In => EVC_Outbox.Room),
          Post => Mode = Mode'Old
                  and then Failed = Failed'Old
                  and then Cycle = Cycle'Old
                  and then (if Isolation_Requested'Old
                            then Isolation_Requested)
                  and then Room_Carried (Room_Kept'Old);

   --  The brake and traction cut-off commands of the TIU output sent last
   --  (EVC_Ports TIU_EBC, TIU_SBC, TIU_TCO)
   function Commands_Sent return EVC_Bytes.Byte
     with Ghost, Global => State;

   --  1 when the command Mask is in Commands, else 0
   function In_Commands (Commands, Mask : EVC_Bytes.Byte) return Natural is
     (if (Commands and Mask) /= 0 then 1 else 0)
     with Ghost;

   --  SUBSET-027 4.3.1.1 at a failure whose command is the emergency brake
   --  alone, Before the commands sent until then: the juridical records
   --  written last (EVC_Outbox.Log_NID) are the message 1 where the mode
   --  changed to SF, then the message 3 where the emergency brake was not
   --  commanded, the message 4 where the service brake was and the message
   --  43 where the traction cut-off was, in that order
   function Failure_Logged (Mode_Changed : Boolean;
                            Before       : EVC_Bytes.Byte) return Boolean is
     (EVC_Outbox.Log_Count
        >= Boolean'Pos (Mode_Changed) + (1 - In_Commands (Before, TIU_EBC))
           + In_Commands (Before, TIU_SBC) + In_Commands (Before, TIU_TCO)
      and then
      (if In_Commands (Before, TIU_TCO) = 1
       then EVC_Outbox.Log_NID (EVC_Outbox.Log_Count)
            = EVC_JRU_Messages.NID_TCO_State)
      and then
      (if In_Commands (Before, TIU_SBC) = 1
       then EVC_Outbox.Log_NID (EVC_Outbox.Log_Count
                                - In_Commands (Before, TIU_TCO))
            = EVC_JRU_Messages.NID_SB_State)
      and then
      (if In_Commands (Before, TIU_EBC) = 0
       then EVC_Outbox.Log_NID (EVC_Outbox.Log_Count
                                - In_Commands (Before, TIU_TCO)
                                - In_Commands (Before, TIU_SBC))
            = EVC_JRU_Messages.NID_EB_State)
      and then
      (if Mode_Changed
       then EVC_Outbox.Log_NID (EVC_Outbox.Log_Count
                                - In_Commands (Before, TIU_TCO)
                                - In_Commands (Before, TIU_SBC)
                                - (1 - In_Commands (Before, TIU_EBC)))
            = EVC_JRU_Messages.NID_General))
     with Ghost, Global => EVC_Outbox.Queue;

   --  The juridical records after a failure out of the mode From, B the
   --  bytes queued and Before the commands sent until then: the records
   --  of B kept in their order, every other output dropped, then the
   --  juridical messages not written yet as far as the queue takes them,
   --  none left (those it has no room for lost, counted: JRU_Lost), then
   --  the failure's own events, each where its state changes, in the room
   --  kept for them (SUBSET-027 4.3.1.1). This and the next are each one
   --  condition with its own contract, so that the postcondition of
   --  Enter_Failure naming them is one proof goal
   function Failure_Kept (B : EVC_Bytes.Byte_Array) return Boolean
     with Ghost, Global => EVC_Outbox.Queue,
          Post => Failure_Kept'Result
                  = (EVC_Outbox.Kept_From (B)
                     and then EVC_Outbox.Image_In_Queue
                     and then EVC_Outbox.JRU_Kept = 0);
   function Failure_Events (From   : Mode_T;
                            Before : EVC_Bytes.Byte) return Boolean
     with Ghost, Global => (State, EVC_Outbox.Queue),
          Post => Failure_Events'Result
                  = (if Mode not in M_IS | M_SL | M_NL | M_PS
                     then Failure_Logged (Transition_Exists (From, M_SF),
                                          Before));
   --  Failure_Kept, and the failure's own events where the room kept for
   --  them was empty at the failure (Room_Was: EVC_Outbox.Room_Empty'Old)
   function Failure_Queued (B        : EVC_Bytes.Byte_Array;
                            From     : Mode_T;
                            Before   : EVC_Bytes.Byte;
                            Room_Was : Boolean) return Boolean
     with Ghost, Global => (State, EVC_Outbox.Queue),
          Post => Failure_Queued'Result
                  = (Failure_Kept (B)
                     and then (if Room_Was
                               then Failure_Events (From, Before)));

   --  SUBSET-027 4.3.1.1 with 4.4.5.1.2: the room kept for a failure's own
   --  records is empty while the on-board has not failed; only
   --  Enter_Failure writes it (EVC_Outbox.Flush_Failure_Message), the
   --  power-up empties it, and every other step keeps it by not naming
   --  EVC_Outbox.Room. Room_Carried: where it held before (Was), it holds
   --  (one condition with its own contract)
   function Room_Kept return Boolean
     with Ghost, Global => (State, EVC_Outbox.Room),
          Post => Room_Kept'Result
                  = (if not Failed then EVC_Outbox.Room_Empty);

   --  What Power_Up states of the state it leaves, as one ghost record
   --  compared (as EVC_Odometry.Check_Frame), so that its postcondition
   --  is one check: the image read as moved (Kept_Read_As_Moved), the
   --  mode, failed, the mark in the store, an image saved, a fault
   --  memorised, the failure's room (Room_Kept), no cycle run, the level,
   --  the train position and the RBC contact valid. The table of priority
   --  of the trackside supported levels has no field: EVC_Levels states
   --  no status of it apart from the level's (Level_Valid), Clear's
   --  postcondition does not state it empty, and Restore_Order's does not
   --  keep Invalid_Kept when it evaluates nothing; its deletion from an
   --  image read as moved is Modes.Revalidate_Kept's postcondition
   type Power_Up_Outcome_T is record
      Moved          : Boolean := False;
      Mode_Now       : Mode_T := M_NP;
      Failed_Now     : Boolean := False;
      Mark           : EVC_Retained.Mark_T := EVC_Retained.No_Mark;
      Saved          : Boolean := False;
      Fault          : Boolean := False;
      Room           : Boolean := False;
      No_Cycle       : Boolean := False;
      Level_Valid    : Boolean := False;
      Position_Valid : Boolean := False;
      Contact_Valid  : Boolean := False;
   end record
     with Ghost;

   function Power_Up_Outcome return Power_Up_Outcome_T is
     ((Moved          => Kept_Read_As_Moved,
       Mode_Now       => Mode,
       Failed_Now     => Failed,
       Mark           => EVC_Retained.Mark,
       Saved          => EVC_Retained.Saved,
       Fault          => Fault_Memorised,
       Room           => Room_Kept,
       No_Cycle       => Cycle = 0,
       Level_Valid    => Level_Status = Valid,
       Position_Valid => EVC_Position.Status = EVC_Position.Valid,
       Contact_Valid  => EVC_Radio.Contact.Valid))
     with Ghost, Global => (State, EVC_Retained.State, EVC_Outbox.Room,
                            EVC_Levels.State, EVC_Position.State,
                            EVC_Radio.State);

   --  4.6.2, 4.4.3.1.3, 4.11.1.1, 4.11.1.3: the outcome of Power_Up by
   --  the host's Kind and the mark before it: read as moved at a reset or
   --  from a mark (Read_As_Moved); the mode by Mode_After_Power_Up, failed
   --  in SF, the mark of the mode kept (Isolation's in IS, System
   --  Failure's in SF, none else: a power-off drops it); the power-up's
   --  image saved, no fault memorised, the failure's room kept, no cycle,
   --  the level, the position and the RBC contact not valid
   function Power_Up_Expected (Kind   : EVC_Retained.Start_T;
                               Before : EVC_Retained.Mark_T)
                               return Power_Up_Outcome_T is
     ((Moved          => Read_As_Moved (Kind, Before),
       Mode_Now       => Mode_After_Power_Up (Kind, Before),
       Failed_Now     => Mode_After_Power_Up (Kind, Before) = M_SF,
       Mark           =>
         (case Mode_After_Power_Up (Kind, Before) is
            when M_IS   => EVC_Retained.Isolation_Mark,
            when M_SF   => EVC_Retained.Failure_Mark,
            when others => EVC_Retained.No_Mark),
       Saved          => True,
       Fault          => False,
       Room           => True,
       No_Cycle       => True,
       Level_Valid    => False,
       Position_Valid => False,
       Contact_Valid  => False))
     with Ghost, Global => null;
   function Room_Carried (Was : Boolean) return Boolean
     with Ghost, Global => (State, EVC_Outbox.Room),
          Post => Room_Carried'Result = (if Was then Room_Kept);

   --  The emergency brake record after a failure out of the mode From
   --  (4.4.5.1.2), never dropped, but in IS (4.4.3.1.1) and in a mode of
   --  a memorised fault, and the mode SF where the transition exists
   function Failure_Braked (From : Mode_T) return Boolean
     with Ghost, Global => (State, EVC_Outbox.Command),
          Post => Failure_Braked'Result
                  = ((if From in M_IS | M_SL | M_NL | M_PS
                      then not EVC_Outbox.TIU_Command_Held
                      else EVC_Outbox.Holds_TIU_Command
                             (TIU_Output (TIU_EBC, TIU_Reason_Failure)))
                     and then (if Transition_Exists (From, M_SF)
                               then Mode = M_SF else Mode = From));

   --  The juridical records of a failed on-board as Enter_Failure leaves
   --  them (SUBSET-027 4.3.1.1): the records queued at the failure kept in
   --  their order, the juridical messages not written yet after them as
   --  far as the queue takes them, none left, then, in the room kept for
   --  them where it was empty, the failure's own events (Failure_Logged) from
   --  the mode and the commands sent until the failure. One condition with
   --  its own
   --  contract, in the body
   function Failure_Recorded return Boolean
     with Ghost, Global => (State, EVC_Outbox.Queue);

   --  The outputs of a failed on-board as Enter_Failure leaves them out of
   --  a mode with no memorised fault: the juridical records of
   --  Failure_Recorded (SUBSET-027 4.3.1.1: the events that happened stay
   --  recorded, the failure's own events with them), every other
   --  pending output dropped, the mode System Failure (4.4.5.1.1), the
   --  emergency brake record for the failure after them (4.4.5.1.2); in
   --  Isolation, where no transition to SF exists and the on-board is
   --  isolated from the brakes (4.4.3.1.1), no brake record
   function Failure_Commanded return Boolean is
     (Failed
      and then Failure_Recorded
      and then (if Mode = M_IS
                then not EVC_Outbox.TIU_Command_Held
                else Mode = M_SF
                     and then EVC_Outbox.Holds_TIU_Command
                                (TIU_Output (TIU_EBC, TIU_Reason_Failure))))
     with Ghost,
          Global => (State, EVC_Outbox.Queue, EVC_Outbox.Command);

   --  One cycle of the on-board, Dt_Ms milliseconds after the previous
   --  one (any value: 0 and the largest are allowed). While a fault is
   --  memorised (Enter_Failure in SL, NL or PS) the cycle runs as any;
   --  in the cycle whose mode is none of them any more the on-board
   --  enters the failure as Enter_Failure does in that mode. The cycle of
   --  a failed on-board makes one change only: SF to IS when the driver's
   --  isolation was taken (Handle_Input), told once
   --  (Outputs.Tell_Isolation); in IS a further isolation taken is
   --  answered by the mode to the DMI alone (Outputs.Tell_Isolation_Again)
   --  @req 3.6.1.5, 3.6.4.1.5, 3.6.4.1.5 a), 3.6.4.1.5 b), 4.4.19.1.4.6
   --  @req 3.14.1.2, 4.4.5.1.2, 4.6.2 Table
   procedure Tick (Dt_Ms : Natural)
     with Global => (In_Out => (State, EVC_Outbox.Queue, EVC_Outbox.Command,
                                 EVC_Outbox.Room, EVC_Retained.State,
                                EVC_Received.Store, EVC_Position.State,
                                EVC_Odometry.State, EVC_Origins.State,
                                EVC_Stored_Information.State,
                                EVC_Track_Description.State,
                                EVC_Movement_Authority.State,
                                EVC_Track_Conditions.State,
                                EVC_National_Values.State,
                                EVC_Config.State,
                                EVC_Train_Data.State,
                                EVC_Driver_Requests.State,
                                EVC_Train_Inputs.State,
                                EVC_Levels.State,
                                EVC_Mission.State,
                                EVC_Procedures.State,
                                EVC_Text_Messages.State,
                                EVC_LS_Display.State,
                                EVC_JRU_Records.State,
                                EVC_Radio.State, EVC_Radio.Queue,
                                EVC_Sessions.State, EVC_Sessions.Contact,
                                EVC_Level_Sessions.State,
                                EVC_Radio_Authority.State,
                                EVC_Radio_Info.State,
                                EVC_System_Version.State,
                                EVC_VBC.State, EVC_Loop.State)),
          Post => Failed = (Failed'Old
                            or else (Fault_Memorised'Old
                                     and then not Fault_Kept_Mode (Mode)))
                  and then
                  (if Failed'Old
                   then Cycle = Cycle'Old
                        and then
                        --  4.6.2 SF to IS by [1], 4.4.3.1.1: the one
                        --  change of a failed on-board, no brake commanded
                        (if Mode'Old = M_SF and then Isolation_Requested'Old
                         then Mode = M_IS
                              and then Transition_Exists (M_SF, M_IS)
                              and then not Isolation_Requested
                              and then EVC_Retained.Isolation_Marked
                              and then EVC_Outbox.Holds_TIU_Command
                                         (EVC_Ports.TIU_Output (0, 0))
                         --  4.4.3.1.2: in IS the request answered by the
                         --  mode to the DMI (Outputs.Tell_Isolation_Again),
                         --  nothing else moving
                         elsif Mode'Old = M_IS and then Isolation_Requested'Old
                         then Mode = M_IS
                              and then not Isolation_Requested
                              and then EVC_Outbox.Used >= EVC_Outbox.Used'Old
                              and then EVC_Outbox.TIU_Command_Held
                                         = EVC_Outbox.TIU_Command_Held'Old
                              and then EVC_Bytes."="
                                         (EVC_Outbox.TIU_Command,
                                          EVC_Outbox.TIU_Command'Old)
                         else Mode = Mode'Old
                              and then EVC_Outbox.Used = EVC_Outbox.Used'Old
                              --  the record Enter_Failure left stays until
                              --  taken
                              and then EVC_Outbox.TIU_Command_Held
                                         = EVC_Outbox.TIU_Command_Held'Old
                              and then EVC_Bytes."="
                                         (EVC_Outbox.TIU_Command,
                                          EVC_Outbox.TIU_Command'Old))
                   --  4.4.6.1.6, 4.4.15.1.5, 4.4.20.1.10: the fault
                   --  memorised is handled in the cycle the mode is left
                   elsif Failed
                   then Failure_Commanded
                   else
                     Cycle = Cycle'Old + 1
                     --  the on-board runs, so it is powered: condition
                     --  [29] never holds and [4] always does
                     and then Mode /= M_NP
                     --  only the transitions of 4.6.2
                     and then (Mode = Mode'Old
                               or else Transition_Exists (Mode'Old, Mode))
                     --  4.4.3.1.3: nothing leaves Isolation
                     and then (if Mode'Old = M_IS then Mode = M_IS)
                     --  4.6.2: NP -> IS [1] -p1- before NP -> SB [4] -p2-
                     and then (if Mode'Old = M_NP
                               then Mode = (if Isolation_Requested'Old
                                            then M_IS else M_SB))
                     and then not Isolation_Requested
                     --  3.14.1, 4.4.5.1.2, 4.4.3.1.1: the commands of the
                     --  cycle are queued for the train interface
                     and then TIU_Commands_Queued
                     --  3.14.1.5, 3.14.1.11, 4.12.1.2, Tables 6, 10, 11,
                     --  14: a brake stopped only by its release conditions
                     --  or by the mode entered
                     and then Brakes_Released (Brake_Reasons'Old, Mode'Old)
                     and then Fault_Memorised = Fault_Memorised'Old)
                  --  SUBSET-026 3.6.1.5: the orientation changes only
                  --  with the cab status, to the cab that is active, or
                  --  with a Supervised Manoeuvre authorisation (3.6.1.5.1)
                  and then
                  (if EVC_Position.Orientation
                        /= EVC_Position.Orientation'Old
                   then EVC_Position.Active_Cab
                          = (if EVC_Position.Orientation
                                  = EVC_Distances.Plus
                             then EVC_Position.Cab_A
                             else EVC_Position.Cab_B)
                        or else EVC_Position.Manoeuvre_Orientation)
                  --  3.6.4.1.2: against the same LRBG and orientation the
                  --  confidence interval never shrinks. Decision: the
                  --  clause holds for the odometer's part (Doubt_Over,
                  --  Doubt_Under), what grows with the distance travelled;
                  --  the gamma terms of 3.6.4.1.5 (Gamma_Over,
                  --  Gamma_Under) follow the Train Data and the Supervised
                  --  Manoeuvre state and are not part of it
                  and then
                  (if EVC_Position.LRBG = EVC_Position.LRBG'Old
                     and then EVC_Position.Orientation
                                = EVC_Position.Orientation'Old
                     and then EVC_Position.Manoeuvre_Orientation
                                = EVC_Position.Manoeuvre_Orientation'Old
                   then EVC_Position.Doubt_Over
                          >= EVC_Position.Doubt_Over'Old
                        and then EVC_Position.Doubt_Under
                                   >= EVC_Position.Doubt_Under'Old)
                  --  the installation configuration does not change in
                  --  service (only Configure, in No Power, changes it)
                  and then Configuration = Configuration'Old
                  and then Configured = Configured'Old
                  --  SUBSET-027 4.3.1.1: the room of a failure's records
                  --  empty while the on-board has not failed
                  and then Room_Carried (Room_Kept'Old);

   --  Move the queued outputs to Buffer: records (port u8, length u16,
   --  payload) as EVC_Outbox describes, as many whole records as fit;
   --  the others stay queued. Last is Buffer'First - 1 when nothing is
   --  pending. Buffer holds whole records only, one after the other
   --  (EVC_Outbox.Whole_Records), and a command record taken is one of
   --  them (EVC_Outbox.Command_Taken). The queue holds up to
   --  EVC_Outbox.Capacity bytes, the records of a failure's own events
   --  in a room of their own (EVC_Outbox.Room, Failure_Room bytes) given
   --  after them, and the TIU command record
   --  beside them (EVC_Outbox.TIU_Command_Room): a buffer of
   --  EVC_Outbox.Take_Room bytes (2582) takes everything in one take. A
   --  record that does not fit stays queued and so do those behind it,
   --  the order being kept: with a buffer smaller than a record queued,
   --  no record is taken from that one on, the command record behind it
   --  is replaced every cycle and never taken, and the platform's
   --  watchdog applies the emergency brake (EVC_Ports at the TIU output).
   --  (Buffer'First >= 1 holds for any buffer but a null one declared
   --  with a lower bound below 1.)
   procedure Take_Outputs (Buffer : out EVC_Bytes.Byte_Array;
                           Last   : out Natural)
     with Global => (In_Out   => (EVC_Outbox.Queue, EVC_Outbox.Command,
                                  EVC_Outbox.Room),
                     Proof_In => State),
          Pre => Buffer'First >= 1,
          Post => Last >= Buffer'First - 1
                  and then Last - (Buffer'First - 1) <= Buffer'Length
                  and then EVC_Outbox.Whole_Records (Buffer, Last)
                  and then
                  (if EVC_Outbox.TIU_Command_Held'Old
                     and then not EVC_Outbox.TIU_Command_Held
                   then EVC_Outbox.Command_Taken
                          (Buffer, Last, EVC_Outbox.TIU_Command))
                  and then Room_Carried (Room_Kept'Old);

   --  Containment of internal failures, as DMI_Core has it. The host
   --  calls Enter_Failure when any operation above failed (exception
   --  handler in a full runtime, last chance handler or trap handler
   --  otherwise). The pending outputs are dropped and the on-board
   --  commands the emergency brake as far as it can (4.4.5.1.2,
   --  4.4.5.3.1): one TIU command record is left, the emergency brake for
   --  the failure (EVC_Ports TIU_Reason_Failure). From then on and until
   --  Initialise, inputs and time are ignored and nothing more is output:
   --  the on-board falls silent, the DMI shows SF when its link
   --  supervision expires, and the platform's watchdog, which sees no
   --  more TIU command records, keeps the emergency brake (the platform's
   --  part, EVC_Ports at the TIU output). Decision (4.4.3.1.1): in IS,
   --  isolated from the brakes, no record is left. The mode becomes
   --  System Failure where 4.6.2 has that transition (condition [13],
   --  4.4.5.1.1). In SL, NL and PS (4.4.6.1.6, 4.4.15.1.5, 4.4.20.1.10:
   --  if possible, the train must not be stopped by a safety critical
   --  fault there) the fault is memorised instead: the on-board is not
   --  failed and runs on, its outputs of the cycle and its command record
   --  kept, the fault recorded (SUBSET-027 4.2.4.27, at each occurrence:
   --  4.3.1.1), in SL and NL the error information to the RBC requested
   --  and in SL the session to report it (EVC_Sessions.Take_Fault,
   --  4.4.6.1.10 c)); Tick enters the failure in the cycle the mode is none of
   --  them any more. Decision (the clauses are silent): the memorised
   --  fault is not kept over No Power, and from PS to SL it stays
   --  memorised (handled there as a fault of SL is).
   --  A fault of Enter_Failure memorised in M, the on-board running on in
   --  that mode: in SL and NL its error information to the RBC requested
   --  (4.4.6.1.6, 4.4.15.1.5), in SL the session to report it
   --  (4.4.6.1.10 c))
   function Fault_Kept (M : Mode_T) return Boolean is
     (not Failed and then Fault_Memorised and then Mode = M
      and then EVC_Sessions.Fault_Taken (M))
     with Ghost, Global => (State, EVC_Sessions.State);

   --  @req 4.4.5.1.1, 4.6.3 Table, 4.4.5.1.2
   procedure Enter_Failure
     with Global => (Input  => (EVC_Position.State, EVC_Odometry.State,
                                EVC_Levels.State, EVC_Mission.State,
                                EVC_Radio.State, EVC_System_Version.State),
                     In_Out => (State, EVC_Outbox.Queue,
                                EVC_Outbox.Command, EVC_Outbox.Room,
                                EVC_Sessions.State, EVC_Retained.State)),
          Post =>
            (if not Failed'Old and then Fault_Kept_Mode (Mode'Old)
             then Fault_Kept (Mode'Old)
                  and then EVC_Outbox.TIU_Command_Held
                             = EVC_Outbox.TIU_Command_Held'Old
                  and then EVC_Bytes."=" (EVC_Outbox.TIU_Command,
                                          EVC_Outbox.TIU_Command'Old)
             else Failed
                  and then Fault_Memorised = Fault_Memorised'Old
                  and then (if Mode = M_SF then EVC_Retained.Failure_Marked
                            else EVC_Retained."=" (EVC_Retained.Mark,
                                                   EVC_Retained.Mark'Old))
                  and then Failure_Queued (EVC_Outbox.Queue_Bytes'Old,
                                           Mode'Old, Commands_Sent'Old,
                                           EVC_Outbox.Room_Empty'Old)
                  and then Failure_Recorded
                  and then Failure_Braked (Mode'Old))
             and then Room_Carried (Room_Kept'Old)
             and then EVC_Retained.Saved = EVC_Retained.Saved'Old;

   --  The power-up, at a reset with the power on or after the power was
   --  off, of a store that holds no valid image (EVC_Retained.Give: both
   --  copies refused): the store is damaged (a board's installation
   --  writes an empty image into both copies,
   --  EVC_Retained.Installation_Image), so the on-board comes up in
   --  System Failure as a reset with the mark does, nothing kept, the
   --  emergency brake commanded and the failure told once, held until
   --  the power is cut; the store then holds an image with nothing kept
   --  and the mark, which the next power-up after the power was off
   --  restores as a new on-board (the user's decisions of 2026-12-11 and
   --  2026-12-12; 4.6.2 knows no reset: the restrictive side)
   --  @req 4.4.5.1.2
   procedure Power_Up_Damaged
     with Global => (Output => (State, EVC_Received.Store,
                                EVC_Retained.State,
                                EVC_Position.State, EVC_Odometry.State,
                                EVC_Origins.State,
                                EVC_Stored_Information.State,
                                EVC_Track_Description.State,
                                EVC_Movement_Authority.State,
                                EVC_Track_Conditions.State,
                                EVC_National_Values.State,
                                EVC_Train_Data.State,
                                EVC_Driver_Requests.State,
                                EVC_Train_Inputs.State,
                                EVC_Levels.State,
                                EVC_Mission.State,
                                EVC_Procedures.State,
                                EVC_Text_Messages.State,
                                EVC_LS_Display.State,
                                EVC_JRU_Records.State,
                                EVC_Radio.State, EVC_Radio.Queue,
                                EVC_Sessions.State, EVC_Sessions.Contact,
                                EVC_Level_Sessions.State,
                                EVC_Radio_Authority.State,
                                EVC_Radio_Info.State,
                                EVC_System_Version.State,
                                EVC_VBC.State, EVC_Loop.State),
                     Input  => EVC_Config.State,
                     In_Out => (EVC_Outbox.Queue, EVC_Outbox.Command,
                                EVC_Outbox.Room)),
          Post => Mode = M_SF and then Failed
                  and then EVC_Retained.Failure_Marked
                  and then not Fault_Memorised
                  and then Room_Kept
                  and then Cycle = 0;

   --  Speed and distance monitoring

   --  For the tests of the hosts (evc_test, evc_fuzz), not for an
   --  on-board in service: from the next cycle on and until Initialise,
   --  the speed and distance monitoring reads S instead of the snapshot
   --  of the stored information (EVC_Stored_Information.Current, 3.13.2);
   --  the stored information is still evaluated and still sends its
   --  frames. Called again, the last S counts.
   procedure Set_Snapshot_For_Test (S : EVC_Supervision_Input.Snapshot_T)
     with Global => (In_Out => State),
          Post => Mode = Mode'Old and then Failed = Failed'Old
                  and then Cycle = Cycle'Old;

   --  For the tests of the hosts, not for an on-board in service: the
   --  snapshot the cycle's readers had (the monitoring, the procedures,
   --  the mode machine, the outputs) into S, and whether it is the
   --  tests' one (Set_Snapshot_For_Test). The cycle takes it once, after
   --  the stored information is evaluated: the tests compare it with the
   --  stored information's of the cycle's end
   procedure Snapshot_For_Test (S     : out EVC_Supervision_Input.Snapshot_T;
                                Tests : out Boolean)
     with Global => State;

   --  For the tests of the hosts (evc_test, evc_fuzz), not for an
   --  on-board in service, like Set_Snapshot_For_Test: the scenarios of
   --  the position, the stored information and the supervision run in a
   --  mode of their choice: from the next cycle on, the mode is
   --  Mode (the mode machine runs from there), the level Level (valid)
   --  and the Train Data the default train of EVC_Train_Data (valid), as
   --  after a start of mission; in SR the SR data of the national values
   --  (EVC_Mission.Set_For_Test). Nothing of entering the mode (4.10,
   --  4.12) is done. The scenarios of the modes start their missions
   --  through the ports; those of the procedures (evc_test_procedures) start
   --  from a mode set here when the mode is not their subject.
   procedure Set_Mode_For_Test (Mode : Mode_T; Level : Level_T)
     with Global => (In_Out => (State, EVC_Levels.State, EVC_Mission.State,
                                EVC_Train_Data.State),
                     Input  => (EVC_National_Values.State,
                                EVC_Position.State, EVC_Odometry.State,
                                EVC_Radio.State)),
          Pre  => Mode /= M_NP,
          Post => EVC_Core.Mode = Mode and then Failed = Failed'Old
                  and then Cycle = Cycle'Old
                  and then EVC_Core.Level = Level
                  and then Level_Status = Valid;

   --  What the speed and distance monitoring found in the last cycle
   --  (3.13.10)
   function Supervision return EVC_SDM.Result_T
     with Global => State;

   --  The commands to the train interface of the last cycle (3.14.1)
   function Brake_Commands return EVC_Brake_Commands.Commands_T
     with Global => State;

   --  After a cycle: the command byte of the TIU output (EVC_Ports
   --  TIU_EBC, TIU_SBC, TIU_TCO) has the traction cut-off exactly when it
   --  is demanded (TCO_Demanded of the private part), the emergency brake
   --  and the service brake exactly when they are demanded by their
   --  sources (EB_Demanded, SB_Demanded: the supervision and the
   --  protections, SF, the procedures, the level, the texts, the safe
   --  radio connection (3.16.3.4.2 b), EVC_Sessions.Service_Brake as at
   --  the end of the cycle: the radio's outputs do not change it), the
   --  emergency brake instead of the service brake on a train without
   --  its interface; none in IS), and the outbox holds the TIU command
   --  record with that byte every cycle, the zero command included (the
   --  heartbeat of the platform's watchdog), never dropped
   --  (EVC_Outbox.Put_TIU_Command)
   function TIU_Commands_Queued return Boolean
     with Ghost,
          Global => (State, EVC_Outbox.Command, EVC_Levels.State,
                     EVC_Procedures.State, EVC_Text_Messages.State,
                     EVC_Sessions.Contact, EVC_Config.State);

   --  The brake command reasons the cycle keeps: the protections' and the
   --  data entries' (Brakes), the supervision's emergency brake and its
   --  re-evaluation after a mode change (4.12.1.2 c), the service brake
   --  of T_NVCONTACT (Contact, 3.16.3.4.2 b))
   type Brake_Reasons_T is record
      Brakes     : EVC_Brake_Commands.State_T;
      SDM_EB     : Boolean := False;
      Reevaluate : Boolean := False;
      Contact    : EVC_Sessions.Contact_Brake_T;
   end record
     with Ghost;

   function Brake_Reasons return Brake_Reasons_T
     with Ghost, Global => (State, EVC_Sessions.Contact);

   --  After a cycle that began with the reasons Before in Mode_Before
   --  (3.14.1.5, 3.14.1.11, 4.12.1.2, Tables 6, 10, 11, 14): a
   --  protection's brake or a data entry's stopped only at standstill with
   --  the driver's acknowledgement, or by entering a mode whose cell of
   --  the table of 4.12.1.2 is R (an SM cell M [2] by the orientation of
   --  the SM authorisation the mode change used); the supervision's
   --  emergency brake only
   --  as Tables 6, 10, 11, 14 allow (EVC_SDM.Revocable, Q_NVEMRRLS or the
   --  re-evaluation), with nothing supervised, or by entering a mode whose
   --  cell is R; the service brake of T_NVCONTACT only at standstill, by
   --  a new message of the RBC whose contact applied it or of the
   --  supervising session since the expiry, or by entering a mode whose
   --  cell of the row "Check safe radio connection" is R (3.14.1.7,
   --  3.16.3.4.5 a))
   --  @req 3.14.1.11.1, 3.14.1.11.2, 4.12.1.2, 3.14.1.7, 3.16.3.4.5 a)
   function Brakes_Released (Before      : Brake_Reasons_T;
                             Mode_Before : Mode_T) return Boolean
     with Ghost,
          Global => (State, EVC_Sessions.Contact, EVC_Odometry.State);

private

   use Interfaces;

   --  State

   type TIU_Signals_T is array (TIU_Signal_T) of Boolean;
   type Counts_T is array (Port_T) of Natural;

   Failed_Flag          : Boolean := False
     with Part_Of => State;
   --  a safety critical fault memorised in SL, NL or PS (Enter_Failure)
   Fault_Held           : Boolean := False
     with Part_Of => State;
   --  the mode and the commands sent until the last failure
   --  (Failure_Recorded)
   Failed_From          : Mode_T := M_NP
     with Ghost, Part_Of => State;
   Failed_Commands      : EVC_Bytes.Byte := 0
     with Ghost, Part_Of => State;
   --  the room for the failure's own records empty then
   --  (EVC_Outbox.Room_Empty, read by Failure_Recorded)
   Failed_Room_Free     : Boolean := True
     with Ghost, Part_Of => State;
   --  4.11.1.1: data kept over No Power wait for the cold movement
   --  detection (Power_Up)
   Kept_Pending         : Boolean := False
     with Part_Of => State;
   --  4.11.1.1: of the data kept, what "no cold movement" may make valid
   --  again: the position, the level, the RBC contact that were valid
   --  when kept; Moved, the image read as a cold movement (4.11.1.3: an
   --  image with a mark, System Failure's, Isolation's or a memorised
   --  fault's, or at a
   --  reset with the power on, the detection cannot confirm that the
   --  train stayed where it was kept)
   type Kept_Valid_T is record
      Position : Boolean := False;
      Level    : Boolean := False;
      Contact  : Boolean := False;
      Moved    : Boolean := False;
   end record;
   Kept_Valid           : Kept_Valid_T
     with Part_Of => State;

   --  completed here so that the step reading it (Modes.Revalidate_Kept,
   --  whose postcondition names Kept_Valid.Moved) and the callers of
   --  Power_Up see what it holds
   function Kept_Read_As_Moved return Boolean is
     (Kept_Valid.Moved and then not Kept_Valid.Position
      and then not Kept_Valid.Level and then not Kept_Valid.Contact);
   --  the language the driver selected (Language)
   Driver_Language      : EVC_Retained.Language_T :=
     EVC_Retained.No_Language
     with Part_Of => State;
   Current_Mode         : Mode_T := M_NP
     with Part_Of => State;
   --  (the level and its status are EVC_Levels')
   Cycle_Count          : Cycle_T := 0
     with Part_Of => State;
   Clock_Ms             : Time_Ms_T := 0
     with Part_Of => State;
   --  The UTC time at the on-board time 0 (Set_UTC), seconds since
   --  2000-01-01 00:00:00
   UTC_Known            : Boolean := False
     with Part_Of => State;
   UTC_Seconds          : Unsigned_32 := 0
     with Part_Of => State;
   --  The mode last reported to the juridical recording
   Reported_Mode        : Mode_T := M_NP
     with Part_Of => State;
   --  The time, operated version, level and mode of the last general
   --  message (Record_General), the messages of the start-up written
   General_Ms           : Time_Ms_T := 0
     with Part_Of => State;
   General_Version      : Natural := 0
     with Part_Of => State;
   General_Level        : Level_T := L0
     with Part_Of => State;
   General_Mode         : Mode_T := M_NP
     with Part_Of => State;
   Started_Up           : Boolean := False
     with Part_Of => State;

   --  Inputs latched by Handle_Input since the last cycle
   Latched_Odometer  : Odometer_Sample_T := Standstill_Sample
     with Part_Of => State;
   --  a sample arrived since the last cycle
   Latched_Odometer_Fresh : Boolean := False
     with Part_Of => State;
   Latched_TIU       : TIU_Signals_T := (others => False)
     with Part_Of => State;
   --  the last TIU input "train integrity" since the last cycle, its
   --  value plus one (0: none), for EVC_Sessions (3.6.5.2)
   Latched_Integrity : EVC_Bytes.Byte := 0
     with Part_Of => State;
   --  the last TIU input "safe consist length" since the last cycle
   --  (3.18.3.2 b), its lengths when available, for EVC_Train_Data
   Latched_SCL       : EVC_Train_Data.Consist_T := (others => 0)
     with Part_Of => State;
   Latched_SCL_Fresh : Boolean := False
     with Part_Of => State;
   --  (the driver's requests are EVC_Driver_Requests')

   --  Telegrams and radio messages latched since the last cycle, as
   --  they arrived: at most the telegrams of one balise group (8,
   --  N_TOTAL of 7.5.1.82) and RTM_Latch_Size messages (an engineering
   --  constant); more are dropped and counted (Overflowed)
   BTM_Latch_Size : constant := 8;
   RTM_Latch_Size : constant := 4;

   type BTM_Slot_T is record
      Length : Natural range 0 .. BTM_Max_Length := 0;
      Data   : EVC_Bytes.Byte_Array (1 .. BTM_Max_Length) := (others => 0);
   end record;
   type BTM_Slots_T is array (1 .. BTM_Latch_Size) of BTM_Slot_T;

   --  a message with its session (1 for a message without a tag,
   --  EVC_Ports); Failed: it failed the Euroradio check (the event 9)
   type RTM_Slot_T is record
      Session : RTM_Session_T := 1;
      Failed  : Boolean := False;
      Length  : Natural range 0 .. RTM_Max_Length := 0;
      Data    : EVC_Bytes.Byte_Array (1 .. RTM_Max_Length) := (others => 0);
   end record;
   type RTM_Slots_T is array (1 .. RTM_Latch_Size) of RTM_Slot_T;

   --  the connection events of the RTM port latched since the last
   --  cycle (as many as messages)
   type Event_Slot_T is record
      Session : RTM_Session_T := 1;
      Event   : RTM_Event_T := Connection_Set_Up;
      --  the RBC identity reported with a connection set up
      RBC     : EVC_Radio.RBC_Id_T;
   end record;
   type Event_Slots_T is array (1 .. RTM_Latch_Size) of Event_Slot_T;

   Latched_BTM       : BTM_Slots_T
     with Part_Of => State;
   Latched_BTM_Count : Natural range 0 .. BTM_Latch_Size := 0
     with Part_Of => State;
   --  3.15.7: the BTM alarm of the port (EVC_Ports: it holds from the
   --  input 1 to the input 0), the distance travelled since it was
   --  raised (3.6.7.1 d) and the safety reaction of the cycle
   --  (EVC_BTM_Alarm)
   Latched_BTM_Alarm : Boolean := False
     with Part_Of => State;
   BTM_Alarm_Run     : EVC_Odometry.Virtual_T
     with Part_Of => State;
   Latched_RTM       : RTM_Slots_T
     with Part_Of => State;
   Latched_RTM_Count : Natural range 0 .. RTM_Latch_Size := 0
     with Part_Of => State;
   Latched_Events      : Event_Slots_T
     with Part_Of => State;
   Latched_Event_Count : Natural range 0 .. RTM_Latch_Size := 0
     with Part_Of => State;

   --  The inputs of the current cycle (Read_Ports)
   Odometer_Now  : Odometer_Sample_T := Standstill_Sample
     with Part_Of => State;
   Odometer_Fresh : Boolean := False
     with Part_Of => State;
   --  a geographical position was sent to the DMI in the last cycle
   Geo_Sent      : Boolean := False
     with Part_Of => State;
   TIU_Now       : TIU_Signals_T := (others => False)
     with Part_Of => State;

   --  What the position step knows of the movement (Update_Position):
   --  the train stands still, its speed is not above the limit for
   --  triggering the override function
   Standstill     : Boolean := True
     with Part_Of => State;
   Below_Override : Boolean := True
     with Part_Of => State;

   Accepted_Count : Counts_T := (others => 0)
     with Part_Of => State;
   Rejected_Count : Counts_T := (others => 0)
     with Part_Of => State;
   Overflow_Count : Counts_T := (others => 0)
     with Part_Of => State;

   --  Speed and distance monitoring

   --  The value bytes of the TIU inputs (the direction controller, the
   --  brake pressure) and which signals were ever received, latched and
   --  of the cycle; the driver's acknowledgement of a brake release
   type TIU_Values_T is array (TIU_Signal_T) of EVC_Bytes.Byte;
   Latched_TIU_Value : TIU_Values_T := (others => 0)
     with Part_Of => State;
   Latched_TIU_Known : TIU_Signals_T := (others => False)
     with Part_Of => State;
   Latched_Brake_Ack : Boolean := False
     with Part_Of => State;
   TIU_Value_Now     : TIU_Values_T := (others => 0)
     with Part_Of => State;
   TIU_Known_Now     : TIU_Signals_T := (others => False)
     with Part_Of => State;
   Brake_Ack_Now     : Boolean := False
     with Part_Of => State;

   --  The snapshot the speed and distance monitoring and the procedures
   --  read: the snapshot of the tests (Set_Snapshot_For_Test), once set,
   --  in every cycle until Initialise, else the one of the stored
   --  information (EVC_Stored_Information, 3.13.2), taken by Take_Snapshot
   --  once a cycle, after the stored information is evaluated (one copy a
   --  cycle, not one per reader). It is package state and goes by
   --  reference to its readers: a function returning it would build a
   --  copy of over 11 KB on the stack of every caller.
   Snapshot          : EVC_Supervision_Input.Snapshot_T
     with Part_Of => State;
   Test_Snapshot_Set : Boolean := False
     with Part_Of => State;

   --  EVC_SDM's work area and state, its result; the brake commands
   SDM_Work     : EVC_SDM.Work_T
     with Part_Of => State;
   SDM_State    : EVC_SDM.State_T
     with Part_Of => State;
   SDM_Result   : EVC_SDM.Result_T
     with Part_Of => State;
   Brake_State  : EVC_Brake_Commands.State_T
     with Part_Of => State;
   Brake_Output : EVC_Brake_Commands.Commands_T
     with Part_Of => State;

   --  How the service brake command of a source other than the speed and
   --  distance monitoring was triggered (3.13.10.2.2, 3.13.10.2.3), from
   --  the cycle it is first specified to the cycle it no longer is: as the
   --  service brake, or as the emergency brake instead when the use of
   --  the service brake command was not allowed then (SB_Not_Allowed);
   --  the monitoring's own is EVC_SDM's (EB_For_SB, 3.13.10.2.4)
   type SB_Given_T is (Not_Specified, As_Service, As_Emergency);
   type SB_Procedures_T is
     array (EVC_Procedures.Procedure_SB_T) of SB_Given_T;
   type SB_Texts_T is array (EVC_Text_Messages.Slot_T) of SB_Given_T;
   type SB_Sources_T is record
      --  5.10.4.2 the level (EVC_Levels.Ack_Brake), 3.16.3.4.2 b) the
      --  safe radio connection (EVC_Sessions.Service_Brake)
      Level, Contact : SB_Given_T := Not_Specified;
      --  each source of the procedures (EVC_Procedures.Brake_Demand)
      Procedures : SB_Procedures_T := (others => Not_Specified);
      --  3.12.3.4.7 each text message, by its slot
      --  (EVC_Text_Messages.Service_Brakes)
      Texts : SB_Texts_T := (others => Not_Specified);
   end record;
   SB_Given     : SB_Sources_T
     with Part_Of => State;

   --  What the monitoring of the cycle saw for the release of a brake, for
   --  Tick's Post: the standstill of its snapshot, the national value
   --  Q_NVEMRRLS, nothing supervised (EVC_SDM.Unsupervised)
   type Monitored_T is record
      Standstill   : Boolean := False;
      EMRRLS       : Boolean := False;
      Unsupervised : Boolean := False;
   end record
     with Ghost;
   Monitored    : Monitored_T
     with Ghost, Part_Of => State;
   --  MSG_SPEED_STATE of the cycle
   Speed_State  : Speed_State_T
     with Part_Of => State;

   --  What was sent last: the brake and TTI of MSG_STATUS, the TIU
   --  output, the monitoring / status / MRDT and the overruns recorded
   --  on the JRU; before the first cycle the TIU commands are those of No
   --  Power, the emergency brake (4.4.4.1.2), so that the first cycle
   --  that does not command it is a change of its state (SUBSET-027
   --  4.3.1.1)
   Status_Brake_Sent    : EVC_Bytes.Byte := Brake_None
     with Part_Of => State;
   Status_TTI_Sent      : Unsigned_16 := TTI_None
     with Part_Of => State;
   --  @req 4.4.4.1.2
   TIU_Sent             : EVC_Bytes.Byte := TIU_EBC
     with Part_Of => State;
   TIU_Reasons_Sent     : TIU_Reasons_T := 0
     with Part_Of => State;
   --  the remote shunting information last sent (EVC_Ports.TIU_RS_Tag)
   TIU_RS_Sent          : EVC_Bytes.Byte := 0
     with Part_Of => State;
   No_Supervision       : constant Unsigned_32 := 16#FFFF_FFFF#;
   Supervision_Reported : Unsigned_32 := No_Supervision
     with Part_Of => State;

   --  The speed and distance monitoring information as displayed to the
   --  driver (MSG_SPEED_STATE, the TTI of MSG_STATUS) at the resolution of
   --  record 20 of SUBSET-027 4.2.4.20 (1 km/h, 1 m): the target only
   --  where the DMI shows it, the release speed only while shown
   type SDM_Shown_T is record
      V_Perm, V_SBI, V_Target, V_Release, TTI : Unsigned_16 := 0;
      D_Target : Unsigned_32 := 0;
   end record;
   No_SDM_Shown : constant SDM_Shown_T :=
     (V_Perm | V_SBI | V_Target | V_Release | TTI => 16#FFFF#,
      D_Target => 16#FFFF_FFFF#);
   SDM_Shown_Reported : SDM_Shown_T := No_SDM_Shown
     with Part_Of => State;
   Overrun_Reported     : EVC_Bytes.Byte := 0
     with Part_Of => State;
   --  the indication "Entering FS" (4.4.9.1.4) or "Entering OS"
   --  (4.4.12.1.7) shown: its catalogue entry, 0 none
   Entering_Shown       : EVC_Bytes.Byte := 0
     with Part_Of => State;
   --  3.14.2.6, 3.14.3.4, 4.4.7.1.5.4: "Runaway movement" shown (the DMI's
   --  catalogue entry 9) while a protection commands the brake
   Runaway_Shown        : Boolean := False
     with Part_Of => State;
   --  3.6.8.5, 3.6.8.6.2: "Odometer impaired" shown (the DMI's catalogue
   --  entry 36) while the odometer performance is impaired
   Odometer_Shown       : Boolean := False
     with Part_Of => State;
   --  3.12.2.4: "Route unsuitable" shown, per Q_SUITABILITY (the DMI's
   --  catalogue entries 30 loading gauge, 32 axle load, 31 traction)
   type Unsuitable_Shown_T is array (0 .. 2) of Boolean;
   Unsuitable_Shown     : Unsuitable_Shown_T := (others => False)
     with Part_Of => State;

   --  The procedures

   --  The context of the procedures in the cycle (Run_Procedures)
   Proc_Ctx : EVC_Procedures.Context_T
     with Part_Of => State;
   --  the acknowledgement of a brake release of the cycle went to the
   --  protections of 3.14.1.5 (EVC_Brake_Commands asked for it)
   Ack_For_Protection : Boolean := False
     with Part_Of => State;
   --  the reversing indication sent last (MSG_STATUS)
   Status_Rev_Sent : Boolean := False
     with Part_Of => State;
   --  the driver's "slippery rail" sent last (MSG_STATUS, 3.18.4.6.2.3)
   Status_Slip_Sent : Boolean := False
     with Part_Of => State;
   --  the "BTM alarm reaction inhibition" sent last (MSG_STATUS, 5.22.4.1)
   Status_BMM_Sent : Boolean := False
     with Part_Of => State;
   --  the Supervised Manoeuvre authorised direction sent last (MSG_STATUS,
   --  4.4.21.1.9)
   Status_SM_Sent : EVC_Bytes.Byte := 0
     with Part_Of => State;
   --  the tunnel stopping area sent last (MSG_STATUS, 5.18.8)
   Status_Tunnel_Sent : EVC_Track_Conditions.Tunnel_T
     with Part_Of => State;
   --  the radio byte sent last (3.5.7.1)
   Status_Radio_Sent : EVC_Bytes.Byte := 0
     with Part_Of => State;
   --  5.20: an item of the information for an external function was
   --  sent in the last cycle (the TIU track condition output)
   TC_Sent : Boolean := False
     with Part_Of => State;
   --  the stored RBC contact sent last to the DMI (MSG_RBC_CONTACT;
   --  none before the first contact is stored)
   Contact_Sent : EVC_Radio.RBC_Contact_T := EVC_Radio.No_Contact
     with Part_Of => State;
   --  the X of the operated system version sent last to the DMI
   --  (MSG_SYSTEM_VERSION; 16#FF# none since the start)
   Version_Sent : EVC_Bytes.Byte := 16#FF#
     with Part_Of => State;
   --  the pre-configured train types were sent to the DMI
   --  (MSG_TRAIN_TYPES, once after the start)
   Types_Sent : Boolean := False
     with Part_Of => State;
   --  the stored values frame sent last to the DMI (MSG_STORED_VALUES;
   --  none sent since the start while not Stored_Sent)
   Stored_Sent : Boolean := False
     with Part_Of => State;
   Values_Sent : EVC_DMI_Port.Stored_Values_Frame_T := (others => 0)
     with Part_Of => State;
   --  the language sent last to the DMI (MSG_LANGUAGE, the code of
   --  Driver_Language; -1 none sent since the start or the DMI's hello)
   Language_Sent : Integer range -1 .. 16#FFFF# := -1
     with Part_Of => State;
   --  the DMI said hello (MSG_DMI_HELLO) since the last cycle: the
   --  track conditions (MSG_TRACK_COND) and the VBC list (MSG_VBC_LIST),
   --  sent at a change only, are due again in this cycle
   DMI_Restarted : Boolean := False
     with Part_Of => State;
   --  5.17: the train configuration of the train interface seen last
   --  (EVC_Ports, TIU input 13), whether one was seen since power-up
   Config_Last : EVC_Bytes.Byte := 0
     with Part_Of => State;
   Config_Seen : Boolean := False
     with Part_Of => State;
   --  The loop messages latched since the last cycle (EVC_Ports, LTM), as
   --  they arrived, at most LTM_Latch_Size (an engineering constant: a
   --  loop repeats its message); more are dropped and counted
   --  (Overflowed)
   LTM_Latch_Size : constant := 4;
   type LTM_Slot_T is record
      Length : Natural range 0 .. LTM_Max_Length := 0;
      Data   : EVC_Bytes.Byte_Array (1 .. LTM_Max_Length) := (others => 0);
   end record;
   type LTM_Slots_T is array (1 .. LTM_Latch_Size) of LTM_Slot_T;
   Latched_LTM       : LTM_Slots_T
     with Part_Of => State;
   Latched_LTM_Count : Natural range 0 .. LTM_Latch_Size := 0
     with Part_Of => State;
   --  The key last told to the loop reader (EVC_Ports, LTM out), or
   --  LTM_Key_Unsent, neither a key nor LTM_No_Key, before the first
   --  cycle after the start of the on-board
   LTM_Key_Unsent : constant := 254;
   LTM_Key_Sent   : EVC_Bytes.Byte := LTM_Key_Unsent
     with Part_Of => State;
   --  3.8.5.1.5: the order of reception of the telegrams and radio
   --  messages latched since the last cycle (Handle_Input), and each
   --  one's number in it
   subtype Latched_Order_T is
     Natural range 0 .. BTM_Latch_Size + RTM_Latch_Size;
   type BTM_Orders_T is array (1 .. BTM_Latch_Size) of Latched_Order_T;
   type RTM_Orders_T is array (1 .. RTM_Latch_Size) of Latched_Order_T;
   Latched_Order     : Latched_Order_T := 0
     with Part_Of => State;
   Latched_BTM_Order : BTM_Orders_T := (others => 0)
     with Part_Of => State;
   Latched_RTM_Order : RTM_Orders_T := (others => 0)
     with Part_Of => State;

   --  Queries

   --  Declared beside their use before the split

   No_Data : constant EVC_Bytes.Byte_Array (1 .. 0) := (others => 0);

   JRU_Mode_Change : constant := 1;

   --  3. Evaluate the stored information (EVC_Stored_Information): the
   --  information of the groups taken into account, its replacement and
   --  deletion, the timers of the MA, the snapshot for the supervision;
   --  its records go to the JRU, the indications of the track conditions
   --  (MSG_TRACK_COND, when they change) and the planning (MSG_PLANNING,
   --  while an MA is supervised) to the DMI. The data status changes of
   --  4.10 on a mode transition are made on entering the mode (7a).
   JRU_Stored : constant := EVC_Stored_Information.JRU_Event;

   --  JRU events (EVC_Ports): 40 the levels, 41 the mission
   --  (Put_Mission_Event), 23 the procedures, 24 the text messages
   JRU_Levels  : constant := EVC_Ports.JRU_Levels;

   --  The second TIU output, the information for an external function
   --  (5.20, EVC_Ports): header, then per item kind, id, the distances to
   --  its start and its end, its value
   subtype TIU_TC_Frame_T is EVC_Bytes.Byte_Array (1 .. TIU_Out_Max_Length);

   --  The parent's own subprograms the children call

   --  The direction controller of the active desk in the cycle (TIU
   --  input 6, EVC_Ports: 0 neutral, 1 forward, 2 reverse), unknown until
   --  its first input; one reading for the supervision (roll away and
   --  reverse movement protection, 3.14.2, 3.14.3) and the procedures
   function Controller_Now return EVC_Brake_Commands.Controller_T
     with Global => (TIU_Value_Now, TIU_Known_Now);

   procedure Count (Counter : in out Natural);

   --  The demands on the train interface, one per bit of its command
   --  byte (EVC_Ports TIU_EBC, TIU_SBC, TIU_TCO), by the sources the
   --  clauses name. D is the procedures' demand (EVC_Procedures.
   --  Brake_Demand), Text_EB the texts' emergency brake (EVC_Text_
   --  Messages.Emergency_Brake), Text_SB the texts' service brake or the
   --  safe radio connection's (EVC_Text_Messages.Service_Brake,
   --  EVC_Sessions.Service_Brake), as EVC_Core.Outputs.Produce_Outputs
   --  reads them before the radio's outputs of the cycle.

   --  3.13.10.2.3: the use of the service brake command not allowed by
   --  the national value Q_NVSBTSMPERM (7.5.1.124), only in target speed
   --  monitoring: the speed and distance monitoring of the cycle in
   --  target speed monitoring on national values that say "No"
   --  @req 3.13.10.2.3
   function SB_Not_Allowed return Boolean is
     (SDM_Result.Active
      and then SDM_Result.Monitoring in EVC_SDM.TSM
      and then not Snapshot.National.Q_NVSBTSMPERM)
     with Global => (SDM_Result, Snapshot);

   --  A service brake command of the level, the procedures (D), a text
   --  message or the safe radio connection is specified and was triggered
   --  as K (SB_Given), each source by its own command
   function Specified_As (D : EVC_Procedures.Brake_Demand_T;
                          K : SB_Given_T) return Boolean is
     ((EVC_Levels.Ack_Brake and then SB_Given.Level = K)
      or else (for some P in EVC_Procedures.Procedure_SB_T =>
                 D.SB (P) and then SB_Given.Procedures (P) = K)
      or else (for some I in EVC_Text_Messages.Slot_T =>
                 EVC_Text_Messages.Service_Brakes (I)
                 and then SB_Given.Texts (I) = K)
      or else (EVC_Sessions.Service_Brake and then SB_Given.Contact = K))
     with Global => (EVC_Levels.State, EVC_Text_Messages.State,
                     EVC_Sessions.Contact, SB_Given);

   --  A service brake command is specified by one of its sources
   function SB_Specified (D       : EVC_Procedures.Brake_Demand_T;
                          Text_SB : Boolean) return Boolean is
     --  3.13.10.2, 3.13.10.3, 3.13.10.4: the speed and distance
     --  monitoring (EVC_SDM, the SBI of Tables 5, 10, 11, as given by
     --  EVC_Brake_Commands)
     (Brake_Output.SB
      --  5.10.4.2: the level transition not acknowledged in time
      or else EVC_Levels.Ack_Brake
      --  3.16.2.4.4, 3.16.2.5.1 the balise group message consistency,
      --  3.14.1.7.3 a trackside mode change not acknowledged, 5.17.2.2 S2
      --  and S4 the Train Data changed, 4.4.14.1.3 the PT reverse
      --  distance, 4.4.21.1.12 the safe consist length lost
      or else EVC_Procedures.Any_SB (D)
      --  3.12.3.4.7 a text not acknowledged, 3.16.3.4.2 b) the safe
      --  radio connection
      or else Text_SB)
     with Ghost, Global => (Brake_Output, EVC_Levels.State);

   --  The emergency brake; none in IS, isolated from the brakes
   --  (4.4.3.1.1)
   function EB_Demanded (D       : EVC_Procedures.Brake_Demand_T;
                         Text_SB : Boolean;
                         Text_EB : Boolean) return Boolean is
     (Current_Mode /= M_IS
      --  4.4.5.1.2: in SF, permanently
      and then (Current_Mode = M_SF
                --  3.13.10.2 to 3.13.10.4 the EBI (4.4.18.1.6 the SBI in
                --  RV), 3.14.1.2 a failed service brake, 3.14.1.5 the
                --  protections and the movements while the driver
                --  enters data (EVC_Brake_Commands)
                or else Brake_Output.EB
                --  4.4.13.1.2 the trip (3.16.3.4.2 a) among its
                --  conditions), 4.4.18.1.3 b) and 4.4.18.1.4 the RV
                --  distance
                or else D.EB
                --  3.12.3.4.7: a text not acknowledged
                or else Text_EB
                --  3.13.10.2.3: no on-board interface with the service
                --  brake, the emergency brake instead of every service
                --  brake command specified
                or else (not EVC_Config.Service_Brake_Interface
                         and then SB_Specified (D, Text_SB))
                --  3.13.10.2.3: the use of the service brake command not
                --  allowed by the national value when it was specified,
                --  applied until its revocation condition (3.13.10.2.2)
                or else Specified_As (D, As_Emergency)))
     with Ghost,
          Global => (Current_Mode, Brake_Output, EVC_Levels.State,
                     EVC_Text_Messages.State, EVC_Sessions.Contact,
                     EVC_Config.State, SB_Given);

   --  The service brake: one specified, on a train with its interface
   --  (3.13.10.2.3), triggered as the service brake; none in IS
   --  (4.4.3.1.1)
   function SB_Demanded (D : EVC_Procedures.Brake_Demand_T) return Boolean
   is
     (Current_Mode /= M_IS
      and then EVC_Config.Service_Brake_Interface
      and then (Brake_Output.SB or else Specified_As (D, As_Service)))
     with Ghost,
          Global => (Current_Mode, Brake_Output, EVC_Levels.State,
                     EVC_Text_Messages.State, EVC_Sessions.Contact,
                     EVC_Config.State, SB_Given);

   --  The traction cut-off: the speed and distance monitoring's (3.13.10,
   --  Table 5); none in IS (4.4.3.1.1)
   function TCO_Demanded return Boolean is
     (Current_Mode /= M_IS and then Brake_Output.TCO)
     with Ghost, Global => (Current_Mode, Brake_Output);

   --  3.14.1.5: a protection's brake (roll away, unauthorised direction,
   --  standstill supervision, a movement while the driver modifies the
   --  Train Data or enters the SR limits) released from Before to After
   --  only at standstill and with the driver's acknowledgement
   function Protections_Released
     (Before, After     : EVC_Brake_Commands.State_T;
      Standstill, Ack   : Boolean) return Boolean is
     (if (Before.Roll_Away.Braking and then not After.Roll_Away.Braking)
         or else (Before.Direction.Braking
                  and then not After.Direction.Braking)
         or else (Before.Standstill.Braking
                  and then not After.Standstill.Braking)
         or else (Before.Data_Entry and then not After.Data_Entry)
         or else (Before.SR_Entry and then not After.SR_Entry)
      then Standstill and then Ack)
     with Ghost, Global => null;

   --  The brake command reasons of the table of 4.12.1.2 whose state the
   --  cycle keeps: the speed and distance monitoring (SDM_State), the roll
   --  away, unauthorised direction and standstill protections, the train
   --  movement while the driver modifies the Train Data and while he
   --  enters the SR limits (Brake_State)
   type Brake_Reason_T is
     (R_Speed_Distance, R_Roll_Away, R_Direction, R_Standstill,
      R_Data_Entry, R_SR_Entry)
     with Ghost;

   --  4.12.1.2 Table-footnote [2]: whether the SM authorisation changed
   --  the train orientation, as the last mode change used it
   --  (EVC_Core.Modes.Revoke_Brake_Reasons; the mode changes at most
   --  once a cycle, Run_Mode_Machine)
   Entered_Turned : Boolean := False
     with Ghost, Part_Of => State;

   --  4.12.1.2 Table (SUBSET-026-4 pages 91, 92): the cells R of the row of
   --  reason R for the entered mode To, From the mode left (footnote [1]:
   --  R from PT), Turned the SM authorisation changing the train
   --  orientation (footnote [2]); TBR of the speed and distance monitoring
   --  is not R (re-evaluated, 4.12.1.2 c). Decision for the cells the
   --  table leaves grey (d, e): IS revokes the protections and the data
   --  entries (4.4.3.1.1: the on-board is isolated from the brakes), and
   --  the reason of the SR limits is revoked in every mode but SR
   function Revoked_In (R      : Brake_Reason_T;
                        From   : Mode_T;
                        To     : Mode_T;
                        Turned : Boolean) return Boolean is
     (case R is
        when R_Speed_Distance => To in M_NP | M_SB | M_TR,
        when R_Roll_Away =>
          To in M_NP | M_SB | M_TR | M_SN | M_IS
          or else (To = M_SM and then Turned),
        when R_Direction =>
          To in M_NP | M_SB | M_SH | M_UN | M_TR | M_SN | M_IS
          or else (From = M_PT and then To in M_FS | M_LS | M_SR | M_OS)
          or else (To = M_SM and then Turned),
        when R_Standstill =>
          To in M_NP | M_SH | M_SM | M_FS | M_LS | M_SR | M_OS | M_SL
              | M_UN | M_TR | M_SN | M_IS,
        when R_Data_Entry => To in M_NP | M_SB | M_SH | M_IS,
        when R_SR_Entry => To /= M_SR)
     with Ghost, Global => null;

   --  A protection from P to Q on entering a mode: stopped when Revoked,
   --  else unchanged
   function Protection_Entered
     (P, Q : EVC_Brake_Commands.Protection_T; Revoked : Boolean)
      return Boolean is
     (if Revoked then not Q.Braking else EVC_Brake_Commands."=" (Q, P))
     with Ghost, Global => null;

   --  4.12.1.2 a), b), c): on entering To from From the reasons revoked
   --  there (Revoked_In) stop, the others are kept (M), the speed and
   --  distance monitoring's commands are kept and re-evaluated (TBR) where
   --  not revoked; from Before, SDM_Before to After, SDM_After
   function Entered_By_Table (Before, After     : EVC_Brake_Commands.State_T;
                          SDM_Before, SDM_After : EVC_SDM.State_T;
                          From, To              : Mode_T;
                          Turned                : Boolean) return Boolean is
     (Protection_Entered (Before.Roll_Away, After.Roll_Away,
                          Revoked_In (R_Roll_Away, From, To, Turned))
      and then Protection_Entered
                 (Before.Direction, After.Direction,
                  Revoked_In (R_Direction, From, To, Turned))
      and then Protection_Entered
                 (Before.Standstill, After.Standstill,
                  Revoked_In (R_Standstill, From, To, Turned))
      and then (if Revoked_In (R_Data_Entry, From, To, Turned)
                then not After.Data_Entry
                else After.Data_Entry = Before.Data_Entry)
      and then (if Revoked_In (R_SR_Entry, From, To, Turned)
                then not After.SR_Entry
                else After.SR_Entry = Before.SR_Entry)
      and then After.SB_Ms = Before.SB_Ms
      and then After.SB_Failed = Before.SB_Failed
      and then (if Revoked_In (R_Speed_Distance, From, To, Turned)
                then not SDM_After.EB and then not SDM_After.SB
                     and then not SDM_After.TCO
                     and then not SDM_After.EB_For_SB
                else SDM_After.EB = SDM_Before.EB
                     and then SDM_After.SB = SDM_Before.SB
                     and then SDM_After.TCO = SDM_Before.TCO
                     and then SDM_After.EB_For_SB = SDM_Before.EB_For_SB
                     and then SDM_After.Reevaluate))
     with Ghost, Global => null;
   --  its definition hidden but where a proof needs it (Unhide_Info in
   --  Revoke_Brake_Reasons and Tick): a check naming it is one VC
   pragma Annotate (GNATprove, Hide_Info, "Expression_Function_Body",
                    Entered_By_Table);

   --  Entered_By_Table as one premise: its definition is its Post, so a
   --  contract that names it is one check, not one per reason
   function Mode_Revoked (Before, After         : EVC_Brake_Commands.State_T;
                          SDM_Before, SDM_After : EVC_SDM.State_T;
                          From, To              : Mode_T;
                          Turned                : Boolean) return Boolean
     with Ghost, Global => null,
          Post => Mode_Revoked'Result
                  = Entered_By_Table (Before, After, SDM_Before, SDM_After,
                                      From, To, Turned);

   --  A brake of reason R stopped from Before to After within the cycle:
   --  at standstill with the acknowledgement (3.14.1.5), or by entering a
   --  mode To other than From whose cell is R, Turned the SM
   --  authorisation's orientation of the change (footnote [2])
   function Stopped_By_Rules (Before, After, Standstill_Ack : Boolean;
                              R                             : Brake_Reason_T;
                              From, To                      : Mode_T;
                              Turned                        : Boolean)
                              return Boolean is
     (if Before and then not After
      then Standstill_Ack
           or else (To /= From and then Revoked_In (R, From, To, Turned)))
     with Ghost, Global => null;

end EVC_Core;
