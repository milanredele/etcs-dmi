with EVC_JRU_Messages;
with EVC_Test_Support;  use EVC_Test_Support;
with Ada.Directories;
with Ada.Environment_Variables;
with Ada.Streams;
with DMI_Core;
with DMI_Protocol;
with DMI_Driver_Data;
with DMI_Status;
with DMI_Train_Types;
with Display.Screen.Files;
with Display.Screen;
with EVC_Bytes;
with ETCS_Variables;
with EVC_Config;
with EVC_Core;
with EVC_Position;
with EVC_DMI_Port;
with EVC_Driver;
with EVC_Mock;
with EVC_Modes;
with EVC_Outbox;
with EVC_System_Version;
with EVC_Ports;
with General_Parameters;
with Interfaces;

package body EVC_Test_Core is

   use type EVC_Bytes.Byte_Array;
   use type EVC_Core.Cycle_T;
   use type EVC_Core.Time_Ms_T;
   use Ada.Streams;
   use EVC_Modes;
   use EVC_Ports;
   use Interfaces;

   ---------------------------------------------------------------------
   --  Scenarios
   ---------------------------------------------------------------------

   --  The constants the on-board repeats from common/dmi_protocol.ads
   --  The constants are static: the compiler knows the outcome, the
   --  runner reports it
   pragma Warnings (Off, "condition is always*");
   procedure Scenario_Protocol_Constants is
      use DMI_Protocol;
   begin
      Check (Unsigned_8 (MSG_MODE_LEVEL) = EVC_DMI_Port.MSG_MODE_LEVEL
             and then Unsigned_8 (MSG_ONBOARD) = EVC_DMI_Port.MSG_ONBOARD
             and then Unsigned_8 (MSG_STATUS) = EVC_DMI_Port.MSG_STATUS
             and then Unsigned_8 (MSG_DRIVER_ACTION)
                        = EVC_DMI_Port.MSG_DRIVER_ACTION
             and then Unsigned_8 (MSG_DRIVER_DATA)
                        = EVC_DMI_Port.MSG_DRIVER_DATA,
             "message types equal DMI_Protocol");
      Check (Mode_Level_Length = EVC_DMI_Port.Mode_Level_Length
             and then Onboard_Length = EVC_DMI_Port.Onboard_Length
             and then Status_Length = EVC_DMI_Port.Status_Length
             and then Driver_Action_Length
                        = EVC_DMI_Port.Driver_Action_Length
             and then Driver_Ack_Length = EVC_DMI_Port.Driver_Ack_Length
             and then Header_Length = EVC_DMI_Port.Header_Length,
             "message lengths equal DMI_Protocol");
      Check (Unsigned_8 (MSG_SYSTEM_VERSION)
               = EVC_DMI_Port.MSG_SYSTEM_VERSION
             and then System_Version_Length
                        = EVC_DMI_Port.System_Version_Length,
             "MSG_SYSTEM_VERSION equals DMI_Protocol");
   end Scenario_Protocol_Constants;

   --  The operated system version to the DMI's System version window
   --  (DMI 11.5.2, 3.17.2.1.1): sent at the start, again only when the
   --  operated X changes (here by a country mismatch, 3.17.2.6)
   procedure Scenario_System_Version_To_DMI is
      I : Natural;
   begin
      EVC_Core.Initialise;
      Reset_Capture;
      EVC_Core.Tick (100);
      Take;
      I := Find_DMI (EVC_DMI_Port.MSG_SYSTEM_VERSION);
      Check (I > 0 and then Byte_At (I, 6) = 3 and then Byte_At (I, 7) = 0,
             "system version: 3.0 to the DMI in the first cycle");
      EVC_Core.Tick (100);
      Take;
      Check (Find_DMI (EVC_DMI_Port.MSG_SYSTEM_VERSION) = 0,
             "system version: not resent while unchanged");
      EVC_System_Version.Take_Balise_Group (1, False, 0, True);
      EVC_Core.Tick (100);
      Take;
      I := Find_DMI (EVC_DMI_Port.MSG_SYSTEM_VERSION);
      Check (I > 0 and then Byte_At (I, 6) = 1 and then Byte_At (I, 7) = 1,
             "system version: 1.1 to the DMI once operated");
      EVC_Core.Tick (100);
      Take;
      Check (Find_DMI (EVC_DMI_Port.MSG_SYSTEM_VERSION) = 0,
             "system version: once per change");
   end Scenario_System_Version_To_DMI;
   pragma Warnings (On, "condition is always*");

   --  DMI 11.3.9.6 with SUBSET-034 2.6.1.1: the type of Train Data entry
   --  of the train interface (signal 16: 0 fixed, 1 flexible, 2
   --  switchable) in MSG_ONBOARD's train bits 6 and 7 (0 not known, 1
   --  fixed, 2 flexible, 3 switchable); MSG_TRAIN_TYPES only once
   procedure Scenario_Onboard_Entry_Type is
      function Entry_Bits return Natural is (Onboard_Field (4) / 64);
   begin
      EVC_Core.Initialise;
      Reset_Capture;
      EVC_Core.Tick (100);
      Take;
      Check (Entry_Bits = 0, "entry type: 0 before the first input");
      EVC_Core.Handle_Input (TIU, (16, 0));
      Reset_Capture;
      EVC_Core.Tick (100);
      Take;
      Check (Entry_Bits = 1, "entry type: fixed, 1");
      Check (Find_DMI (EVC_DMI_Port.MSG_TRAIN_TYPES) = 0,
             "entry type: MSG_TRAIN_TYPES once after the start");
      EVC_Core.Handle_Input (TIU, (16, 1));
      Reset_Capture;
      EVC_Core.Tick (100);
      Take;
      Check (Entry_Bits = 2, "entry type: flexible, 2");
      EVC_Core.Handle_Input (TIU, (16, 2));
      Reset_Capture;
      EVC_Core.Tick (100);
      Take;
      Check (Entry_Bits = 3, "entry type: switchable, 3");
   end Scenario_Onboard_Entry_Type;

   --  Power-up: NP until the first cycle, then SB and the DMI messages
   --  of SB every cycle (SUBSET-026 4.4.4.1.1, 4.6.2 NP -> SB [4])
   procedure Scenario_Power_Up is
   begin
      EVC_Core.Initialise;
      Reset_Capture;
      Check (EVC_Core.Mode = M_NP, "power-up: mode NP before any cycle");
      Take;
      Check (Out_Last = 0, "power-up: nothing output before any cycle");

      EVC_Core.Tick (100);
      Check (EVC_Core.Mode = M_SB, "power-up: SB after the first cycle");
      Check (EVC_Core.Cycle = 1 and then EVC_Core.Time_Ms = 100,
             "power-up: cycle 1 at 100 ms");
      Take;
      Check (Parsed, "power-up: whole records");
      --  e5/registration: and the registration of the two GSM-R mobiles
      --  (3.5.6.1 a)
      --  the juridical messages of the cycle come last (SUBSET-027 4.3:
      --  the general message at the mode change, EVC_JRU_Messages)
      --  and at the start-up the messages 15 and 47 (SUBSET-027 4.3.1.1)
      --  3.18.6.1: and the stored values for the DMI's data view, none
      --  A.3.4: and the language for the DMI, none selected
      --  DMI 11.3.9.6 a): and the pre-configured train types, once
      --  SUBSET-027 4.2.4.21: and the DMI symbol status at the first cycle
      --  3.4.5.1.3: and no key told to the loop reader (LTM)
      --  4.4.5.1.2: and the TIU command record, the zero command
      --  4.4.4.1.2, SUBSET-027 4.3.1.1: and the emergency brake of No Power
      --  released, its message 3 and the brake command event
      Check (Rec_Count = 18, "power-up: eighteen records, got"
             & Img (Rec_Count));
      --  MSG_TRAIN_TYPES: two types, "Locomotive" (20 m, 100 %, 80 km/h,
      --  gauge G1) and "Passenger" (200 m, 135 %, 160 km/h, NC_TRAIN 4)
      Check (DMI_Byte (EVC_DMI_Port.MSG_TRAIN_TYPES, 2) = 46
             and then DMI_Byte (EVC_DMI_Port.MSG_TRAIN_TYPES, 6) = 2
             and then DMI_Byte (EVC_DMI_Port.MSG_TRAIN_TYPES, 7) = 10
             and then DMI_Byte (EVC_DMI_Port.MSG_TRAIN_TYPES, 8)
                      = Character'Pos ('L')
             and then DMI_Byte (EVC_DMI_Port.MSG_TRAIN_TYPES, 18) = 20
             and then DMI_Byte (EVC_DMI_Port.MSG_TRAIN_TYPES, 20) = 100
             and then DMI_Byte (EVC_DMI_Port.MSG_TRAIN_TYPES, 22) = 80
             and then DMI_Byte (EVC_DMI_Port.MSG_TRAIN_TYPES, 29) = 1
             and then DMI_Byte (EVC_DMI_Port.MSG_TRAIN_TYPES, 30) = 9
             and then DMI_Byte (EVC_DMI_Port.MSG_TRAIN_TYPES, 31)
                      = Character'Pos ('P')
             and then DMI_Byte (EVC_DMI_Port.MSG_TRAIN_TYPES, 40) = 200
             and then DMI_Byte (EVC_DMI_Port.MSG_TRAIN_TYPES, 42) = 135
             and then DMI_Byte (EVC_DMI_Port.MSG_TRAIN_TYPES, 44) = 160
             and then DMI_Byte (EVC_DMI_Port.MSG_TRAIN_TYPES, 47) = 4
             and then DMI_Byte (EVC_DMI_Port.MSG_TRAIN_TYPES, 51) = 1,
             "power-up: MSG_TRAIN_TYPES, the two default train types "
             & "(DMI 11.3.9.6 a, 3.18.3.2.1)");
      Check (DMI_Byte (EVC_DMI_Port.MSG_STORED_VALUES, 2) = 65
             and then DMI_Byte (EVC_DMI_Port.MSG_STORED_VALUES, 70) = 0
             and then DMI_Byte (EVC_DMI_Port.MSG_STORED_VALUES, 6) = 0
             and then DMI_Byte (EVC_DMI_Port.MSG_STORED_VALUES, 23) = 0
             and then DMI_Byte (EVC_DMI_Port.MSG_STORED_VALUES, 40) = 0
             and then DMI_Byte (EVC_DMI_Port.MSG_STORED_VALUES, 53) = 0,
             "power-up: MSG_STORED_VALUES, no Driver ID, no train "
             & "running number, no Train Data, no GSM-R network ID "
             & "stored (3.18.6.1)");
      if Rec_Count = 10 then
         Check (Recs (1).Port = DMI and then Recs (2).Port = DMI
                and then Recs (3).Port = DMI,
                "power-up: four DMI frames");
         --  the operated system version, 3.0 with nothing retained
         --  (3.17.2.9.1, 3.17.2.1.1), for the System version window
         Check (Recs (4).Port = DMI
                and then Find_DMI (EVC_DMI_Port.MSG_SYSTEM_VERSION) = 3
                and then Byte_At (3, 6) = 3 and then Byte_At (3, 7) = 0,
                "power-up: then MSG_SYSTEM_VERSION 3.0 (DMI 11.5.2)");
         Check (Recs (5).Port = RTM and then Recs (6).Port = RTM
                and then Radio_Output (1).Request
                and then Radio_Output (1).Kind = 3
                and then Radio_Output (2).Session = 2,
                "power-up: then the registration of each mobile to the "
                & "GSM-R network (3.5.6.1 a, 3.5.6.3)");
         Check (Recs (7).Port = JRU
                and then JRU_NID (7) = EVC_JRU_Messages.NID_General
                and then Recs (8).Port = JRU
                and then JRU_NID (8) = EVC_JRU_Messages.NID_Proprietary
                and then Byte_At (8, 1) = 1
                and then Byte_At (8, 2) = Mode_T'Pos (M_SB)
                and then JRU_NID (9) = EVC_JRU_Messages.NID_Cold_Movement
                and then JRU_NID (10) = EVC_JRU_Messages.NID_Brake_Config,
                "power-up: then the JRU messages of the change to SB and "
                & "of the start-up");
      end if;
      Check (DMI_Mode_Byte = 1, "power-up: MSG_MODE_LEVEL mode SB (1), got"
             & Img (DMI_Mode_Byte));
      Check (DMI_Level_Byte = 0,
             "power-up: MSG_MODE_LEVEL level unknown (0)");
      --  phase E4: the start of mission is engaged with a desk open
      --  (5.4.3.2 S0), and no cab status input came
      Check (Onboard_Field (6) = 0,
             "power-up: MSG_ONBOARD som 0, no desk open (5.4.3.2 S0)");
      Check (Onboard_Field (4) = 3,
             "power-up: MSG_ONBOARD standstill, below override speed");
      Check_Golden ("power_up_cycle_1");

      Reset_Capture;
      for I in 2 .. 5 loop
         EVC_Core.Tick (100);
         Take;
         Check (Parsed and then Rec_Count = 4
                and then Count_Port (DMI) = 3
                and then Count_Port (TIU) = 1
                and then DMI_Mode_Byte = 1,
                "power-up: cycle" & Img (I) & " sends SB to the DMI and "
                & "the zero command to the TIU only");
      end loop;
      Check (EVC_Core.Mode = M_SB and then EVC_Core.Cycle = 5,
             "power-up: SB after 5 cycles");
      Check_Golden ("power_up_cycles_2_5");

      --  3.18.6.1: the Train Data validated on the DMI are stored and
      --  sent back in MSG_STORED_VALUES, in the codes of the entry
      EVC_Core.Handle_Input (TIU, (1, 1));
      EVC_Core.Tick (100);
      EVC_Core.Handle_Input
        (DMI, (16#41#, 13, 0, 0, 0, 2, 200, 0, 135, 0, 160, 0, 2, 4, 0,
               0, 0, 1));
      Reset_Capture;
      EVC_Core.Tick (100);
      EVC_Core.Tick (100);
      Take;
      Check (DMI_Byte (EVC_DMI_Port.MSG_STORED_VALUES, 40) = 1
             and then DMI_Byte (EVC_DMI_Port.MSG_STORED_VALUES, 41) = 200
             and then DMI_Byte (EVC_DMI_Port.MSG_STORED_VALUES, 43) = 135
             and then DMI_Byte (EVC_DMI_Port.MSG_STORED_VALUES, 45) = 160
             and then DMI_Byte (EVC_DMI_Port.MSG_STORED_VALUES, 47) = 2
             and then DMI_Byte (EVC_DMI_Port.MSG_STORED_VALUES, 48) = 4
             and then DMI_Byte (EVC_DMI_Port.MSG_STORED_VALUES, 50) = 0
             and then DMI_Byte (EVC_DMI_Port.MSG_STORED_VALUES, 51) = 0
             and then DMI_Byte (EVC_DMI_Port.MSG_STORED_VALUES, 52) = 1,
             "3.18.6.1: MSG_STORED_VALUES with the Train Data stored"
             & DMI_Byte (EVC_DMI_Port.MSG_STORED_VALUES, 40)'Image
             & DMI_Byte (EVC_DMI_Port.MSG_STORED_VALUES, 41)'Image
             & DMI_Byte (EVC_DMI_Port.MSG_STORED_VALUES, 47)'Image);
   end Scenario_Power_Up;

   --  Malformed payloads on every port are counted and ignored: the
   --  outputs are those of an on-board that received nothing
   procedure Scenario_Malformed is
      Reference : Byte_Array (1 .. EVC_Outbox.Capacity);
      Ref_Last  : Natural;
      Sent      : Natural := 0;

      procedure Bad (Port : Port_T; Bytes : Byte_Array; What : String) is
         Before : constant Natural := EVC_Core.Rejected (Port);
      begin
         Input (Port, Bytes);
         Sent := Sent + 1;
         Check (EVC_Core.Rejected (Port) = Before + 1,
                "malformed " & Port_T'Image (Port) & " rejected: " & What);
      end Bad;

      Odo_Ok : constant Byte_Array :=
        Odometer_Payload (100, 0, 0, 500, 400, 600, 1);
   begin
      EVC_Core.Initialise;
      EVC_Core.Tick (100);
      EVC_Core.Take_Outputs (Reference, Ref_Last);

      EVC_Core.Initialise;
      Reset_Capture;
      for P in Port_T loop
         Bad (P, (1 .. 0 => 0), "empty");
         Bad (P, (1 .. 1100 => 16#FF#), "1100 bytes");
      end loop;
      --  BTM
      Bad (BTM, BTM_Payload (49), "49 bits, shorter than the header");
      Bad (BTM, BTM_Payload (50), "50 bits, the header alone");
      Bad (BTM, BTM_Payload (209), "209 bits");
      Bad (BTM, BTM_Payload (211), "211 bits");
      Bad (BTM, BTM_Payload (829), "829 bits");
      Bad (BTM, BTM_Payload (831), "831 bits");
      Bad (BTM, BTM_Payload (210, 1), "one byte too many");
      Bad (BTM, BTM_Payload (210, -1), "one byte short");
      Bad (BTM, (1 => 50), "one byte");
      Bad (BTM, (0, 0, 0, 0), "a stamp without a telegram");
      Bad (BTM, BTM_Payload (210) (1 .. 5), "a stamp and one byte");
      --  RTM
      Bad (RTM, RTM_Payload (0, 2), "2 bytes");
      Bad (RTM, RTM_Payload (10, 9), "L_MESSAGE 10, 9 bytes");
      Bad (RTM, RTM_Payload (9, 10), "L_MESSAGE 9, 10 bytes");
      --  Odometer
      Bad (Odometer, Odo_Ok (1 .. 21), "21 bytes");
      Bad (Odometer, Odo_Ok & Byte_Array'(1 => 0), "23 bytes");
      Bad (Odometer, Odometer_Payload (100, 0, 0, 500, 400, 600, 0),
           "standstill with a speed");
      Bad (Odometer, Odometer_Payload (100, 0, 0, 0, 0, 1, 0),
           "standstill with a max speed");
      Bad (Odometer, Odometer_Payload (-5, 0, 0, 500, 400, 600, 1, 0, 5),
           "no cold movement information but a distance");
      Bad (Odometer, Odometer_Payload (100, 0, 0, 700, 400, 600, 1),
           "v_est above v_max");
      Bad (Odometer, Odometer_Payload (100, 0, 0, 300, 400, 600, 1),
           "v_est below v_min");
      Bad (Odometer, Odometer_Payload (100, 0, 0, 500, 400, 600, 4),
           "movement 4");
      Bad (Odometer, Odometer_Payload (100, 0, 0, 500, 400, 600, 1, 2),
           "cold 2");
      --  TIU
      Bad (TIU, (1 => 1), "one byte");
      Bad (TIU, (0, 1), "signal 0");
      Bad (TIU, (15, 1), "signal 15");
      Bad (TIU, (5, 2), "value 2");
      Bad (TIU, (1, 1, 0), "three bytes");
      --  DMI
      Bad (DMI, (16#40#, 3, 0, 0), "a header of 4 bytes");
      Bad (DMI, (16#40#, 4, 0, 0, 0, 20, 0, 0), "length field 4, 3 bytes");
      Bad (DMI, (16#40#, 3, 0, 0, 1, 20, 0, 0), "length field above 2**24");
      Bad (DMI, Frame (16#40#, (20, 0, 0, 0, 0)),
           "isolation in the long form of an acknowledgement");
      Bad (DMI, Frame (16#40#, (2, 1, 0)), "acknowledgement, short form");
      Bad (DMI, Frame (16#40#, (20, 0)), "driver action of 2 bytes");
      Bad (DMI, Frame (16#41#, (1 .. 0 => 0)), "empty driver data");
      Bad (DMI, Frame (16#02#, (1, 0, 255, 255, 0, 0, 0, 255, 255)),
           "MSG_MODE_LEVEL, a message for the DMI");
      Bad (DMI, Frame (16#51#, (0, 1)), "MSG_DESK of the bench");
      Bad (DMI, Frame (16#41#, (1 .. 600 => 1)), "driver data of 600 bytes");
      --  ATO and JRU take no input at all
      Bad (ATO, (1, 2, 3), "three bytes");
      Bad (JRU, (1 .. 16 => 0), "a JRU record");

      Check (not EVC_Core.Isolation_Requested,
             "malformed: no isolation request");
      for P in Port_T loop
         Check (EVC_Core.Accepted (P) = 0,
                "malformed: nothing accepted on " & Port_T'Image (P));
      end loop;
      Check (EVC_Core.Mode = M_NP, "malformed: still NP before the cycle");

      EVC_Core.Tick (100);
      Take;
      Check (EVC_Core.Mode = M_SB, "malformed: SB after the cycle");
      Check (Out_Last = Ref_Last
             and then Out_Buf (1 .. Out_Last) = Reference (1 .. Ref_Last),
             "malformed: outputs as without inputs (" & Img (Sent)
             & " inputs)");
      Check_Golden ("malformed_ignored");
   end Scenario_Malformed;

   --  Valid inputs are accepted; E0 uses the odometer (standstill), the
   --  TIU signals of MSG_ONBOARD and the isolation, nothing else
   procedure Scenario_Valid_Inputs is
      Shifted : Byte_Array (1000 .. 1032);
   begin
      EVC_Core.Initialise;
      Reset_Capture;
      Input (BTM, BTM_Payload (210));
      Input (BTM, BTM_Payload (830));
      Shifted := BTM_Payload (210);
      Input (BTM, Shifted);                 -- index not starting at 1
      Input (RTM, RTM_Payload (3, 3));
      Input (RTM, RTM_Payload (1023, 1023));
      Input (Odometer, Odometer_Payload (-200, 0, 0, 0, 0, 0, 0));
      Input (Odometer, Odometer_Payload (5000, 10, 10, 1000, 990, 1010,
                                         1));
      Input (TIU, (5, 1));                  -- non leading permitted
      Input (TIU, (4, 1));                  -- passive shunting permitted
      Input (TIU, (4, 0));                  -- ... withdrawn
      Input (DMI, Frame (16#40#, (1, 0, 0)));           -- speed toggle
      Input (DMI, Frame (16#40#, (2, 1, 0, 0, 0)));     -- acknowledgement
      Input (DMI, Frame (16#41#, (10, Character'Pos ('e'),
                                  Character'Pos ('n'))));  -- language
      Check (EVC_Core.Accepted (BTM) = 3 and then EVC_Core.Accepted (RTM) = 2
             and then EVC_Core.Accepted (Odometer) = 2
             and then EVC_Core.Accepted (TIU) = 3
             and then EVC_Core.Accepted (DMI) = 3,
             "valid: every input accepted");
      Check ((for all P in Port_T => EVC_Core.Rejected (P) = 0),
             "valid: nothing rejected");
      Check (not EVC_Core.Isolation_Requested,
             "valid: no isolation request");

      EVC_Core.Tick (100);
      Take;
      Check (EVC_Core.Mode = M_SB, "valid: SB");
      --  the train moves (the last sample): no standstill, above the
      --  override limit of 0 km/h; the non leading input is on
      Check (Onboard_Field (4) = 4,
             "valid: MSG_ONBOARD train = non leading only, got"
             & Img (Onboard_Field (4)));
      Input (Odometer, Odometer_Payload (5000, 10, 10, 0, 0, 0, 0));
      EVC_Core.Tick (100);
      Take;
      Check (Onboard_Field (4) = 7,
             "valid: standstill again, got" & Img (Onboard_Field (4)));
      Check_Golden ("valid_inputs");
   end Scenario_Valid_Inputs;

   --  The driver isolates the on-board (4.6.3 [1]): IS from any mode,
   --  with priority over NP -> SB, and nothing leaves IS (4.4.3.1.3)
   procedure Scenario_Isolation is
   begin
      EVC_Core.Initialise;
      Reset_Capture;
      EVC_Core.Tick (100);
      Take;
      Input (DMI, Isolate);
      Check (EVC_Core.Isolation_Requested and then EVC_Core.Mode = M_SB,
             "isolation: latched, applied at the next cycle");
      EVC_Core.Tick (100);
      Take;
      Check (EVC_Core.Mode = M_IS, "isolation: SB -> IS");
      --  the DMI symbol status too (4.2.4.21: no mode symbol in IS)
      Check (Parsed and then Count_Port (JRU) = 3 and then DMI_Mode_Byte = 17,
             "isolation: JRU event and MSG_MODE_LEVEL mode IS (17)");
      Input (DMI, Isolate);
      for I in 1 .. 3 loop
         EVC_Core.Tick (100);
         Take;
      end loop;
      Check (EVC_Core.Mode = M_IS and then DMI_Mode_Byte = 17,
             "isolation: IS stays");
      Check_Golden ("isolation");

      --  isolated before the first cycle: NP -> IS (p1) wins over NP ->
      --  SB (p2)
      EVC_Core.Initialise;
      Input (DMI, Isolate);
      EVC_Core.Tick (100);
      Check (EVC_Core.Mode = M_IS, "isolation: NP -> IS before NP -> SB");
      EVC_Core.Initialise;
      Check (EVC_Core.Mode = M_NP and then not EVC_Core.Isolation_Requested,
             "isolation: only Initialise leaves IS");
   end Scenario_Isolation;

   --  Time: a cycle of 0 ms and cycles of the largest step
   procedure Scenario_Time is
   begin
      EVC_Core.Initialise;
      EVC_Core.Tick (0);
      Check (EVC_Core.Cycle = 1 and then EVC_Core.Time_Ms = 0,
             "time: a cycle of 0 ms is a cycle");
      Check (EVC_Core.Mode = M_SB, "time: SB after a cycle of 0 ms");
      EVC_Core.Tick (Natural'Last);
      EVC_Core.Tick (Natural'Last);
      Check (EVC_Core.Time_Ms = 2 * EVC_Core.Time_Ms_T (Natural'Last),
             "time: two cycles of Natural'Last ms add up");
      for I in 1 .. 10_000 loop
         EVC_Core.Tick (Natural'Last);
         Take;
      end loop;
      Check (EVC_Core.Cycle = 10_003
             and then EVC_Core.Time_Ms
                        = 10_002 * EVC_Core.Time_Ms_T (Natural'Last),
             "time: 10 000 more cycles of Natural'Last ms");
      Check (Parsed and then DMI_Mode_Byte = 1,
             "time: still SB on the DMI");
   end Scenario_Time;

   procedure Scenario_Local_Time is
      package CFG renames EVC_Config;
      use type CFG.Config_T;
      use type ETCS_Variables.NID_C_T;
      --  2026-01-01 and 2026-07-01 00:00:00 UTC, seconds since 2000
      UTC_Jan : constant := 820_540_800;
      UTC_Jul : constant := 836_179_200;
      C   : CFG.Config_T := CFG.Default;
      Img : CFG.Max_Image_T;
      L   : Natural;
      type Case_T is (Winter, Summer, West, No_Zone, No_UTC);
      NID : constant array (Case_T) of ETCS_Variables.NID_C_T :=
        (Winter | Summer | No_UTC => 205, West => 300, No_Zone => 124);
      --  the local time expected after the UTC, minutes
      Offset : constant array (Case_T) of Integer :=
        (Winter => 60, Summer => 120, West => -300, No_Zone | No_UTC => 0);
      Want : Unsigned_64;
   begin
      C.Zones.Count := 2;
      C.Zones.Zones (1) := (First => 200, Last => 210, Offset_Min => 60,
                            Summer => CFG.EU_Summer);
      C.Zones.Zones (2) := (First => 300, Last => 300, Offset_Min => -300,
                            Summer => CFG.No_Summer);
      CFG.Encode_V3 (C, CFG.No_Gamma, Img, L);
      for K in Case_T loop
         EVC_Core.Initialise;
         EVC_Core.Configure (Img (1 .. L));
         EVC_Core.Tick (100);
         Take;
         Start_X;
         Country (1) := NID (K);
         EVC_Core.Set_Mode_For_Test (M_SR, L1);
         Stand_X (100);
         if K /= No_UTC then
            EVC_Core.Set_UTC (if K = Summer then UTC_Jul else UTC_Jan);
         end if;
         Add_Group (Group (1, 50));
         Run_X (10_000);
         Want := Unsigned_64 (EVC_Core.Time_Ms) / 1000;
         if K /= No_UTC then
            Want := Want + (if K = Summer then UTC_Jul else UTC_Jan);
         end if;
         Want := (if Offset (K) >= 0 then Want + Unsigned_64 (Offset (K)) * 60
                  else Want - Unsigned_64 (-Offset (K)) * 60);
         Check (EVC_Core.Configuration = C
                and then EVC_Position.LRBG.Valid
                and then EVC_Position.LRBG.Id.NID_C = NID (K)
                and then EVC_Core.Local_Time = Want,
                "local time, " & Case_T'Image (K) & ": the time of day "
                & "shown is the UTC of the clock and the offset of the "
                & "LRBG's zone (3.18.5.1, 3.18.5.2), got"
                & Unsigned_64'Image (EVC_Core.Local_Time) & " want"
                & Unsigned_64'Image (Want));
      end loop;
      EVC_Core.Initialise;
      EVC_Core.Configure (CFG.Encode (CFG.Default));
      EVC_Core.Tick (100);
      Take;
   end Scenario_Local_Time;

   --  The outbox: nobody takes the outputs, it fills and drops whole
   --  records; small buffers get whole records only
   procedure Scenario_Outbox is
      Small  : Byte_Array (1 .. 20);
      Tiny   : Byte_Array (1 .. 10);
      Offset : Byte_Array (50 .. 149);
      Null_Buffer : Byte_Array (1 .. 0);
      Last   : Natural;
   begin
      EVC_Core.Initialise;
      for I in 1 .. 1_000 loop
         EVC_Core.Tick (100);
      end loop;
      Check (EVC_Outbox.Used <= EVC_Outbox.Capacity
             and then EVC_Outbox.Dropped > 0,
             "outbox: full after 1000 cycles, records dropped:"
             & Img (EVC_Outbox.Dropped));
      Take;
      --  the queue and the TIU command record held beside it when the
      --  queue had no room for it
      Check (Parsed and then Out_Last > EVC_Outbox.Capacity - 36
             and then Out_Last
                      <= EVC_Outbox.Capacity + EVC_Outbox.TIU_Command_Room,
             "outbox: whole records, " & Img (Rec_Count) & " records in"
             & Img (Out_Last) & " bytes");
      --  a buffer of Capacity + TIU_Command_Room bytes takes the queue
      --  and the command record held beside it (EVC_Core.Take_Outputs)
      Check (EVC_Outbox.Used = 0 and then not EVC_Outbox.TIU_Command_Held
             and then Count_Port (TIU) >= 1,
             "outbox: empty after a full take, the TIU command record in"
             & " it");

      EVC_Core.Tick (100);  -- 17 + 19 + 29 + 6 bytes
      EVC_Core.Take_Outputs (Tiny, Last);
      Check (Last = 0, "outbox: no record fits 10 bytes");
      EVC_Core.Take_Outputs (Small, Last);
      Check (Last = 17 and then Small (1) = Port_T'Pos (DMI)
             and then Small (4) = EVC_DMI_Port.MSG_MODE_LEVEL,
             "outbox: 20 bytes take the MSG_MODE_LEVEL record");
      EVC_Core.Take_Outputs (Null_Buffer, Last);
      Check (Last = 0, "outbox: a null buffer takes nothing");
      EVC_Core.Take_Outputs (Offset, Last);
      --  and the juridical messages kept while the outbox was full (the
      --  general message every 5 s, SUBSET-027 4.3.1.1) as they fit
      Check (Last >= 103 and then Offset (53) = EVC_DMI_Port.MSG_ONBOARD
             and then Offset (72) = EVC_DMI_Port.MSG_SPEED_STATE
             and then Offset (98) = Port_T'Pos (TIU)
             and then Offset (101) = 0
             and then (Last = 103 or else Offset (104) = Port_T'Pos (JRU)),
             "outbox: a buffer from index 50 takes the MSG_ONBOARD, the"
             & " MSG_SPEED_STATE and the TIU command records");
      EVC_Core.Take_Outputs (Offset, Last);
      Check (Last = 49 or else Offset (50) = Port_T'Pos (JRU),
             "outbox: then only juridical messages are left");

      --  a host buffer smaller than the first record queued stalls the
      --  queue: no record is taken, nor the command record behind it,
      --  replaced every cycle and never taken (EVC_Core.Take_Outputs: the
      --  platform's watchdog brakes)
      Take;
      for I in 1 .. 3 loop
         EVC_Core.Tick (100);
         EVC_Core.Take_Outputs (Tiny, Last);
         Check (Last = 0 and then EVC_Outbox.TIU_Command_Held
                and then EVC_Outbox.Used > 0,
                "outbox: stalled behind a record over 10 bytes, cycle"
                & Img (I));
      end loop;
      Take;
      Check (Parsed and then Count_Port (TIU) = 1
             and then not EVC_Outbox.TIU_Command_Held,
             "outbox: a buffer of Capacity + TIU_Command_Room takes the "
             & "queue and the one command record held");
   end Scenario_Outbox;

   --  Enter_Failure: silent until Initialise
   procedure Scenario_Failure is
   begin
      EVC_Core.Initialise;
      for I in 1 .. 3 loop
         EVC_Core.Tick (100);
      end loop;
      Check (EVC_Outbox.Used > 0, "failure: outputs pending");
      EVC_Core.Enter_Failure;
      Check (EVC_Core.Failed and then EVC_Core.Mode = M_SF,
             "failure: failed, mode SF (SB -> SF, 4.6.3 [13])");
      Take;
      --  4.4.5.1.2: the failed on-board commands the emergency brake as
      --  far as it can: the pending outputs are dropped but the juridical
      --  records (SUBSET-027 4.3.1.1), and one TIU command record is left
      --  after them, the emergency brake for the failure
      Check (Parsed and then Rec_Count >= 1
             and then Count_Port (JRU) = Rec_Count - 1
             and then Recs (Rec_Count).Port = TIU
             and then Rec_Length (Rec_Count) = TIU_Output_Length
             and then Out_Buf (Recs (Rec_Count).First .. Recs (Rec_Count).Last)
                        = TIU_Output (TIU_EBC, TIU_Reason_Failure),
             "failure: the pending outputs dropped but the JRU records, "
             & "the emergency brake record left after them,"
             & Img (Rec_Count) & " records");
      --  a driver's request other than the isolation (4.6.2 SF to IS [1],
      --  Scenario_Isolation_In_Failure) and a train input
      Input (DMI, Frame (EVC_DMI_Port.MSG_DRIVER_ACTION, (1, 0, 0)));
      Input (TIU, (5, 1));
      for I in 1 .. 10 loop
         EVC_Core.Tick (100);
         Take;
         Check (Out_Last = 0, "failure: silent in cycle" & Img (I));
      end loop;
      Check (EVC_Core.Cycle = 3 and then EVC_Core.Mode = M_SF
             and then EVC_Core.Accepted (DMI) = 0
             and then EVC_Core.Accepted (TIU) = 0,
             "failure: inputs and time are ignored");
      EVC_Core.Enter_Failure;
      Check (EVC_Core.Failed, "failure: a second failure changes nothing");

      EVC_Core.Initialise;
      Check (not EVC_Core.Failed and then EVC_Core.Mode = M_NP,
             "failure: Initialise restarts");
      EVC_Core.Tick (100);
      Take;
      Check (Parsed and then DMI_Mode_Byte = 1, "failure: SB after restart");

      --  isolated, the on-board stays in IS (no transition IS -> SF)
      Input (DMI, Isolate);
      EVC_Core.Tick (100);
      Take;
      EVC_Core.Enter_Failure;
      Check (EVC_Core.Mode = M_IS, "failure: in IS the mode stays IS");
      --  4.4.3.1.1: isolated from the brakes, the on-board commands none
      Take;
      Check (Parsed and then Rec_Count = 0,
             "failure: in IS no TIU command record is left,"
             & Img (Rec_Count) & " records");
      EVC_Core.Initialise;
   end Scenario_Failure;

   --  The whole chain: EVC_Core's DMI port into DMI_Core, against the
   --  picture EVC_Mock draws at start. Both run five cycles of 100 ms,
   --  the DMI's Tick after the EVC's, as dmi_test Scenario_Mission does
   --  before its golden "mission_sb" (the Driver ID window of Table 49
   --  S1 over the SB default window).
   --
   --  The mock sends much more every step (speed, status, track
   --  conditions, VBC list, system version, ATO, bench messages). The
   --  on-board sends MSG_MODE_LEVEL and MSG_ONBOARD only, and that is
   --  enough for this picture, with one difference, a decision: E1. The
   --  mock reports its radio connection as up from the start (MSG_STATUS
   --  radio 1, ST03 in E1, DMI 8.4.1); the on-board has no session with
   --  an RBC in SB after power-up and shows no symbol. Every pixel
   --  outside E1 must be the same, and the DMI must hold "no connection".
   procedure Scenario_End_To_End is
      use type General_Parameters.Color;
      use type DMI_Status.Radio_T;

      Outbox : Stream_Element_Array (1 .. DMI_Core.Outbox_Size);
      O_Last : Stream_Element_Offset;
      Frames : Natural := 0;

      subtype X_T is Natural range 0 .. 639;
      subtype Y_T is Natural range 0 .. 479;
      type Frame_T is array (X_T, Y_T) of General_Parameters.Color;
      Mock_Frame : Frame_T;

      procedure Emit (The_Type : DMI_Protocol.Msg_Type_T;
                      Payload  : Stream_Element_Array) is
      begin
         DMI_Core.Handle_Message (The_Type, Payload);
      end Emit;

      procedure Feed_DMI is
      begin
         Take;
         if not Parsed then
            Check (False, "end to end: whole records");
            return;
         end if;
         for I in 1 .. Rec_Count loop
            if Recs (I).Port = DMI and then Rec_Length (I) >= 5 then
               declare
                  First   : constant Natural := Recs (I).First;
                  Payload : Stream_Element_Array
                    (1 .. Stream_Element_Offset (Rec_Length (I) - 5));
               begin
                  for K in Payload'Range loop
                     Payload (K) := Stream_Element
                       (Out_Buf (First + 4 + Natural (K)));
                  end loop;
                  DMI_Core.Handle_Message
                    (DMI_Protocol.Msg_Type_T (Out_Buf (First)), Payload);
                  Frames := Frames + 1;
               end;
            end if;
         end loop;
      end Feed_DMI;

      --  The frames of type T in the records of the last Feed_DMI
      function Sent_To_DMI (T : DMI_Protocol.Msg_Type_T) return Natural is
         use type DMI_Protocol.Msg_Type_T;
         N : Natural := 0;
      begin
         for I in 1 .. Rec_Count loop
            if Recs (I).Port = DMI and then Rec_Length (I) >= 5
              and then DMI_Protocol.Msg_Type_T (Out_Buf (Recs (I).First)) = T
            then
               N := N + 1;
            end if;
         end loop;
         return N;
      end Sent_To_DMI;

      --  What the DMI sends goes back to the on-board, frame by frame
      procedure Pump_To_EVC is
         Pos : Stream_Element_Offset := Outbox'First;
         Len : Stream_Element_Offset;
      begin
         DMI_Core.Take_Outbox (Outbox, O_Last, With_Sounds => False);
         while O_Last - Pos + 1 >= 5 loop
            Len := 5 + Stream_Element_Offset (Outbox (Pos + 1))
                   + 256 * Stream_Element_Offset (Outbox (Pos + 2));
            exit when Pos + Len - 1 > O_Last;
            declare
               Bytes : Byte_Array (1 .. Natural (Len));
            begin
               for K in Bytes'Range loop
                  Bytes (K) :=
                    Byte (Outbox (Pos + Stream_Element_Offset (K) - 1));
               end loop;
               EVC_Core.Handle_Input (DMI, Bytes);
            end;
            Pos := Pos + Len;
         end loop;
      end Pump_To_EVC;

      Golden  : constant String := DMI_Golden_Dir & "mission_sb.sha256";
      Timeout : constant Natural := General_Parameters.EVC_Link_Timeout_Ms;
      E1      : constant Display.Area_T :=
        Display.Get_Sub_Area_With_Relative_Position (Display.E1);
      E       : constant Display.Area_T := Display.Get_Area (Display.E);
      E1_X    : constant Natural := E.Position.X + E1.Position.X;
      E1_Y    : constant Natural := E.Position.Y + E1.Position.Y;
      Outside : Natural := 0;
      Inside  : Natural := 0;
   begin
      --  1. EVC_Mock, as dmi_test runs it (whose Reset also turns the
      --     link supervision off)
      DMI_Core.Initialise;
      General_Parameters.EVC_Link_Timeout_Ms := 0;
      EVC_Mock.Reset;
      for I in 1 .. 5 loop
         EVC_Driver.Auto_Drive;
         EVC_Mock.Step (0.1, Emit'Unrestricted_Access);
         DMI_Core.Tick (100);
      end loop;
      DMI_Core.Render;
      General_Parameters.EVC_Link_Timeout_Ms := Timeout;
      if not Ada.Directories.Exists (Golden) then
         Check (False, "end to end: DMI golden missing: " & Golden);
      else
         Check (Read_Line (Golden) = Display.Screen.Files.Digest,
                "end to end: EVC_Mock draws mission_sb as recorded");
      end if;
      for X in X_T loop
         for Y in Y_T loop
            Mock_Frame (X, Y) := Display.Screen.Get_Pixel (X, Y);
         end loop;
      end loop;

      --  2. the on-board, the link supervised; the desk of cab A open
      --  (phase E4: the start of mission is engaged with a desk open,
      --  5.4.3.2 S0, which EVC_Mock takes for granted)
      DMI_Core.Initialise;
      EVC_Core.Initialise;
      EVC_Core.Handle_Input (TIU, (1, 1));
      --  the DMI's first frame, MSG_DMI_HELLO, before the first cycle
      Pump_To_EVC;
      for I in 1 .. 5 loop
         EVC_Core.Tick (100);
         Feed_DMI;
         DMI_Core.Tick (100);
         Pump_To_EVC;
      end loop;
      DMI_Core.Render;
      --  the hello's answer in the first cycle included: MSG_STATUS,
      --  MSG_TRACK_COND and MSG_VBC_LIST (both empty); MSG_LANGUAGE,
      --  none selected
      Check (Frames = 22,
             "end to end: the frames of five cycles reach the DMI, frames"
             & Img (Frames));
      Check (not DMI_Core.EVC_Link_Lost, "end to end: the DMI hears the EVC");
      Check (EVC_Core.Rejected (DMI) = 0,
             "end to end: the on-board accepts what the DMI sends");
      Check_Digest ("end_to_end_sb", Display.Screen.Files.Digest);

      for X in X_T loop
         for Y in Y_T loop
            if Display.Screen.Get_Pixel (X, Y) /= Mock_Frame (X, Y) then
               if X in E1_X .. E1_X + E1.Width - 1
                 and then Y in E1_Y .. E1_Y + E1.Height - 1
               then
                  Inside := Inside + 1;
               else
                  Outside := Outside + 1;
               end if;
            end if;
         end loop;
      end loop;
      Check (Outside = 0,
             "end to end: the picture of the mock outside E1, pixels"
             & " different:" & Img (Outside));
      Check (Inside > 0
             and then DMI_Status.Radio = DMI_Status.No_Connection,
             "end to end: E1 differs, no radio connection (" & Img (Inside)
             & " pixels of ST03)");
      if Ada.Environment_Variables.Exists ("DUMP") then
         Ada.Directories.Create_Path (Golden_Dir);
         Display.Screen.Files.Dump (Golden_Dir & "end_to_end_sb.actual");
      end if;

      --  3. the DMI restarted while the on-board runs: its hello makes
      --  the on-board send again what it sends once or at a change (the
      --  train types, the stored values, the system version)
      DMI_Core.Initialise;
      Check (DMI_Train_Types.Count = 0
             and then not DMI_Driver_Data.Onboard_Values_Known,
             "DMI restart: no train types, no stored values");
      Pump_To_EVC;
      Frames := 0;
      EVC_Core.Tick (100);
      Feed_DMI;
      DMI_Core.Tick (100);
      Check (DMI_Train_Types.Count = 2
             and then DMI_Driver_Data.Onboard_Long_Known,
             "DMI restart: MSG_TRAIN_TYPES and MSG_STORED_VALUES sent "
             & "again after MSG_DMI_HELLO, frames" & Img (Frames));
      --  and the status frame, the track conditions and the VBC list,
      --  sent at a change only, in that cycle and not in the next
      Check (Sent_To_DMI (DMI_Protocol.MSG_STATUS) = 1
             and then Sent_To_DMI (DMI_Protocol.MSG_TRACK_COND) = 1
             and then Sent_To_DMI (DMI_Protocol.MSG_VBC_LIST) = 1
             and then Sent_To_DMI (DMI_Protocol.MSG_SYSTEM_VERSION) = 1,
             "DMI restart: MSG_STATUS, MSG_TRACK_COND, MSG_VBC_LIST and "
             & "MSG_SYSTEM_VERSION sent again after MSG_DMI_HELLO");
      EVC_Core.Tick (100);
      Feed_DMI;
      Check (Sent_To_DMI (DMI_Protocol.MSG_STATUS) = 0
             and then Sent_To_DMI (DMI_Protocol.MSG_TRACK_COND) = 0
             and then Sent_To_DMI (DMI_Protocol.MSG_VBC_LIST) = 0
             and then Sent_To_DMI (DMI_Protocol.MSG_TRAIN_TYPES) = 0,
             "DMI restart: once only, not in the next cycle");
   end Scenario_End_To_End;

   --  The TIU command record in a full outbox (3.14.1, 4.4.5.1.2): the
   --  room left smaller than the record, the emergency brake commanded
   --  is still queued, and a later command replaces it until taken
   procedure Scenario_Outbox_TIU_Command is
      Last   : Natural;
      Found  : Natural := 0;
      Commands : Byte := 0;
      Pos    : Natural := 0;
   begin
      EVC_Core.Initialise;
      --  records of 4 bytes until one is dropped: less than 4 bytes left
      while EVC_Outbox.Dropped = 0 loop
         EVC_Outbox.Put (DMI, (1 => 0));
      end loop;
      Check (EVC_Outbox.Used > EVC_Outbox.Capacity - 4,
             "outbox TIU: full," & Img (EVC_Outbox.Used) & " bytes");
      EVC_Outbox.Put_TIU_Command (TIU_Output (TIU_EBC, TIU_Reason_Failure));
      EVC_Outbox.Put_TIU_Command
        (TIU_Output (TIU_EBC or TIU_SBC, TIU_Reason_Failure));
      for I in 1 .. 2 loop
         EVC_Outbox.Take (Out_Buf, Last);
         Pos := 0;
         while Pos + 3 <= Last loop
            if Out_Buf (Pos + 1) = Port_T'Pos (TIU) then
               Found := Found + 1;
               Commands := Out_Buf (Pos + 4);
            end if;
            Pos := Pos + 3 + Natural (Out_Buf (Pos + 2))
                   + 256 * Natural (Out_Buf (Pos + 3));
         end loop;
      end loop;
      Check (Found = 1 and then Commands = (TIU_EBC or TIU_SBC),
             "outbox TIU: the command record kept in the full outbox, the "
             & "later one in force:" & Img (Found) & " records, commands"
             & Img (Natural (Commands)));
      Check (EVC_Outbox.Used = 0, "outbox TIU: all taken");
   end Scenario_Outbox_TIU_Command;

   --  4.4.5.1.2 with the platform's watchdog (EVC_Ports, the TIU output):
   --  in Stand By at standstill nothing is commanded, and every cycle
   --  still gives one TIU command record, the zero command; a silent
   --  TIU port means a failed on-board
   procedure Scenario_TIU_Heartbeat is
      Found : Natural;
      Quiet : Natural := 0;
   begin
      EVC_Core.Initialise;
      for C in 1 .. 5 loop
         EVC_Core.Tick (100);
         Take;
         Found := 0;
         for I in 1 .. Rec_Count loop
            if Recs (I).Port = TIU
              and then Rec_Length (I) = TIU_Output_Length
              and then Byte_At (I, 1) /= Natural (TIU_TC_Tag)
            then
               Found := Found + 1;
               if Byte_At (I, 1) = 0 and then Byte_At (I, 2) = 0
                 and then Byte_At (I, 3) = 0
               then
                  Quiet := Quiet + 1;
               end if;
            end if;
         end loop;
         Check (Parsed and then Found = 1,
                "TIU heartbeat: one command record in cycle" & Img (C)
                & ", found" & Img (Found));
      end loop;
      Check (EVC_Core.Mode = M_SB and then Quiet = 5,
             "TIU heartbeat: the zero command in each of the 5 quiet "
             & "cycles of SB, found" & Img (Quiet));
      EVC_Core.Initialise;
   end Scenario_TIU_Heartbeat;

   --  3.13.2: the speed and distance monitoring, the procedures, the mode
   --  machine and the outputs of a cycle read the snapshot the cycle took
   --  after the stored information was evaluated (EVC_Core.Monitoring.
   --  Take_Snapshot, once a cycle); nothing later in the cycle changes
   --  the stored information's snapshot, so the copy equals it at the
   --  cycle's end, in the cycles with a mode change too (Enter_Mode)
   procedure Scenario_Snapshot_Once is
   begin
      Check (Snapshot_Cycles >= 1000 and then Snapshot_Changes >= 10,
             "snapshot once: the cycles of the scenarios," & Img
               (Snapshot_Cycles) & ", with a mode change," & Img
               (Snapshot_Changes));
      Check (Snapshot_Stale = 0,
             "snapshot once: the snapshot read is the stored "
             & "information's at the cycle's end, stale in"
             & Img (Snapshot_Stale) & " cycles");
      --  a cycle of its own, from a start of mission: SB, then the
      --  stored information evaluated and read once
      EVC_Core.Initialise;
      Snapshot_Stale := 0;
      Cycle;
      Check (Snapshot_Stale = 0,
             "snapshot once: after the first cycle of a power-up");
      EVC_Core.Initialise;
   end Scenario_Snapshot_Once;

end EVC_Test_Core;
