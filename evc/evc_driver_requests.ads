--  ETCS on-board (EVC)
--  The driver's requests and entries from the DMI: MSG_DRIVER_ACTION and
--  MSG_DRIVER_DATA (common/dmi_protocol.ads) decoded into queries named
--  after the actions of the DMI (doc/EVC-PLAN.md §10).
--
--  Like the other inputs of the core, a frame is latched when it
--  arrives (Receive, from EVC_Core.Handle_Input, any number between two
--  cycles) and taken at the first step of the next cycle (Take, from
--  EVC_Core.Read_Ports): every query answers for the frames latched
--  before the last Take, and only for those. Several frames of the
--  same action in one cycle are one request (Selected), with the
--  argument of the last one; several entries of the same data, the
--  last one.
--
--  The package decodes, it does not judge: whether a request is
--  possible in the mode, at the speed and with the data of the cycle is
--  for the unit that acts on it (the start of mission and the levels of
--  EVC_Mission and EVC_Levels, the conditions of 4.6.3). It only checks
--  the shape of what it keeps: a MSG_DRIVER_DATA of a length its kind
--  does not have is ignored (and counted, Ignored), as is an action code
--  above 24 or an acknowledgement of an unknown kind. The ranges of the
--  values (A.3.11, 7.5) are checked by the unit that uses them.
--
--  The queries named after the actions serve the modes and the levels
--  (EVC_Mission, EVC_Levels, the conditions of 4.6.3) and the procedures
--  (EVC_Procedures, EVC_Text_Messages), one query per action: an
--  acknowledgement of kind "mode change" is the start of mission's
--  (the mode proposed, 5.4.3.2) or the procedures' (the request of
--  5.7, 5.9, 5.11, 5.13, 5.19), whichever is displayed. The text
--  messages acknowledged in a cycle are all kept (Text_Ack, up to
--  Max_Text_Acks: the DMI sends one per press), not only the last.

pragma Unevaluated_Use_Of_Old (Allow);

with EVC_Bytes;  use EVC_Bytes;
with Interfaces; use Interfaces;

--  @req 5.18.8.2, 5.22.2.1, 5.22.2.2, 5.4.5.3 l)
package EVC_Driver_Requests
  with SPARK_Mode => On,
       Abstract_State => State,
       Initializes => State
