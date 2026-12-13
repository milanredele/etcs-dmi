--  ETCS on-board (EVC)
--  Core of the ETCS on-board, implementation.

pragma Unevaluated_Use_Of_Old (Allow);

with Interfaces;   use Interfaces;

with EVC_Core.Records; use EVC_Core.Records;
with EVC_Core.Inputs; use EVC_Core.Inputs;
with EVC_Core.Stored; use EVC_Core.Stored;
with EVC_Core.Monitoring; use EVC_Core.Monitoring;
with EVC_Core.Modes; use EVC_Core.Modes;
with EVC_Core.Outputs; use EVC_Core.Outputs;

with ETCS_Variables;

package body EVC_Core
  with SPARK_Mode => On,
       Refined_State => (State => (Failed_Flag, Fault_Held,
                                   Failed_From, Failed_Commands,
                                   Failed_Room_Free, Kept_Pending,
                                   Kept_Valid,
                                   Driver_Language, Current_Mode,
                                   Cycle_Count,
                                   Clock_Ms, UTC_Known, UTC_Seconds,
                                   Reported_Mode,
                                   General_Ms, General_Version,
                                   General_Level, General_Mode, Started_Up,
                                   Latched_Odometer,
                                   Latched_Odometer_Fresh,
                                   Latched_TIU, Latched_Integrity,
                                   Latched_SCL, Latched_SCL_Fresh,
                                   Latched_BTM,
                                   Latched_BTM_Count,
                                   Latched_BTM_Alarm, BTM_Alarm_Run,
                                   Latched_RTM,
                                   Latched_RTM_Count,
                                   Latched_Events,
                                   Latched_Event_Count,
                                   Odometer_Now,
                                   Odometer_Fresh,
                                   Geo_Sent,
                                   TIU_Now,
                                   Standstill,
                                   Below_Override,
                                   Accepted_Count,
                                   Rejected_Count,
                                   Overflow_Count,
                                   --  the speed and distance monitoring
                                   Latched_TIU_Value,
                                   Latched_TIU_Known,
                                   Latched_Brake_Ack,
                                   TIU_Value_Now,
                                   TIU_Known_Now,
                                   Brake_Ack_Now,
                                  Entered_Turned,
                                   Snapshot,
                                   Test_Snapshot_Set,
                                   SDM_Work,
                                   SDM_State,
                                   SDM_Result,
                                   Brake_State,
                                   Brake_Output,
                                   SB_Given,
                                   Monitored,
                                   Speed_State,
                                   Status_Brake_Sent,
                                   Status_TTI_Sent,
                                   TIU_Sent,
                                   TIU_Reasons_Sent,
                                   TIU_RS_Sent,
                                   Supervision_Reported,
                                   SDM_Shown_Reported,
                                   Overrun_Reported,
                                   Entering_Shown,
                                   Runaway_Shown,
                                   Odometer_Shown,
                                   Unsuitable_Shown,
                                 --  the procedures
                                   Proc_Ctx,
                                   Ack_For_Protection,
                                   Status_Rev_Sent, Status_Slip_Sent,
                                   Status_BMM_Sent, Status_SM_Sent,
                                   Status_Tunnel_Sent,
                                   Status_Radio_Sent,
                                   TC_Sent, Contact_Sent, Version_Sent,
                                   Types_Sent,
                                   Stored_Sent, Values_Sent, DMI_Restarted,
                                   Language_Sent,
                                   Config_Last, Config_Seen,
                                   Latched_LTM, Latched_LTM_Count,
                                   LTM_Key_Sent, Latched_Order,
                                   Latched_BTM_Order, Latched_RTM_Order))
is

   use type EVC_Bytes.Byte_Array;

   function Controller_Now return EVC_Brake_Commands.Controller_T is
     (if not TIU_Known_Now (Direction_Controller)
      then EVC_Brake_Commands.Unknown
      else (case TIU_Value_Now (Direction_Controller) is
               when 1      => EVC_Brake_Commands.Forwards,
               when 2      => EVC_Brake_Commands.Backwards,
               when others => EVC_Brake_Commands.Neutral));

   function Mode return Mode_T is (Current_Mode);

   function Level_Status return Level_Status_T is (EVC_Levels.Status);

   function Level return Level_T is (EVC_Levels.Level);

   function Failed return Boolean is (Failed_Flag);

   function Language return EVC_Retained.Language_T is (Driver_Language);

   function Commands_Sent return EVC_Bytes.Byte is (TIU_Sent)
     with Refined_Global => TIU_Sent;

   function Failure_Recorded return Boolean
     with Refined_Global => (Current_Mode, Failed_From, Failed_Commands,
                             Failed_Room_Free, EVC_Outbox.Queue),
          Refined_Post =>
            Failure_Recorded'Result
            = (EVC_Outbox.JRU_Records_Kept
               and then EVC_Outbox.Image_In_Queue
               and then EVC_Outbox.JRU_Kept = 0
               and then
               (if Current_Mode not in M_IS | M_SL | M_NL | M_PS
                  and then Failed_Room_Free
                then Failure_Logged (Transition_Exists (Failed_From, M_SF),
                                     Failed_Commands)))
   is
   begin
      return EVC_Outbox.JRU_Records_Kept
        and then EVC_Outbox.Image_In_Queue
        and then EVC_Outbox.JRU_Kept = 0
        and then
        (if Current_Mode not in M_IS | M_SL | M_NL | M_PS
           and then Failed_Room_Free
         then Failure_Logged (Transition_Exists (Failed_From, M_SF),
                              Failed_Commands));
   end Failure_Recorded;

   function Failure_Kept (B : EVC_Bytes.Byte_Array) return Boolean is
   begin
      return EVC_Outbox.Kept_From (B)
        and then EVC_Outbox.Image_In_Queue
        and then EVC_Outbox.JRU_Kept = 0;
   end Failure_Kept;

   function Failure_Events (From   : Mode_T;
                            Before : EVC_Bytes.Byte) return Boolean
     with Refined_Global => (Current_Mode, EVC_Outbox.Queue)
   is
   begin
      return
        (if Current_Mode not in M_IS | M_SL | M_NL | M_PS
         then Failure_Logged (Transition_Exists (From, M_SF), Before));
   end Failure_Events;

   function Failure_Queued (B        : EVC_Bytes.Byte_Array;
                            From     : Mode_T;
                            Before   : EVC_Bytes.Byte;
                            Room_Was : Boolean) return Boolean
     with Refined_Global => (Current_Mode, EVC_Outbox.Queue)
   is
   begin
      return Failure_Kept (B)
        and then (if Room_Was then Failure_Events (From, Before));
   end Failure_Queued;

   function Room_Kept return Boolean
     with Refined_Global => (Failed_Flag, EVC_Outbox.Room)
   is
   begin
      return (if not Failed_Flag then EVC_Outbox.Room_Empty);
   end Room_Kept;

   function Room_Carried (Was : Boolean) return Boolean
     with Refined_Global => (Failed_Flag, EVC_Outbox.Room)
   is
   begin
      return (if Was then Room_Kept);
   end Room_Carried;

   function Failure_Braked (From : Mode_T) return Boolean
     with Refined_Global => (Current_Mode, EVC_Outbox.Command)
   is
   begin
      return (if From in M_IS | M_SL | M_NL | M_PS
              then not EVC_Outbox.TIU_Command_Held
              else EVC_Outbox.Holds_TIU_Command
                     (TIU_Output (TIU_EBC, TIU_Reason_Failure)))
        and then (if Transition_Exists (From, M_SF)
                  then Current_Mode = M_SF else Current_Mode = From);
   end Failure_Braked;

   function Fault_Memorised return Boolean is (Fault_Held);

   function Cycle return Cycle_T is (Cycle_Count);

   function Time_Ms return Time_Ms_T is (Clock_Ms);

   function Local_Time return Unsigned_64 is
     (Local_Seconds (Unsigned_64 (Clock_Ms)));

   function Isolation_Requested return Boolean is
     (EVC_Driver_Requests.Isolation_Latched);

   function Accepted (Port : Port_T) return Natural is
     (Accepted_Count (Port));

   function Rejected (Port : Port_T) return Natural is
     (Rejected_Count (Port));

   function Overflowed (Port : Port_T) return Natural is
     (Overflow_Count (Port));

   function Configured return Boolean is (EVC_Config.Loaded);

   function Configuration return EVC_Config.Config_T is
     (EVC_Config.Current);

   function Supervision return EVC_SDM.Result_T is (SDM_Result);

   function Brake_Commands return EVC_Brake_Commands.Commands_T is
     (Brake_Output);

   function TIU_Commands_Queued return Boolean is
     (((TIU_Sent and TIU_EBC) /= 0)
        = EB_Demanded (EVC_Procedures.Brake_Demand,
                       EVC_Text_Messages.Service_Brake
                       or else EVC_Sessions.Service_Brake,
                       EVC_Text_Messages.Emergency_Brake)
      and then ((TIU_Sent and TIU_TCO) /= 0) = TCO_Demanded
      and then ((TIU_Sent and TIU_SBC) /= 0)
                 = SB_Demanded (EVC_Procedures.Brake_Demand)
      --  every cycle, the zero command included
      and then EVC_Outbox.TIU_Command_Held
      and then EVC_Outbox.TIU_Command (1) = TIU_Sent)
     with Refined_Global => (TIU_Sent, Current_Mode, Brake_Output, SB_Given,
                             EVC_Outbox.Command, EVC_Levels.State,
                             EVC_Procedures.State, EVC_Text_Messages.State,
                             EVC_Sessions.Contact, EVC_Config.State);

   function Brake_Reasons return Brake_Reasons_T is
     ((Brakes     => Brake_State,
       SDM_EB     => SDM_State.EB,
       Reevaluate => SDM_State.Reevaluate,
       Contact    => EVC_Sessions.Contact_Brake))
     with Refined_Global => (Brake_State, SDM_State, EVC_Sessions.Contact);

   function Mode_Revoked (Before, After         : EVC_Brake_Commands.State_T;
                          SDM_Before, SDM_After : EVC_SDM.State_T;
                          From, To              : Mode_T;
                          Turned                : Boolean) return Boolean
   is
   begin
      return Entered_By_Table (Before, After, SDM_Before, SDM_After,
                               From, To, Turned);
   end Mode_Revoked;

   --  3.14.1.7, 3.16.3.4.5 a), 4.12.1.2 Table (the row "Check safe radio
   --  connection"): the service brake of T_NVCONTACT applied before the
   --  cycle (Before) and not at its end was released at the standstill
   --  of the cycle (EVC_Odometry.Standstill, the value
   --  EVC_Sessions.Evaluate supervised), by a new message (Take_Message,
   --  Evaluate) or by entering a mode of an R cell (Revoke_Contact_Brake)
   function Contact_Released (Before      : EVC_Sessions.Contact_Brake_T;
                              Mode_Before : Mode_T) return Boolean is
     (if Before.Applied and then not EVC_Sessions.Service_Brake
      then EVC_Odometry.Standstill
           or else EVC_Sessions.Contact_Brake.By_Message
           or else (Current_Mode /= Mode_Before
                    and then EVC_Sessions.Contact_Revoked_In (Current_Mode)))
     with Ghost,
          Global => (EVC_Sessions.Contact, EVC_Odometry.State, Current_Mode);

   --  The definition of Brakes_Released
   function Released_By_Rules (Before      : Brake_Reasons_T;
                               Mode_Before : Mode_T) return Boolean is
     (Stopped_By_Rules (Before.Brakes.Roll_Away.Braking,
                        Brake_State.Roll_Away.Braking,
                        Monitored.Standstill and then Brake_Ack_Now,
                        R_Roll_Away, Mode_Before, Current_Mode,
                        Entered_Turned)
      and then Stopped_By_Rules (Before.Brakes.Direction.Braking,
                                 Brake_State.Direction.Braking,
                                 Monitored.Standstill and then Brake_Ack_Now,
                                 R_Direction, Mode_Before, Current_Mode,
                                 Entered_Turned)
      and then Stopped_By_Rules (Before.Brakes.Standstill.Braking,
                                 Brake_State.Standstill.Braking,
                                 Monitored.Standstill and then Brake_Ack_Now,
                                 R_Standstill, Mode_Before, Current_Mode,
                                 Entered_Turned)
      and then Stopped_By_Rules (Before.Brakes.Data_Entry,
                                 Brake_State.Data_Entry,
                                 Monitored.Standstill and then Brake_Ack_Now,
                                 R_Data_Entry, Mode_Before, Current_Mode,
                                 Entered_Turned)
      and then Stopped_By_Rules (Before.Brakes.SR_Entry,
                                 Brake_State.SR_Entry,
                                 Monitored.Standstill and then Brake_Ack_Now,
                                 R_SR_Entry, Mode_Before, Current_Mode,
                                 Entered_Turned)
      and then
      (if Before.SDM_EB and then not SDM_State.EB
       then EVC_SDM.Revocable
              (Monitored.Standstill,
               Monitored.EMRRLS or else Before.Reevaluate, SDM_Result)
            or else (not SDM_Result.Active and then Monitored.Unsupervised)
            or else (Current_Mode /= Mode_Before
                     and then Revoked_In (R_Speed_Distance, Mode_Before,
                                          Current_Mode, True)))
      and then Contact_Released (Before.Contact, Mode_Before))
     with Ghost,
          Global => (Brake_State, SDM_State, SDM_Result, Monitored,
                     Brake_Ack_Now, Current_Mode, Entered_Turned,
                     EVC_Sessions.Contact, EVC_Odometry.State);

   --  Released_By_Rules as one premise: Tick's Post names it as one check
   function Brakes_Released (Before      : Brake_Reasons_T;
                             Mode_Before : Mode_T) return Boolean
     with Refined_Global => (Brake_State, SDM_State, SDM_Result, Monitored,
                             Brake_Ack_Now, Current_Mode, Entered_Turned,
                             EVC_Sessions.Contact, EVC_Odometry.State),
          Refined_Post   => Brakes_Released'Result
                            = Released_By_Rules (Before, Mode_Before)
   is
   begin
      return Released_By_Rules (Before, Mode_Before);
   end Brakes_Released;

   procedure Set_UTC (Seconds : Interfaces.Unsigned_32) is
   begin
      UTC_Known := True;
      UTC_Seconds := Seconds;
   end Set_UTC;

   procedure Set_Snapshot_For_Test (S : EVC_Supervision_Input.Snapshot_T) is
   begin
      Snapshot := S;
      Test_Snapshot_Set := True;
   end Set_Snapshot_For_Test;

   procedure Snapshot_For_Test (S     : out EVC_Supervision_Input.Snapshot_T;
                                Tests : out Boolean) is
   begin
      S := Snapshot;
      Tests := Test_Snapshot_Set;
   end Snapshot_For_Test;

   procedure Set_Mode_For_Test (Mode : Mode_T; Level : Level_T) is
   begin
      Current_Mode := Mode;
      EVC_Levels.Set_For_Test (Level);
      EVC_Train_Data.Set (EVC_Train_Data.Default,
                          EVC_Train_Data.Default_Categories);
      EVC_Mission.Set_For_Test
        (Mode,
         (Mode        => Mode,
          Level_Valid => True,
          Level       => Level,
          Standstill  => EVC_Odometry.Standstill,
          Desk_Open   => False,
          Non_Leading => False,
          Sense       => EVC_Position.Orientation,
          V_NVSTFF    => EVC_National_Values.Current.Values.V_NVSTFF,
          D_NVSTFF    => EVC_National_Values.Current.Values.D_NVSTFF,
          In_Communication => EVC_Radio.In_Communication,
          --  read by EVC_Mission.Evaluate only
          SR_Authorisations => 0,
          Profile_Ack => False,
          Radio_MAs => 0,
          ID_Running => True));
   end Set_Mode_For_Test;

   procedure Count (Counter : in out Natural) is
   begin
      if Counter < Natural'Last then
         Counter := Counter + 1;
      end if;
   end Count;

   --  The fields of MSG_STATUS and the DMI messages sent last: none yet
   --  (Start)
   procedure Reset_Status_Sent
     with Global => (Output => (Status_Rev_Sent, Status_Slip_Sent,
                                Status_BMM_Sent, Status_SM_Sent,
                                Status_Tunnel_Sent, Status_Radio_Sent,
                                Contact_Sent, Version_Sent, Types_Sent,
                                Stored_Sent, Values_Sent, DMI_Restarted,
                                Language_Sent,
                                Status_Brake_Sent, Status_TTI_Sent))
   is
   begin
      Status_Brake_Sent := Brake_None;
      Status_TTI_Sent := TTI_None;
      Status_Rev_Sent := False;
      Status_Slip_Sent := False;
      Status_BMM_Sent := False;
      Status_SM_Sent := 0;
      Status_Tunnel_Sent := (others => <>);
      Status_Radio_Sent := 0;
      Contact_Sent := EVC_Radio.No_Contact;
      Version_Sent := 16#FF#;
      Types_Sent := False;
      Stored_Sent := False;
      Values_Sent := (others => 0);
      DMI_Restarted := False;
      Language_Sent := -1;
   end Reset_Status_Sent;

   --  The power-up of Initialise and Power_Up: everything cleared but the
   --  store of the data kept over No Power
   procedure Start is
   begin
      Failed_Flag := False;
      Fault_Held := False;
      Kept_Pending := False;
      --  SUBSET-026 4.4.4.1.1: the equipment is in No Power until it is
      --  powered; the first cycle takes the transition NP -> SB
      Current_Mode := M_NP;
      --  a new on-board: nothing is stored, the level is "unknown" and
      --  the start of mission asks the driver for it (EVC_Levels.Clear
      --  below, 5.4.3.2 D2); the store of the data kept over No Power is
      --  empty (Power_Up keeps them)
      Cycle_Count := 0;
      Clock_Ms := 0;
      UTC_Known := False;
      UTC_Seconds := 0;
      Reported_Mode := M_NP;
      General_Ms := 0;
      General_Version := 0;
      General_Level := L0;
      General_Mode := M_NP;
      Started_Up := False;
      Latched_Odometer := Standstill_Sample;
      Latched_Odometer_Fresh := False;
      Latched_TIU := (others => False);
      Latched_Integrity := 0;
      Latched_SCL := (others => 0);
      Latched_SCL_Fresh := False;
      Latched_BTM := (others => (Length => 0, Data => (others => 0)));
      Latched_BTM_Count := 0;
      Latched_BTM_Alarm := False;
      BTM_Alarm_Run := (others => <>);
      Latched_RTM := (others => (Session => 1, Failed => False, Length => 0,
                                 Data => (others => 0)));
      Latched_RTM_Count := 0;
      Clear_Order;
      Latched_Events := (others => (Session => 1, Event => Connection_Set_Up,
                                    RBC => EVC_Radio.No_RBC));
      Latched_Event_Count := 0;
      Odometer_Now := Standstill_Sample;
      Odometer_Fresh := False;
      Geo_Sent := False;
      TIU_Now := (others => False);
      Standstill := True;
      Below_Override := True;
      Accepted_Count := (others => 0);
      Rejected_Count := (others => 0);
      Overflow_Count := (others => 0);
      Latched_TIU_Value := (others => 0);
      Latched_TIU_Known := (others => False);
      Latched_Brake_Ack := False;
      TIU_Value_Now := (others => 0);
      TIU_Known_Now := (others => False);
      Brake_Ack_Now := False;
      Snapshot := (others => <>);
      Test_Snapshot_Set := False;
      SDM_Work := (others => <>);
      SDM_State := (others => <>);
      SDM_Result := (others => <>);
      Brake_State := (others => <>);
      Brake_Output := (others => <>); SB_Given := (others => <>);
      Monitored := (others => <>);
      Entered_Turned := False;
      Speed_State := (others => <>);
      --  4.4.4.1.2: the emergency brake of No Power
      TIU_Sent := TIU_EBC;
      TIU_Reasons_Sent := 0;
      TIU_RS_Sent := 0;
      Supervision_Reported := No_Supervision;
      SDM_Shown_Reported := No_SDM_Shown;
      Overrun_Reported := 0;
      Entering_Shown := 0;
      Runaway_Shown := False;
      Odometer_Shown := False;
      Unsuitable_Shown := (others => False);
      Proc_Ctx := (others => <>);
      Ack_For_Protection := False;
      Reset_Status_Sent;
      TC_Sent := False;
      EVC_JRU_Records.Reset;
      Config_Last := 0;
      Config_Seen := False;
      Latched_LTM := (others => (Length => 0, Data => (others => 0)));
      Latched_LTM_Count := 0;
      LTM_Key_Sent := LTM_Key_Unsent;
      EVC_Received.Clear;
      EVC_Position.Clear;
      --  the installation: the antenna of the configuration
      EVC_Position.Set_Antenna (EVC_Config.Current.Antenna_To_Cab_A,
                                EVC_Config.Current.Antenna_To_Cab_B);
      --  nothing stored, no valid Train Data
      EVC_Stored_Information.Clear;
      --  no request, no input, the level and the mission data unknown
      EVC_Driver_Requests.Clear;
      EVC_Train_Inputs.Clear;
      EVC_Levels.Clear;
      EVC_Mission.Clear;
      --  no procedure running, no text message
      EVC_Procedures.Clear;
      EVC_Text_Messages.Clear;
      --  4.4.19.1.4: no marker, no order, no LSSMA shown
      EVC_LS_Display.Clear;
      --  no session, no contact, the sessions of the installation
      --  (EVC_Config: two, or one)
      EVC_Radio.Clear
        (EVC_Config.Current.Radio.Sessions,
         ETCS_Variables.NID_ENGINE_T (EVC_Config.Current.Radio.Engine_Id));
      EVC_Sessions.Clear;
      EVC_Level_Sessions.Clear;
      EVC_Radio_Authority.Clear;
      --  3.15.9: no Virtual Balise Cover (Power_Up restores them)
      EVC_VBC.Clear;
      --  3.4.5.1: no EOLM (Power_Up holds the kept one)
      EVC_Loop.Clear;
      EVC_Outbox.Clear;
   end Start;

   procedure Initialise is
   begin
      Start;
      --  4.10 column NP: none selected until the driver selects one or
      --  Power_Up restores it
      Driver_Language := EVC_Retained.No_Language;
      Failed_From := M_NP;
      Failed_Commands := 0;
      Failed_Room_Free := True;
      Kept_Valid := (others => False);
      EVC_Retained.Erase;
      --  3.17.2.9.1: nothing kept, the highest supported version
      EVC_System_Version.Restore (False, 0);
   end Initialise;

   procedure Power_Up
     (Kind : EVC_Retained.Start_T := EVC_Retained.Power_Was_Off)
   is
      use type EVC_Retained.Start_T;
      use type EVC_Retained.Mark_T;
      K     : EVC_Retained.Kept_T;
      --  4.11.1.3: an image the cold movement detection cannot vouch for
      --  is not the position of 3.15.8.1.1 it judges against: read as a
      --  cold movement. So an image with a mark: System Failure's (the
      --  store frozen while the train rolled to its stop) and Isolation's
      --  (frozen so before a failure, or an Isolation in which the train
      --  may have been moved: the user's decision of 2026-12-13, whatever
      --  the way into Isolation), the mark of a fault memorised in
      --  Sleeping, Non Leading or Passive Shunting (kept by an on-board
      --  that held a safety critical fault:
      --  the user's decision of 2026-12-13, the fault not kept), and any
      --  image at a reset with the power on (a cycle old, the train moving
      --  through the reset)
      Moved : Boolean;
   begin
      EVC_Retained.Load (K);
      Moved := K.Mark /= EVC_Retained.No_Mark
        or else Kind = EVC_Retained.Reset_With_Power;
      Start;
      --  4.10 column NP: none selected until the driver selects one or
      --  Power_Up restores it
      Driver_Language := EVC_Retained.No_Language;
      Failed_From := M_NP;
      Failed_Commands := 0;
      Failed_Room_Free := True;
      Kept_Valid := (Moved => Moved, others => False);
      --  3.17.2.9, 3.17.2.9.1: the version operated before No Power, or
      --  the highest supported one when it is lost
      EVC_System_Version.Restore (K.Saved and then K.Version_Known,
                                  K.Operated_X);
      --  4.10 column NP, 4.11: the kept data, invalid; 3.6.4.2.2.1 the
      --  SOLR is the kept LRBG
      if K.Saved then
         if K.Level_Known then
            EVC_Levels.Restore (K.Level, K.Table);
         end if;
         --  4.11.1.4: the order of SH, PS or SM left to No Power,
         --  evaluated now; the result is what 4.11.1.1 revalidates. An
         --  image holds an order only when kept in SH, PS or SM
         --  (EVC_Levels.Keep_Order: another mode entered evaluates or
         --  deletes it), so a mark tells that the mode left was SF or IS
         --  (the image frozen at the last cycle before the failure):
         --  not evaluated, the level and the table restored invalid
         --  (4.11.1.1). Decision: a reset with the power on of SH, PS or
         --  SM evaluates it as a power-up does, the result then read as
         --  after a cold movement (Moved below); so does the mark of a
         --  fault memorised in PS (4.4.20.1.10: PS went on, it is the mode
         --  left to No Power)
         if K.Mark in EVC_Retained.No_Mark | EVC_Retained.Fault_Mark then
            EVC_Levels.Restore_Order (K.Order);
         end if;
         --  the kept data restored in the frame before the first sample:
         --  the frame starts at 0 there (the odometer's reading after the
         --  power cycle tells nothing of the train's place)
         EVC_Odometry.Start_Frame_At_Zero;
         EVC_Position.Restore (K.Position);
         --  the EOLM, held as invalid until the cold movement detection
         --  is known (EVC_Core.Modes.Revalidate_Kept)
         EVC_Loop.Hold (K.EOLM);
         --  3.18.2.7: the national values applicable before No Power
         --  (Start deleted the set not yet applicable, 3.18.2.9)
         EVC_National_Values.Restore (K.National);
         --  3.15.9.5: the Virtual Balise Covers, applicable again
         EVC_VBC.Restore (K.VBC);
         --  4.10 column NP: the generic LS function marker, unchanged
         --  (Start deleted it)
         if K.LS_Marker then
            EVC_LS_Display.Take_Marker;
         end if;
         --  3.5.6.2: the network memorized, no mobile
         --  registered (EVC_Sessions.Network orders the registration)
         EVC_Radio.Set_Network ((Known      => K.Network.Known,
                                 NID_MN     => K.Network.NID_MN,
                                 Registered => False,
                                 Type_Known => K.Network.Type_Known,
                                 Net_Type   => K.Network.Net_Type));
         --  the RBC contact information, to be revalidated (after the
         --  network: Set_Network's postcondition does not name the contact)
         EVC_Radio.Restore_Contact (K.RBC);
         --  4.10 column NP: the language the driver selected, unchanged
         Driver_Language := K.Language;
         Kept_Pending := True;
         --  4.11.1.1: what No Power set invalid, valid when kept
         Kept_Valid := (Position => K.Position_Valid and then not Moved,
                        Level    => K.Level_Valid and then not Moved,
                        Contact  => K.RBC.Valid and then not Moved,
                        Moved    => Moved);
      end if;
      --  4.4.3.1.3: no transition from IS is specified (4.6.2 has no cell
      --  in the column IS), so a reset with the power on of an on-board
      --  marked in IS comes up in IS, its first cycle a cycle in IS (no
      --  brake command, 4.4.3.1.1; the mode told and recorded); a
      --  power-off clears the mark (the user's decision of 2026-12-12,
      --  not a transition of the table)
      if Kind = EVC_Retained.Reset_With_Power
        and then K.Mark = EVC_Retained.Isolation_Mark
      then
         Current_Mode := M_IS;
      end if;
      --  the image of the power-up, for the host to write before the first
      --  cycle: the restored data as they are now, invalid, and the mark of
      --  IS when the mode is IS (Save_Retained)
      Save_Retained;
      --  4.6.2: System Failure is left to No Power by [29] (the equipment
      --  NOT powered) or to Isolation only; a reset of the chip with the
      --  power on is neither, so the on-board comes up in SF again, the
      --  emergency brake commanded and the failure's records sent once
      --  (4.4.5.1.2), whatever else was kept, and the mark set again.
      --  After a power-off the mark is dropped. Decision (the restrictive
      --  side, confirmed by the user on 2026-12-13): a fault memorised in SL,
      --  NL or PS (4.4.6.1.6, 4.4.15.1.5, 4.4.20.1.10: handled when the
      --  mode is left) is handled at a reset, which leaves that mode: SF
      --  as from System Failure's mark; after a power-off not kept
      if Kind = EVC_Retained.Reset_With_Power
        and then K.Mark in EVC_Retained.Failure_Mark
                         | EVC_Retained.Fault_Mark
      then
         Current_Mode := M_SF;
         Enter_Failure;
      end if;
   end Power_Up;

   procedure Take_Retained (Image : out EVC_Retained.Image_T;
                            Copy  : out EVC_Retained.Copy_T) is
   begin
      EVC_Retained.Take (Image, Copy);
   end Take_Retained;

   procedure Give_Retained (First, Second : EVC_Bytes.Byte_Array;
                            Used          : out EVC_Retained.Copy_T) is
   begin
      EVC_Retained.Give (First, Second, Used);
   end Give_Retained;

   procedure Configure (Bytes : EVC_Bytes.Byte_Array) is
   begin
      if Current_Mode = M_NP then
         EVC_Config.Load (Bytes);
      else
         EVC_Config.Refuse (EVC_Config.Refused_In_Service);
      end if;
      EVC_Position.Set_Antenna (EVC_Config.Current.Antenna_To_Cab_A,
                                EVC_Config.Current.Antenna_To_Cab_B);
   end Configure;

   procedure Handle_Input (Port : Port_T; Payload : EVC_Bytes.Byte_Array) is
      Taken : Boolean;
   begin
      --  4.6.2: SF is left to IS by [1], the driver's isolation; of a
      --  failed on-board's inputs that request alone is taken, in SF or
      --  in IS (4.4.3.1.2: in IS the mode told again, the user's decision
      --  of 2026-12-13), and counted as accepted; every other input is
      --  dropped uncounted
      if Failed_Flag then
         if Port = DMI and then Current_Mode in M_SF | M_IS
           and then Valid_Input (Port, Payload)
         then
            EVC_Driver_Requests.Receive_Isolation (Payload, Taken);
            if Taken then
               Count (Accepted_Count (Port));
            end if;
         end if;
         return;
      end if;
      if not Valid_Input (Port, Payload) then
         Count (Rejected_Count (Port));
         return;
      end if;
      Count (Accepted_Count (Port));
      case Port is
         when Odometer =>
            --  the latest sample of the cycle is the one that counts
            Latched_Odometer := To_Odometer (Payload);
            Latched_Odometer_Fresh := True;
         when TIU =>
            declare
               Input : constant TIU_Input_T := To_TIU (Payload);
            begin
               Latched_TIU (Input.Signal) := Input.Value;
               Latched_TIU_Value (Input.Signal) := TIU_Value (Payload);
               Latched_TIU_Known (Input.Signal) := True;
               if Input.Signal = Train_Integrity then
                  Latched_Integrity := TIU_Value (Payload) + 1;
               elsif Input.Signal = Safe_Consist_Length then
                  Latch_SCL (Payload);
               end if;
            end;
         when DMI =>
            --  the driver's actions and data, decoded
            --  (EVC_Driver_Requests; the isolation, 4.6.3 condition [1],
            --  among them)
            EVC_Driver_Requests.Receive (Payload);
            --  the DMI (re)started: what is sent once or at a change and
            --  shown by the DMI until it changes is sent again in the next
            --  cycle (the list is that of MSG_DMI_HELLO, dmi_protocol.ads)
            if Is_DMI_Hello (Payload) then
               Types_Sent := False;
               Stored_Sent := False;
               Language_Sent := -1;
               Version_Sent := 16#FF#;
               Contact_Sent := EVC_Radio.No_Contact;
               --  MSG_STATUS once, with or without a position
               Geo_Sent := True;
               DMI_Restarted := True;
            end if;
            --  3.14.1.5: the release of a brake acknowledged
            if Is_Brake_Release_Ack (Payload) then
               Latched_Brake_Ack := True;
            end if;
         when BTM =>
            --  parsed when the ports are read, at the next cycle; the
            --  alarm is a state (EVC_Ports)
            if Valid_BTM_Alarm (Payload) then
               Latched_BTM_Alarm := BTM_Alarm_On (Payload);
            elsif Latched_BTM_Count < BTM_Latch_Size then
               Latched_BTM_Count := Latched_BTM_Count + 1;
               Note_Order (Latched_BTM_Order (Latched_BTM_Count));
               Latched_BTM (Latched_BTM_Count).Length := Payload'Length;
               Latched_BTM (Latched_BTM_Count).Data (1 .. Payload'Length) :=
                 Payload;
            else
               Count (Overflow_Count (BTM));
            end if;
         when RTM =>
            Latch_RTM (Payload);
         when LTM =>
            --  parsed when the ports are read, at the next cycle
            if Latched_LTM_Count < LTM_Latch_Size then
               Latched_LTM_Count := Latched_LTM_Count + 1;
               Latched_LTM (Latched_LTM_Count).Length := Payload'Length;
               Latched_LTM (Latched_LTM_Count).Data (1 .. Payload'Length) :=
                 Payload;
            else
               Count (Overflow_Count (LTM));
            end if;
         when ATO | JRU =>
            --  no input is valid on these ports (EVC_Ports.Valid_Input)
            null;
      end case;
   end Handle_Input;

   procedure Tick (Dt_Ms : Natural) is
      pragma Annotate (GNATprove, Unhide_Info, "Expression_Function_Body",
                       Entered_By_Table);
      L_0 : constant EVC_Location.Anchor_T := EVC_Position.LRBG with Ghost;
      O_0 : constant EVC_Distances.Sense_T := EVC_Position.Orientation
        with Ghost;
      M_0 : constant Boolean := EVC_Position.Manoeuvre_Orientation
        with Ghost;
      Over_0  : constant EVC_Distances.Length_T := EVC_Position.Doubt_Over
        with Ghost;
      Under_0 : constant EVC_Distances.Length_T := EVC_Position.Doubt_Under
        with Ghost;
      Contact_0 : constant EVC_Sessions.Contact_Brake_T :=
        EVC_Sessions.Contact_Brake with Ghost;
      Mode_0    : constant Mode_T := Current_Mode with Ghost;
      --  an authorisation in the train orientation awaits its verdict
      Same      : Boolean;
   begin
      --  4.6.2: SF is left to IS by [1] (priority 1) or to NP by [29]: the
      --  one change of a failed on-board, told once; failed in IS after it,
      --  as an on-board whose failure is found in IS (Enter_Failure)
      if Failed_Flag then
         if Current_Mode = M_SF
           and then EVC_Driver_Requests.Isolation_Latched
         then
            EVC_Driver_Requests.Take;
            Current_Mode := M_IS;
            --  held over a reset with the power on, in place of SF's mark
            EVC_Retained.Mark_Isolation;
            Tell_Isolation;
         elsif Current_Mode = M_IS
           and then EVC_Driver_Requests.Isolation_Latched
         then
            --  4.4.3.1.2: the isolation requested again, the mode told
            --  again (the user's decision of 2026-12-13), once a cycle
            EVC_Driver_Requests.Take;
            Tell_Isolation_Again;
         end if;
         return;
      end if;
      Cycle_Count := Cycle_Count + 1;
      Clock_Ms := Clock_Ms + Time_Ms_T (Dt_Ms);

      Report_Configuration;
      Read_Ports;
      Update_Position;
      Adjust_For_Manoeuvre (Same);
      --  3.6.4.1.2 up to here: against the same LRBG, orientation and
      --  Supervised Manoeuvre the odometer's part of the confidence
      --  interval did not shrink
      pragma Assert
        (if EVC_Position.LRBG = L_0
           and then EVC_Position.Orientation = O_0
           and then EVC_Position.Manoeuvre_Orientation = M_0
         then EVC_Position.Doubt_Over >= Over_0
              and then EVC_Position.Doubt_Under >= Under_0);
      Revalidate_Kept;
      Take_Radio_Linking;
      Evaluate_Stored_Information;
      Monitor_Speed_And_Distance (Dt_Ms);
      Monitored :=
        (Standstill   => Snapshot.Train.Standstill,
         EMRRLS       => Snapshot.National.Q_NVEMRRLS,
         Unsupervised => EVC_SDM.Unsupervised (Snapshot, SDM_Work.Elements));
      Confirm_Manoeuvre (Same);
      pragma Assert
        (if EVC_Position.LRBG = L_0
           and then EVC_Position.Orientation = O_0
           and then EVC_Position.Manoeuvre_Orientation = M_0
         then EVC_Position.Doubt_Over >= Over_0
              and then EVC_Position.Doubt_Under >= Under_0);
      Evaluate_Modes_And_Levels;
      Release_Transition_Buffer;
      Release_LS_Held;
      Take_Radio_Geo;
      --  5.17.2.2 S6 -> A7: the Train Data validated by the driver end the
      --  re-validation the procedures asked
      if EVC_Mission.Train_Data_Validated then
         EVC_Procedures.Train_Data_Revalidated;
      end if;
      Evaluate_Radio;
      --  3.14.1.7, 3.16.3.4.5 a): up to here the service brake of
      --  T_NVCONTACT released only at standstill or by a message
      pragma Assert
        (if Contact_0.Applied and then not EVC_Sessions.Service_Brake
         then EVC_Odometry.Standstill
              or else EVC_Sessions.Contact_Brake.By_Message);
      Run_Procedures;
      declare
         From : constant Mode_T := Current_Mode;
      begin
         Run_Mode_Machine;
         if Current_Mode /= From then
            Enter_Mode (From, Current_Mode);
            Delete_Invalid_Position (From, Current_Mode);
            Radio_Mode_Changed (From, Current_Mode);
            --  4.4.19.1.4.6, 4.10
            EVC_LS_Display.Mode_Changed (From, Current_Mode);
         end if;
      end;
      pragma Assert (Contact_Released (Contact_0, Mode_0));
      Finish_Procedures;
      Supervise_BTM_Alarm;
      Sync_Train_Length;
      --  4.4.19.1.4: the LSSMA of the cycle's snapshot in its mode
      EVC_LS_Display.Step (Snapshot, Current_Mode, Unsigned_64 (Clock_Ms));
      Produce_Outputs;
      Save_Retained;
      --  4.4.6.1.6, 4.4.15.1.5, 4.4.20.1.10: the fault memorised in SL,
      --  NL or PS handled in the cycle the mode is none of them
      if Fault_Held and then not Fault_Kept_Mode (Current_Mode) then
         Enter_Failure;
      end if;
   end Tick;

   procedure Take_Outputs (Buffer : out EVC_Bytes.Byte_Array;
                           Last   : out Natural)
   is
   begin
      --  after Enter_Failure the outbox holds the juridical records queued
      --  at the failure and the emergency brake record: the cycle and the
      --  inputs put nothing more
      EVC_Outbox.Take (Buffer, Last);
   end Take_Outputs;

   procedure Enter_Failure is
      H       : EVC_JRU_Messages.Header_T;
      Changed : Boolean;
      --  the bytes queued at the failure (Failure_Kept)
      B0      : constant EVC_Bytes.Byte_Array := EVC_Outbox.Queue_Bytes
        with Ghost;
      --  the room of the failure's own records empty then
      R0      : constant Boolean := EVC_Outbox.Room_Empty
        with Ghost;
      --  the room empty or the on-board failed then (Room_Kept)
      K0      : constant Boolean := Room_Kept
        with Ghost;
   begin
      --  4.4.6.1.6, 4.4.15.1.5, 4.4.20.1.10: memorised and recorded at
      --  each occurrence (SUBSET-027 4.3.1.1), handled by Tick when the
      --  mode is left; in SL and NL the error information to the RBC
      if not Failed_Flag and then Fault_Kept_Mode (Current_Mode) then
         Fault_Held := True;
         --  the image says so at once (Modes.Save_Retained at the end of
         --  the next cycles): read as moved after a power cut, the fault
         --  handled at a reset (Power_Up)
         EVC_Retained.Mark_Fault;
         Record_Fault;
         EVC_Sessions.Take_Fault (Current_Mode);
         pragma Assert (Room_Carried (K0));
         return;
      end if;
      Failed_Flag := True;
      Failed_From := Current_Mode;
      Failed_Commands := TIU_Sent;
      --  SUBSET-027 4.3.1.1: the juridical records of the events that
      --  happened kept, in their order, every other output dropped, then
      --  the juridical messages not written yet (those the queue had no
      --  room for) in the room made, with the header of the mode they
      --  were put in, as far as the queue takes them
      EVC_Outbox.Keep_JRU_Records;
      Juridical_Header (H);
      EVC_Outbox.Flush_JRU (H, UTC_Known, UTC_Seconds);
      --  those it has no room for are not the failure's own: lost, counted
      EVC_Outbox.Drop_Kept;
      Failed_Room_Free := EVC_Outbox.Room_Empty;
      pragma Assert (Failed_Room_Free = R0);
      Changed := Transition_Exists (Current_Mode, M_SF);
      if Changed then
         Current_Mode := M_SF;
      end if;
      --  held over a reset with the power on (Power_Up) with the mode SF
      --  only: a failure in IS stays IS (no transition enters SF from IS,
      --  4.6.2), which a reset must not turn into SF
      if Current_Mode = M_SF then
         EVC_Retained.Mark_Failure;
      end if;
      --  4.4.5.1.2: the emergency brake as far as the failed on-board
      --  can command it, after the records kept and the failure's own
      --  events (SUBSET-027 4.3.1.1: the mode SF, each command whose state
      --  the emergency brake alone changes); none in IS (4.4.3.1.1)
      if Current_Mode not in M_IS | M_SL | M_NL | M_PS then
         pragma Assert (EVC_Outbox.Log_Within
                        and then EVC_Outbox.JRU_Kept = 0);
         Record_Failure_Events (Changed, TIU_Sent);
         pragma Assert (if Failed_Room_Free
                        then Failure_Logged (Changed, Failed_Commands));
         EVC_Outbox.Put_Failure_Command
           (TIU_Output (TIU_EBC, TIU_Reason_Failure));
         TIU_Sent := TIU_EBC;
         TIU_Reasons_Sent := TIU_Reason_Failure;
      end if;
      pragma Assert (Failure_Kept (B0));
      pragma Assert (Room_Carried (K0));
      pragma Assert
        (if R0 then Failure_Events (Failed_From, Failed_Commands));
   end Enter_Failure;

   procedure Power_Up_Damaged is
   begin
      --  nothing kept, the mark: a reset with it (Power_Up) sets SF
      --  directly, no mode of 4.6.2 entering it
      EVC_Retained.Erase;
      EVC_Retained.Mark_Failure;
      Power_Up (EVC_Retained.Reset_With_Power);
   end Power_Up_Damaged;

end EVC_Core;