is

   --  MSG_DRIVER_ACTION, action u8 (its position here is its code)
   type Action_T is
     (TAF_Yes,               --  0 track ahead free confirmed
      Speed_Toggle,          --  1
      Acknowledge,           --  2 (DMI 5.4.1, see Ack_Kind_T)
      Tunnel_Toggle,         --  3
      Geo_Toggle,            --  4
      Start,                 --  5 start of mission (5.4.3.2 S20)
      Override,              --  6 override (5.8)
      Shunting,              --  7 shunting (5.6)
      Exit_Shunting,         --  8 exit of shunting (4.6.3 [19])
      Adhesion,              --  9 arg 0 / 1 (3.18.4.6)
      Train_Integrity,       -- 10
      Level,                 -- 11 arg: the level code of the DMI
      Non_Leading,           -- 12 (4.6.3 [46])
      ATO_Engage,            -- 13
      Skip_Stopping_Point,   -- 14
      ATO_Selector,          -- 15
      Main_Window_Button,    -- 16
      Supervised_Manoeuvre,  -- 17 arg 0 initiate, 1 continue, 2 exit
      BMM_Inhibition,        -- 18 arg 0 inhibit, 1 revoke (5.22)
      Maintain_Shunting,     -- 19 (4.4.20.1.5)
      Isolate,               -- 20 (4.6.3 [1])
      Train_Data_Entry,      -- 21 'Train data' selected (5.4.3.2 D2/S3,
                             --    SUBSET-027 4.2.4.11 "Train Data Entry
                             --    requested"): recorded; begins the
                             --    entry of 3.18.3.3.1 (EVC_Mission)
      Train_Data_Left,       -- 22 Train data window left (3.18.3.3.1)
      SR_Data_Entry,         -- 23 SR data window opened (4.4.11.1.5.1)
      SR_Data_Left);         -- 24 SR data window left (4.4.11.1.5.1)

   --  The kind of an acknowledgement (DMI_Ack.Ack_Kind_T, the arg of
   --  action 2)
   type Ack_Kind_T is
     (Level_Transition,      -- 0
      Mode_Change,           -- 1
      Fixed_Text,            -- 2
      Plain_Text,            -- 3
      System_Status,         -- 4
      Brake_Release,         -- 5
      NTC_Text);             -- 6

   --  MSG_DRIVER_DATA, kind u8 (its position here is its code)
   type Data_Kind_T is
     (Driver_ID,             --  0 len u8, Latin-1
      Train_Running_Number,  --  1 len u8, Latin-1
      Train_Data,            --  2 the seven items of DMI Table 40
      SR_Data,               --  3 speed u16 km/h, distance u16 m
      GSMR_Network,          --  4 len u8, Latin-1
      RBC_Data,              --  5 23 bytes
      Radio_Network_Type,    --  6 type u8
      One_Radio_System,      --  7 choice u8
      Set_VBC,               --  8 code u32
      Remove_VBC,            --  9 code u32
      Language);             -- 10 two letters

   --  A text the driver entered (driver ID, train running number, GSM-R
   --  network): Latin-1 bytes. DMI 11.3.3 and 11.3.8: at most 16
   --  characters; a longer entry is ignored.
   Max_Text : constant := 16;
   subtype Text_Length_T is Natural range 0 .. Max_Text;
   type Text_Bytes_T is array (1 .. Max_Text) of Byte;
   type Text_T is record
      Length : Text_Length_T := 0;
      Chars  : Text_Bytes_T := (others => 0);
   end record;

   --  The Train Data the driver validated (DMI Table 40, the flexible
   --  entry, or the train type of the fixed entry, 11.3.9.6 a), as the
   --  DMI sends them: no value is 16#FF# (16#0000# for the other
   --  international categories); Type_Index the train type chosen (1 ..
   --  the count of MSG_TRAIN_TYPES), 0 the data entered item by item
   type Train_Entry_T is record
      Length_M         : Unsigned_16 := 0;   -- L_TRAIN, m
      Brake_Percentage : Unsigned_16 := 0;   -- %
      Max_Speed_Kmh    : Unsigned_16 := 0;   -- V_MAXTRAIN, km/h
      Cant_Deficiency  : Byte := 16#FF#;     -- NC_CDTRAIN
      Other_Categories : Unsigned_16 := 0;   -- NC_TRAIN bits
      Axle_Load        : Byte := 16#FF#;     -- M_AXLELOADCAT
      Airtight         : Byte := 16#FF#;     -- M_AIRTIGHT
      Loading_Gauge    : Byte := 16#FF#;     -- M_LOADINGGAUGE
      Type_Index       : Byte := 0;
   end record;

   --  The SR speed limit (km/h) and distance (m) the driver entered
   --  (4.4.11.1.5)
   type SR_Entry_T is record
      Speed_Kmh  : Unsigned_16 := 0;
      Distance_M : Unsigned_16 := 0;
   end record;

   type Bytes_23_T is array (1 .. 23) of Byte;

   --  The requests of the cycle (taken at the last Take)

   --  The driver selected the action A
   function Selected (A : Action_T) return Boolean
     with Global => State;
   --  Its argument (the last one of the cycle; 0 when not selected)
   function Argument (A : Action_T) return Unsigned_16
     with Global => State;

   --  The driver acknowledged a request of kind K, with the id of its
   --  text message (the last of the cycle; 0 for the other kinds)
   function Acknowledged (K : Ack_Kind_T) return Boolean
     with Global => State;
   function Ack_Id (K : Ack_Kind_T) return Unsigned_16
     with Global => State;

   --  The driver entered data of kind K
   function Entered (K : Data_Kind_T) return Boolean
     with Global => State;

   function Driver_ID return Text_T
     with Global => State;
   function Train_Running_Number return Text_T
     with Global => State;
   function GSMR_Network return Text_T
     with Global => State;
   function Train_Data return Train_Entry_T
     with Global => State;
   function SR_Data return SR_Entry_T
     with Global => State;
   --  RBC data (23 bytes), radio network type, one radio system, VBC
   --  code, language: the bytes after the kind, as they came
   function RBC_Data return Bytes_23_T
     with Global => State;
   function Data_Byte (K : Data_Kind_T) return Byte
     with Global => State;
   function VBC_Code (K : Data_Kind_T) return Unsigned_32
     with Global => State;

   --  The frames latched since the last Take that asked to isolate the
   --  on-board (EVC_Core.Isolation_Requested)
   function Isolation_Latched return Boolean
     with Global => State;

   --  The MSG_DRIVER_DATA frames of a shape their kind does not have,
   --  since Clear (saturating)
   function Ignored return Natural
     with Global => State;

   --  Named after the DMI actions
   function Isolation_Selected return Boolean is (Selected (Isolate))
     with Global => State;
   --  @req 3.8.2.3.1
   function Start_Selected return Boolean is (Selected (Start))
     with Global => State;
   function Non_Leading_Selected return Boolean is (Selected (Non_Leading))
     with Global => State;
   function Level_Selected return Boolean is (Selected (Level))
     with Global => State;
   --  The level code of the DMI (2 level 0, 3 NTC, 4 level 1, 5 level 2)
   function Selected_Level_Code return Unsigned_16 is (Argument (Level))
     with Global => State;
   function Mode_Acknowledged return Boolean is
     (Acknowledged (Mode_Change))
     with Global => State;
   function Level_Acknowledged return Boolean is
     (Acknowledged (Level_Transition))
     with Global => State;
   function Brake_Release_Acknowledged return Boolean is
     (Acknowledged (Brake_Release))
     with Global => State;
   function Maintain_Shunting_Selected return Boolean is
     (Selected (Maintain_Shunting))
     with Global => State;
   --  the procedures (5.6, 5.8, 5.21, 5.22, 5.18.8)
   --  @req 5.8.2.3
   function Override_Selected return Boolean is (Selected (Override))
     with Global => State;
   --  @req 5.6.2.2 E015
   function Shunting_Selected return Boolean is (Selected (Shunting))
     with Global => State;
   function Exit_Shunting_Selected return Boolean is
     (Selected (Exit_Shunting))
     with Global => State;
   --  action 17 with arg 2, "Exit SM" (4.6.3 [82])
   function Exit_SM_Selected return Boolean is
     (Selected (Supervised_Manoeuvre)
      and then Argument (Supervised_Manoeuvre) = 2)
     with Global => State;
   --  action 17 with arg 0 or 1, "Initiate SM" / "Continue in SM" (5.21.2.2
   --  E015)
   --  @req 5.21.2.2 S0
   function SM_Selected return Boolean is
     (Selected (Supervised_Manoeuvre)
      and then Argument (Supervised_Manoeuvre) in 0 | 1)
     with Global => State;
   --  action 18 with arg 0 (5.22.2) and arg 1 (5.22.5.1 c)
   function BMM_Inhibition_Selected return Boolean is
     (Selected (BMM_Inhibition) and then Argument (BMM_Inhibition) = 0)
     with Global => State;
   function BMM_Revoke_Selected return Boolean is
     (Selected (BMM_Inhibition) and then Argument (BMM_Inhibition) = 1)
     with Global => State;
   function Tunnel_Toggle_Selected return Boolean is
     (Selected (Tunnel_Toggle))
     with Global => State;

   --  The text messages acknowledged in the cycle (kinds 2 and 3, fixed
   --  and plain text: the ids of MSG_TEXT), in their order
   Max_Text_Acks : constant := 8;
   function Text_Ack_Count return Natural
     with Global => State,
          Post => Text_Ack_Count'Result <= Max_Text_Acks;
   function Text_Ack (I : Positive) return Unsigned_16
     with Global => State,
          Pre => I <= Text_Ack_Count;
   function Text_Acknowledged (Id : Unsigned_16) return Boolean
     with Global => State;

   --  The system status messages the DMI ended by itself in the cycle
   --  (MSG_STATUS_ENDED: its 30 s timers, a mode change, a button of the
   --  Main window), their catalogue entries in their order; more than
   --  Max_Status_Ends in one cycle are dropped
   Max_Status_Ends : constant := 16;
   function Status_End_Count return Natural
     with Global => State,
          Post => Status_End_Count'Result <= Max_Status_Ends;
   function Status_End (I : Positive) return Byte
     with Global => State,
          Pre => I <= Status_End_Count;

   --  The sounds the DMI started in the cycle (MSG_SOUND: 1 Sinfo, 2 S1,
   --  3 S2 started, 4 S2 stopped), each as DMI_SOUND_STATUS of SUBSET-027
   --  4.2.4.22 at its start: bit 1 Sinfo, bit 2 S1, bit 4 S2, with S2's
   --  bit also while S2 plays from its start to its stop. A stop and a
   --  click (0) start none of the three: no entry; more than Max_Sounds
   --  in one cycle are dropped
   Max_Sounds : constant := 16;
   function Sound_Count return Natural
     with Global => State,
          Post => Sound_Count'Result <= Max_Sounds;
   function Sound_Status (I : Positive) return Byte
     with Global => State,
          Pre  => I <= Sound_Count,
          Post => Sound_Status'Result <= 7;

   --  Operations

   --  Power-up: nothing latched, nothing taken
   procedure Clear
     with Global => (Output => State),
          Post => not Isolation_Latched
                  and then (for all A in Action_T => not Selected (A))
                  and then (for all K in Ack_Kind_T => not Acknowledged (K))
                  and then (for all K in Data_Kind_T => not Entered (K))
                  and then Text_Ack_Count = 0;

   --  One frame of the DMI port (any frame: what is not a well formed
   --  MSG_DRIVER_ACTION, MSG_DRIVER_DATA or MSG_STATUS_ENDED changes
   --  nothing), latched for
   --  the next Take
   procedure Receive (Frame : Byte_Array)
     with Global => (In_Out => State),
          Post => (if Isolation_Latched'Old then Isolation_Latched);

   --  One frame of the DMI port to a failed on-board: a well formed
   --  MSG_DRIVER_ACTION Isolate (4.6.3 [1]) is latched (Taken), any other
   --  frame changes nothing
   --  @req 4.6.3 Table
   procedure Receive_Isolation (Frame : Byte_Array; Taken : out Boolean)
     with Global => (In_Out => State),
          Post => Isolation_Latched = (Isolation_Latched'Old or else Taken);

   --  The first step of a cycle: the latched frames become the requests
   --  of the cycle, the latch is emptied
   procedure Take
     with Global => (In_Out => State),
          Post => Isolation_Selected = Isolation_Latched'Old
                  and then not Isolation_Latched;

   --  The driver's level selection of the cycle refused, before any step
   --  reads it (5.4.5.3 e): the level re-entered only at S10 and S20,
   --  EVC_Mission.Level_Entry_Refused); the other requests kept
   procedure Refuse_Level
     with Global => (In_Out => State),
          Post => not Level_Selected
                  and then Isolation_Selected = Isolation_Selected'Old
                  and then Isolation_Latched = Isolation_Latched'Old;

   --  The driver's interaction of the cycle refused, before any step
   --  reads it (the desk closed in SB or TR, 4.4.7.1.4, 4.4.13.1.6): no
   --  action, acknowledgement or entry left; what the DMI reports by
   --  itself (a status message it ended, the sounds it played) kept, it
   --  being no interaction of the driver
   procedure Refuse_Driver
     with Global => (In_Out => State),
          Post => (for all A in Action_T => not Selected (A))
                  and then (for all K in Ack_Kind_T => not Acknowledged (K))
                  and then (for all K in Data_Kind_T => not Entered (K))
                  and then Text_Ack_Count = 0
                  and then Isolation_Latched = Isolation_Latched'Old
                  and then Sound_Count = Sound_Count'Old
                  and then Status_End_Count = Status_End_Count'Old;

end EVC_Driver_Requests;
