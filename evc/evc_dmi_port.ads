--  ETCS on-board (EVC)
--  The DMI port: frames of the DMI protocol v2.
--
--  The protocol is defined in common/dmi_protocol.ads, which the DMI and
--  the simulators use. That package works on Ada.Streams and is not
--  SPARK, so the on-board keeps common/ out and frames the few messages
--  it exchanges here, byte by byte. The constants below repeat those of
--  DMI_Protocol; evc_test checks that they are equal.
--
--  A frame is: type u8, length u32 (little endian, the payload length),
--  payload. On the DMI port one input or one output is one frame.
--
--  Inputs the on-board accepts (Valid_Input_Frame):
--    MSG_DRIVER_ACTION with the Driver_Action_Length payload (any action
--      but 2) or the Driver_Ack_Length payload (action 2 only);
--    MSG_DRIVER_DATA with a payload of at least one byte (the kind).
--  Every other frame, and a frame whose length field does not match its
--  size, is rejected.
--
--  Outputs: MSG_MODE_LEVEL and MSG_ONBOARD, every cycle; MSG_STATUS
--  (the geographical position of SUBSET-026 3.6.6, the supervision, the
--  indications); the planning, the track conditions, MSG_SPEED_STATE and
--  the other frames below.

with EVC_Bytes; use EVC_Bytes;
with EVC_Modes; use EVC_Modes;
with Interfaces; use Interfaces;

package EVC_DMI_Port
  with SPARK_Mode => On, Pure
is

   Header_Length    : constant := 5;
   Max_Frame_Length : constant := 512;

   --  EVC -> DMI
   MSG_MODE_LEVEL    : constant Byte := 16#02#;
   MSG_STATUS        : constant Byte := 16#07#;
   MSG_ONBOARD       : constant Byte := 16#0A#;
   Mode_Level_Length : constant := 9;
   Status_Length     : constant := 23;
   Onboard_Length    : constant := 11;

   --  DMI -> EVC
   MSG_DRIVER_ACTION    : constant Byte := 16#40#;
   MSG_DRIVER_DATA      : constant Byte := 16#41#;
   Driver_Action_Length : constant := 3;
   Driver_Ack_Length    : constant := 5;
   --  The DMI ended a system status message by itself: entry u8
   MSG_STATUS_ENDED     : constant Byte := 16#42#;
   Status_Ended_Length  : constant := 1;
   --  The DMI (re)started (common/dmi_protocol.ads): no payload
   MSG_DMI_HELLO        : constant Byte := 16#43#;
   --  The DMI started or stopped a sound (common/dmi_protocol.ads): sound
   --  u8, 0 .. 4; the record 22 of SUBSET-027 is written from it
   MSG_SOUND            : constant Byte := 16#61#;
   Sound_Length         : constant := 1;

   --  Driver actions (MSG_DRIVER_ACTION) the on-board uses
   Action_Ack     : constant Byte := 2;
   --  the driver isolates the on-board: SUBSET-026 4.6.3 condition [1]
   Action_Isolate : constant Byte := 20;

   function Valid_Input_Frame (Frame : Byte_Array) return Boolean is
     (Frame'Length in Header_Length .. Max_Frame_Length
      and then Get_U32 (Frame, Frame'First + 1)
                 = Unsigned_32 (Frame'Length - Header_Length)
      and then
        (case Frame (Frame'First) is
            when MSG_DRIVER_ACTION =>
              (Frame'Length = Header_Length + Driver_Action_Length
               and then Frame (Frame'First + Header_Length) /= Action_Ack)
              or else
              (Frame'Length = Header_Length + Driver_Ack_Length
               and then Frame (Frame'First + Header_Length) = Action_Ack),
            when MSG_DRIVER_DATA =>
               Frame'Length > Header_Length,
            when MSG_STATUS_ENDED =>
               Frame'Length = Header_Length + Status_Ended_Length,
            when MSG_DMI_HELLO =>
               Frame'Length = Header_Length,
            when MSG_SOUND =>
               Frame'Length = Header_Length + Sound_Length
               and then Frame (Frame'First + Header_Length) <= 4,
            when others => False));

   function Is_DMI_Hello (Frame : Byte_Array) return Boolean is
     (Frame'Length = Header_Length
      and then Frame (Frame'First) = MSG_DMI_HELLO);

   function Is_Driver_Action (Frame : Byte_Array) return Boolean is
     (Frame'Length > Header_Length
      and then Frame (Frame'First) = MSG_DRIVER_ACTION);

   --  The action code of a valid MSG_DRIVER_ACTION frame
   function Driver_Action (Frame : Byte_Array) return Byte is
     (Frame (Frame'First + Header_Length))
     with Pre => Valid_Input_Frame (Frame) and then Is_Driver_Action (Frame);

   --  Outputs

   --  The code of a mode on the wire: its position in DMI 13.3 Table 60
   --  (dmi/supplementary_driving_info.ads). Passive Shunting has none:
   --  the desks are closed in M_PS and the DMI shows nothing.
   function Has_Mode_Code (Mode : Mode_T) return Boolean is (Mode /= M_PS);

   function Mode_Code (Mode : Mode_T) return Byte is
     (case Mode is
         when M_NP => 0,  when M_SB => 1,  when M_FS => 2,  when M_AD => 3,
         when M_SM => 4,  when M_LS => 5,  when M_OS => 6,  when M_SR => 7,
         when M_SH => 8,  when M_UN => 9,  when M_RV => 10, when M_TR => 11,
         when M_SN => 12, when M_PT => 13, when M_NL => 14, when M_SF => 15,
         when M_SL => 16, when M_IS => 17, when M_PS => 16#FF#)
     with Pre => Has_Mode_Code (Mode);

   --  The code of the level on the wire (DMI 8.2.3.2, the order of
   --  Supplementary_Driving_Info.Level_T): 0 unknown, 1 invalid, 2 level
   --  0, 3 NTC, 4 level 1, 5 level 2
   function Level_Code (Status : Level_Status_T; Level : Level_T) return Byte
   is (case Status is
          when Unknown => 0,
          when Invalid => 1,
          when Valid   => 2 + Level_T'Pos (Level));

   subtype Mode_Level_Frame_T is
     Byte_Array (1 .. Header_Length + Mode_Level_Length);

   --  "None" in the code fields of MSG_MODE_LEVEL (mode_ack, level_ann)
   No_Code : constant Byte := 16#FF#;

   --  MSG_MODE_LEVEL: the mode and the level; the
   --  acknowledgement of a mode (Mode_Ack: the code of the mode, No_Code
   --  none; the start of mission's proposal, 5.4.3.2, or the request of
   --  a procedure, 5.7, 5.9, 5.11, 5.13, 5.19), the level announced
   --  (Level_Ann: the code of the level, No_Code none) and whether its
   --  acknowledgement is asked (5.10), "override active" (5.8.3.7);
   --  TAF, the track ahead free request shown (3.15.5); the LSSMA
   --  in km/h, 16#FFFF# not shown (4.4.19.1.4, EVC_LS_Display)
   --  @req 3.15.5.2 a)
   function Mode_Level_Frame (Mode          : Mode_T;
                              Status        : Level_Status_T;
                              Level         : Level_T;
                              Mode_Ack      : Byte := No_Code;
                              Level_Ann     : Byte := No_Code;
                              Level_Ann_Ack : Boolean := False;
                              Override      : Boolean := False;
                              TAF           : Boolean := False;
                              LSSMA         : Unsigned_16 := 16#FFFF#)
     return Mode_Level_Frame_T
   with Pre => Has_Mode_Code (Mode),
        Post => Mode_Level_Frame'Result (1) = MSG_MODE_LEVEL
                and then Mode_Level_Frame'Result (6) = Mode_Code (Mode)
                and then Mode_Level_Frame'Result (7)
                           = Level_Code (Status, Level)
                and then Mode_Level_Frame'Result (8) = Mode_Ack
                and then Mode_Level_Frame'Result (9) = Level_Ann;

   --  MSG_ONBOARD, field by field as dmi_protocol.ads defines it
   subtype Bits_T is Byte;
   type Onboard_T is record
      Data          : Bits_T := 0;  -- validity of the stored data
      Session       : Byte := 0;    -- 0 none .. 3
      RBC           : Bits_T := 0;
      Train         : Bits_T := 0;  -- the state of the vehicle
      National      : Bits_T := 0;  -- national values, VBC store
      SoM           : Byte := 0;    -- 0 none, 1 S0, 2 SoM possible
      Waiting       : Byte := 0;
      Start_Pending : Byte := 0;
      Radio         : Bits_T := 0;
      Radio_Wait    : Byte := 0;
      Answer        : Byte := 0;
   end record;

   --  Bits of Data
   Data_Level_Valid    : constant Bits_T := 4;
   Data_Position_Valid : constant Bits_T := 32;  -- valid, referred to an LRBG
   --  Train bit5: the status of the train position is valid, referred to
   --  an LRBG or not (5.4.3.2 D2)
   Train_Position_Status_Valid : constant Bits_T := 32;
   Data_Consist_Available  : constant Bits_T := 64;  -- safe consist length
   Data_Consist_Front_Zero : constant Bits_T := 128; -- none in front
   Data_Driver_ID_Valid  : constant Bits_T := 1;
   Data_Train_Data_Valid : constant Bits_T := 2;
   Data_TRN_Valid        : constant Bits_T := 8;
   --  the RBC contact information is valid; RBC
   --  bit0, the Train Data acknowledged by the RBC; Radio bit7, the
   --  contact not "unknown"; Session 0 none, 1 being established, 2
   --  exists; Waiting 2, an answer from the RBC (5.4.3.2 A31)
   Data_RBC_Valid        : constant Bits_T := 16;
   RBC_Train_Data_Acked  : constant Bits_T := 1;
   --  RBC bit1: a pending emergency stop is stored on-board (DMI Table
   --  33 #6 and #11 in PT)
   RBC_Pending_Stop      : constant Bits_T := 2;
   --  RBC bit3: the distance between the current min safe rear end and
   --  the current estimated front end does not exceed the range of the
   --  confirmed train length information (SUBSET-026 3.6.5.2, L_TRAININT)
   RBC_Length_In_Range   : constant Bits_T := 8;
   Radio_Contact_Known   : constant Bits_T := 128;
   Session_Being_Established : constant Byte := 1;
   Session_Exists            : constant Byte := 2;
   Waiting_RBC               : constant Byte := 2;
   --  5.4.3.2 S4: the registration to the network
   Waiting_Registration      : constant Byte := 1;
   --  Waiting 3, the MA or the SR authorisation after 'Start' (DMI Table
   --  50 S7; SUBSET-026 5.4.3.2 S21)
   Waiting_Start             : constant Byte := 3;
   --  Waiting 6, the FRMCS registration awaited after the driver's Radio
   --  network type (DMI Table 49 S3-4 -> A41, Table 50 S5-4 -> A6;
   --  SUBSET-026 5.4.3.2 S3 before A41)
   Waiting_Network_Type      : constant Byte := 6;
   --  Bits of Train
   Train_Standstill      : constant Bits_T := 1;
   Train_Below_Override  : constant Bits_T := 2;
   Train_Non_Leading     : constant Bits_T := 4;
   Train_Passive_Shunting : constant Bits_T := 8;
   --  Bits of National
   National_Driver_ID_Running : constant Bits_T := 1;
   National_Adhesion          : constant Bits_T := 2;
   National_VBC_Room          : constant Bits_T := 4;
   National_VBC_Stored        : constant Bits_T := 8;
   National_Override_Selectable : constant Bits_T := 16;  -- 5.8.2.1
   --  SoM
   SoM_Possible        : constant Byte := 2;
   SoM_Train_Data_Then : constant Byte := 3;  -- 5.17.2.2 S6

   subtype Onboard_Frame_T is Byte_Array (1 .. Header_Length + Onboard_Length);

   --  @req 3.18.6.1, 3.18.6.2
   function Onboard_Frame (Onboard : Onboard_T) return Onboard_Frame_T
     with Post => Onboard_Frame'Result (1) = MSG_ONBOARD;

   subtype Status_Frame_T is Byte_Array (1 .. Header_Length + Status_Length);

   --  No geographical position (geo_pos)
   Geo_Unknown : constant Unsigned_32 := 16#FFFF_FFFF#;

   --  MSG_STATUS of the position alone: no brake
   --  command, no radio connection, no adhesion, BMM, reversing or SM
   --  indication, no set speed, no TTI (TdispTTI 14 s, SUBSET-026
   --  A.3.1), no tunnel; the geographical position Geo in m; the time of
   --  the on-board clock, Seconds since power-up, as EVC_Mock does (the
   --  clock of 3.20 is not taken here)
   function Status_Frame (Geo : Unsigned_32; Seconds : Unsigned_64)
     return Status_Frame_T
     with Post => Status_Frame'Result (1) = MSG_STATUS;

   --  The planning and the track conditions

   MSG_TRACK_COND : constant Byte := 16#05#;
   MSG_PLANNING   : constant Byte := 16#06#;

   subtype Frame_Buffer_T is Byte_Array (1 .. Max_Frame_Length);

   --  MSG_TRACK_COND: count u8, then per entry id u8, kind u8 (TC symbol
   --  number 1 .. 37, 38 the level crossing)
   Max_Track_Cond : constant := 16;
   type Track_Cond_Entry_T is record
      Id   : Byte := 0;
      Kind : Byte := 0;
   end record;
   type Track_Cond_List_T is array (1 .. Max_Track_Cond)
     of Track_Cond_Entry_T;
   --  the element of a cleared list: (others => No_Track_Cond) is built
   --  in place, (others => (others => <>)) in a temporary on the stack
   No_Track_Cond : constant Track_Cond_Entry_T := (others => <>);

   procedure Track_Cond_Frame (Count  : Natural;
                               List   : Track_Cond_List_T;
                               Frame  : out Frame_Buffer_T;
                               Last   : out Natural)
     with Pre => Count <= Max_Track_Cond,
          Post => Last = Header_Length + 1 + 2 * Count
                  and then Frame (1) = MSG_TRACK_COND;

   --  MSG_PLANNING (dmi_protocol.ads): four u16 (the distance to the
   --  end of the MA in m, the indication marker, the next advice change,
   --  the ceiling speed in km/h), then the gradients (start u16 m, value
   --  i8 per mille), the speed profile (distance u16 m, speed u16 km/h,
   --  bit 15 for the target of the indication marker) and the orders
   --  (symbol u8, distance u16 m), each list after its count u8
   Max_Planning_Gradients : constant := 64;
   Max_Planning_Speeds    : constant := 32;
   Max_Planning_Orders    : constant := 32;
   No_Distance            : constant Unsigned_16 := 16#FFFF#;

   type Planning_Gradient_T is record
      Start : Unsigned_16 := 0;
      Value : Integer range -128 .. 127 := 0;
   end record;
   type Planning_Speed_T is record
      Dist  : Unsigned_16 := 0;
      Speed : Unsigned_16 := 0;
   end record;
   type Planning_Order_T is record
      Symbol : Byte := 0;
      Dist   : Unsigned_16 := 0;
   end record;
   type Planning_Gradients_T is array (1 .. Max_Planning_Gradients)
     of Planning_Gradient_T;
   type Planning_Speeds_T is array (1 .. Max_Planning_Speeds)
     of Planning_Speed_T;
   type Planning_Orders_T is array (1 .. Max_Planning_Orders)
     of Planning_Order_T;
   No_Planning_Gradient : constant Planning_Gradient_T := (others => <>);
   No_Planning_Speed    : constant Planning_Speed_T := (others => <>);
   No_Planning_Order    : constant Planning_Order_T := (others => <>);

   type Planning_T is record
      MA_Dist         : Unsigned_16 := 0;
      Indication_Dist : Unsigned_16 := No_Distance;
      Advice_Dist     : Unsigned_16 := No_Distance;
      Ceiling         : Unsigned_16 := 0;
      Gradient_Count  : Natural range 0 .. Max_Planning_Gradients := 0;
      Gradients       : Planning_Gradients_T :=
        (others => No_Planning_Gradient);
      Speed_Count     : Natural range 0 .. Max_Planning_Speeds := 0;
      Speeds          : Planning_Speeds_T := (others => No_Planning_Speed);
      Order_Count     : Natural range 0 .. Max_Planning_Orders := 0;
      Orders          : Planning_Orders_T := (others => No_Planning_Order);
   end record;

   function Planning_Length (P : Planning_T) return Natural is
     (8 + 1 + 3 * P.Gradient_Count + 1 + 4 * P.Speed_Count
      + 1 + 3 * P.Order_Count);

   procedure Planning_Frame (P     : Planning_T;
                             Frame : out Frame_Buffer_T;
                             Last  : out Natural)
     with Post => Last = Header_Length + Planning_Length (P)
                  and then Frame (1) = MSG_PLANNING;

   --  The supervision: MSG_SPEED_STATE, the fields of
   --  MSG_STATUS of the speed and distance monitoring and of the brake
   --  command handling, the driver's acknowledgement of a brake release

   MSG_SPEED_STATE    : constant Byte := 16#01#;
   Speed_State_Length : constant := 21;

   --  MSG_SPEED_STATE, field by field as dmi_protocol.ads defines it:
   --  speeds in km/h, the distance to target in m, monitoring 0 CSM / 1
   --  TSM / 2 RSM, dial range 0 .. 3 (140 / 180 / 250 / 400 km/h), flags
   --  (bit 0 the release speed is shown, bit 1 target information in
   --  CSM), status 0 NoS .. 4 IntS, MRDT the number of the most relevant
   --  displayed target
   type Speed_State_T is record
      V_Cur, V_Perm, V_Target, V_Release, V_SBI, V_Wsl : Unsigned_16 := 0;
      D_Target   : Unsigned_32 := 0;
      Monitoring : Byte := 0;
      Dial_Range : Byte := 1;
      Flags      : Byte := 0;
      Status     : Byte := 0;
      MRDT       : Byte := 0;
   end record;

   Flag_Release_Shown : constant Byte := 1;
   Flag_CSM_Target    : constant Byte := 2;

   subtype Speed_State_Frame_T is
     Byte_Array (1 .. Header_Length + Speed_State_Length);

   function Speed_State_Frame (S : Speed_State_T) return Speed_State_Frame_T
     with Post => Speed_State_Frame'Result (1) = MSG_SPEED_STATE;

   --  MSG_STATUS brake: 0 none, 1 the on-board commands a brake (DMI
   --  8.2.2.3.x, ST01), 2 and asks the driver to acknowledge its release
   --  (SUBSET-026 3.14.1.9)
   Brake_None    : constant Byte := 0;
   Brake_Applied : constant Byte := 1;
   Brake_Ack     : constant Byte := 2;
   --  Applied because a requested acknowledgement of a level, a
   --  mode or a text message is pending (its release comes with that
   --  acknowledgement, dmi_protocol.ads; 3.14.1.7.2, 3.14.1.7.3,
   --  3.14.1.7.5)
   Brake_Ack_Pending : constant Byte := 3;

   --  No time to Indication (tti)
   TTI_None : constant Unsigned_16 := 16#FFFF#;

   --  MSG_STATUS with the brake indication and the time to Indication
   --  (tenths of a second) of the supervision; the reversing indication
   --  (3.15.4.7) and the tunnel stopping area (5.18.8: tunnel 0 none /
   --  unknown, 1 active, 2 announced; its distance, m); Radio, the
   --  indication of the safe radio
   --  connection (3.5.7.1: 0 none, 1 up, 2 lost / set-up failed);
   --  Slippery, the adhesion factor "slippery rail" selected by the driver
   --  (3.18.4.6.2.3, the DMI's ST02); BMM, the "BTM alarm reaction
   --  inhibition" active (5.22.4.1, the DMI's ST07); SM_Dir, the
   --  Supervised Manoeuvre authorised direction (4.4.21.1.9, the DMI's
   --  SM01 / SM02: 0 none, 1 forward, 2 backward); the other fields as
   --  Status_Frame
   --  @req 4.4.21.1.9
   function Status_Frame (Geo         : Unsigned_32;
                          Seconds     : Unsigned_64;
                          Brake       : Byte;
                          TTI         : Unsigned_16;
                          Reversing   : Boolean := False;
                          Tunnel      : Byte := 0;
                          Tunnel_Dist : Unsigned_32 := 0;
                          Radio       : Byte := 0;
                          Slippery    : Boolean := False;
                          BMM         : Boolean := False;
                          SM_Dir      : Byte := 0)
     return Status_Frame_T
     with Post => Status_Frame'Result (1) = MSG_STATUS;

   --  The acknowledgement kind of a brake release (DMI_Ack, the arg of
   --  MSG_DRIVER_ACTION 2)
   Ack_Brake_Release : constant := 5;

   --  A valid MSG_DRIVER_ACTION that acknowledges a brake release
   function Is_Brake_Release_Ack (Frame : Byte_Array) return Boolean is
     (Frame'Length = Header_Length + Driver_Ack_Length
      and then Frame (Frame'First) = MSG_DRIVER_ACTION
      and then Frame (Frame'First + Header_Length) = Action_Ack
      and then Get_U16 (Frame, Frame'First + Header_Length + 1)
                 = Ack_Brake_Release);

   --  MSG_SYSTEM_STATUS, the text
   --  messages (MSG_TEXT, MSG_TEXT_REMOVE), the BTM alarm reaction
   --  inhibition in MSG_ONBOARD

   --  MSG_SYSTEM_STATUS (dmi_protocol.ads), an event of a system status
   --  message of the catalogue of the DMI's chapter 15: entry u8 (the
   --  catalogue number, SS_* below as dmi_protocol.ads has them), event
   --  u8 (0 start, 1 end, 2 the event that starts the 30 s of an entry)
   MSG_SYSTEM_STATUS    : constant Byte := 16#0C#;
   System_Status_Length : constant := 2;
   SS_Event_Start       : constant Byte := 0;
   SS_Event_End         : constant Byte := 1;
   SS_Event_Timer       : constant Byte := 2;

   --  The entries the on-board reports (the catalogue of dmi_protocol.ads;
   --  evc_test checks that the numbers are the same)
   SS_Balise_Read_Error_Brake       : constant := 1;   -- 3.16.2.6.1
   SS_Balise_Read_Error_Trip        : constant := 2;   -- [17], [66]
   SS_Trackside_Malfunction         : constant := 3;   -- 3.16.2.4.9
   SS_Communication_Error_Brake     : constant := 4;   -- 3.16.3.4.4
   SS_Communication_Error_Trip      : constant := 5;   -- [41]
   SS_Entering_FS                   : constant := 6;   -- 4.4.9.1.4
   SS_Entering_OS                   : constant := 7;   -- 4.4.12.1.7
   --  @req 4.4.21.1.6
   SS_Entering_SM                   : constant := 8;   -- 4.4.21.1.6
   SS_Runaway_Movement              : constant := 9;   -- 3.14.2.4, 3.14.3.2
   --  @req 5.21.2.2 A220
   SS_SM_Refused                    : constant := 10;  -- 5.21.2.2 A220
   SS_SM_Request_Failed             : constant := 11;  -- 5.21.4.1
   --  @req 5.6.2.2 A220
   SS_SH_Refused                    : constant := 12;  -- 5.6.2.2 A220
   SS_SH_Request_Failed             : constant := 14;  -- 5.6.4.1.2
   SS_Trackside_Not_Compatible      : constant := 15;  -- 3.5.3.7 d)
   SS_Trackside_Not_Compatible_Trip : constant := 16;  -- [65]
   SS_Train_Data_Changed            : constant := 17;  -- 5.17.2.2 A1
   SS_Train_Data_Changed_Brake      : constant := 18;  -- 5.17.2.2 S2, S4
   SS_Safe_Consist_Length           : constant := 19;  -- 4.4.21.1.12
   SS_Train_Rejected                : constant := 20;  -- 5.4.3.2 A40
   SS_Unauthorized_Passing          : constant := 21;  -- [12] [16] [18] [43]
   SS_No_MA_Level_Transition        : constant := 22;  -- [39], [67]
   SS_SR_Distance_Exceeded          : constant := 23;  -- [42]
   SS_SH_Stop_Order                 : constant := 24;  -- [49], [52]
   SS_SR_Stop_Order                 : constant := 25;  -- [54]
   SS_Emergency_Stop                : constant := 26;  -- [20]
   SS_RV_Distance_Exceeded          : constant := 27;  -- 3.15.4.8
   SS_PT_Distance_Exceeded          : constant := 28;  -- 4.4.14.1.3
   SS_No_Track_Description          : constant := 29;  -- [69]
   SS_Route_Unsuitable_Gauge        : constant := 30;  -- 3.12.2.3 a)
   SS_Route_Unsuitable_Traction     : constant := 31;  -- 3.12.2.3 b)
   SS_Route_Unsuitable_Axle_Load    : constant := 32;  -- 3.12.2.3 c)
   SS_FRMCS_Registration_Failed     : constant := 33;  -- 5.4.3.2 A41
   SS_GSMR_Registration_Failed      : constant := 34;  -- 5.4.3.2 A29
   SS_NL_No_Longer_Permitted        : constant := 35;  -- 4.4.15.1.1.3
   SS_Odometer_Impaired             : constant := 36;  -- 3.6.8.5

   subtype System_Status_Frame_T is
     Byte_Array (1 .. Header_Length + System_Status_Length);

   function System_Status_Frame (Entry_Number, Event : Byte)
     return System_Status_Frame_T
   is ((MSG_SYSTEM_STATUS, System_Status_Length, 0, 0, 0,
        Entry_Number, Event));

   --  MSG_SYSTEM_VERSION (common/dmi_protocol.ads): the operated system
   --  version X.Y (3.17.2.1.1) that the DMI's System version window
   --  shows (DMI 11.5.2): x u8, y u8
   MSG_SYSTEM_VERSION    : constant Byte := 16#0E#;
   System_Version_Length : constant := 2;
   subtype System_Version_Frame_T is
     Byte_Array (1 .. Header_Length + System_Version_Length);

   function System_Version_Frame (X, Y : Byte)
     return System_Version_Frame_T
   is ((MSG_SYSTEM_VERSION, System_Version_Length, 0, 0, 0, X, Y));

   --  MSG_LANGUAGE (common/dmi_protocol.ads): the language the driver
   --  selected, kept by the on-board, for the DMI's texts: code 2 bytes
   --  as MSG_DRIVER_DATA kind 10 carries it, its first letter first
   --  (the low byte of EVC_Retained.Language_T), 0 0 none selected
   MSG_LANGUAGE    : constant Byte := 16#14#;
   Language_Length : constant := 2;
   subtype Language_Frame_T is
     Byte_Array (1 .. Header_Length + Language_Length);

   function Language_Frame (Code : Unsigned_16) return Language_Frame_T
   is ((MSG_LANGUAGE, Language_Length, 0, 0, 0,
        Byte (Code and 16#FF#), Byte (Shift_Right (Code, 8))));

   --  MSG_TEXT: id u16, flags u8 (bit 0 ack required, bit 1 first group,
   --  bits 2-3 class: 0 fixed text, 1 plain text), hour u8, minute u8,
   --  length u8, the text (Latin-1); MSG_TEXT_REMOVE: id u16
   MSG_TEXT           : constant Byte := 16#03#;
   MSG_TEXT_REMOVE    : constant Byte := 16#04#;
   Text_Header_Length : constant := 6;
   Text_Remove_Length : constant := 2;
   Text_Ack_Required  : constant Byte := 1;
   Text_First_Group   : constant Byte := 2;
   Text_Class_Plain   : constant Byte := 4;
   Max_Text_Length    : constant := 255;

   procedure Text_Frame (Id     : Unsigned_16;
                         Flags  : Byte;
                         Hour   : Byte;
                         Minute : Byte;
                         Text   : Byte_Array;
                         Frame  : out Frame_Buffer_T;
                         Last   : out Natural)
     with Pre => Text'Length <= Max_Text_Length,
          Post => Last = Header_Length + Text_Header_Length + Text'Length
                  and then Frame (1) = MSG_TEXT;

   subtype Text_Remove_Frame_T is
     Byte_Array (1 .. Header_Length + Text_Remove_Length);

   function Text_Remove_Frame (Id : Unsigned_16) return Text_Remove_Frame_T
   is ((MSG_TEXT_REMOVE, Text_Remove_Length, 0, 0, 0,
        Byte (Id and 16#FF#), Byte (Shift_Right (Id, 8))));

   --  MSG_RADIO_NETWORKS (common/dmi_protocol.ads): the list of GSM-R
   --  networks offered to the driver (SUBSET-026 3.18.4.3.6.2): count
   --  u8, then per network its name, length u8 and Latin-1 bytes. The
   --  on-board names a network by its NID_MN (7.5.1.88: six BCD digits,
   --  16#F# filling the end) written as its digits up to the first
   --  nibble that is not one; an identity without a digit is left out
   MSG_RADIO_NETWORKS : constant Byte := 16#0D#;
   Networks_Max       : constant := 2;
   Network_Name_Max   : constant := 6;
   type Network_Ids_T is array (1 .. Networks_Max) of Unsigned_32;

   --  @req 3.18.4.3.6.2
   procedure Networks_Frame (Count : Natural;
                             Ids   : Network_Ids_T;
                             Frame : out Frame_Buffer_T;
                             Last  : out Natural)
     with Pre  => Count <= Networks_Max,
          Post => Last in Header_Length + 1
                          .. Header_Length + 1
                             + Networks_Max * (1 + Network_Name_Max)
                  and then Frame (1) = MSG_RADIO_NETWORKS;

   --  MSG_VBC_LIST (common/dmi_protocol.ads): the Virtual Balise Covers
   --  stored on-board (SUBSET-026 3.15.9) for the DMI's data view: count
   --  u8, then per VBC its set code u32 (DMI 11.3.12.5: NID_VBCMK in the
   --  6 least significant bits, NID_C in the next 10, T_VBC above)
   MSG_VBC_LIST : constant Byte := 16#0F#;
   --  the whole store, EVC_VBC.VBC_Max (20 set by the driver, 10 ordered
   --  by trackside)
   VBC_List_Max : constant := 30;
   type VBC_Codes_T is array (1 .. VBC_List_Max) of Unsigned_32;

   --  @req 3.18.6.1
   procedure VBC_List_Frame (Count : Natural;
                             Codes : VBC_Codes_T;
                             Frame : out Frame_Buffer_T;
                             Last  : out Natural)
     with Pre  => Count <= VBC_List_Max,
          Post => Last = Header_Length + 1 + 4 * Count
                  and then Frame (1) = MSG_VBC_LIST;

   --  MSG_RBC_CONTACT (common/dmi_protocol.ads): the RBC contact
   --  information stored on-board, so that the DMI's RBC data window
   --  proposes it (DMI 11.7.1.4): known u8, rbc_id u32 (NID_C above the
   --  14 bits of NID_RBC, DMI 11.3.5.3.1), phone_len u8, 16 bytes of
   --  the digits of NID_RADIO (7.5.1.95: BCD digits from the most
   --  significant nibble, the first nibble that is not a digit ends
   --  them; all F, the short number, gives none)
   MSG_RBC_CONTACT    : constant Byte := 16#10#;
   RBC_Contact_Length : constant := 22;
   subtype RBC_Contact_Frame_T is
     Byte_Array (1 .. Header_Length + RBC_Contact_Length);

   --  @req 3.18.6.1
   procedure RBC_Contact_Frame (Known  : Boolean;
                                RBC_Id : Unsigned_32;
                                Radio  : Unsigned_64;
                                Frame  : out RBC_Contact_Frame_T)
     with Pre  => RBC_Id <= 16_777_214,
          Post => Frame (1) = MSG_RBC_CONTACT;

   --  MSG_STORED_VALUES (common/dmi_protocol.ads): the Driver ID, the
   --  train running number, the Train Data and the GSM-R network ID
   --  stored on-board, for the DMI's data view (3.18.6.1):
   --  driver_id_len u8, 16 bytes, trn_len u8, 16 bytes, train_valid u8,
   --  the 12 bytes of the Train Data as MSG_DRIVER_DATA kind 2 carries
   --  them, network_len u8, 16 bytes, train_type u8 (the train type
   --  the Train Data are, 0 none)
   MSG_STORED_VALUES    : constant Byte := 16#11#;
   Stored_Text_Max      : constant := 16;
   Stored_Train_Length  : constant := 12;
   Stored_Values_Length : constant :=
     2 + 2 * Stored_Text_Max + 1 + Stored_Train_Length + 1 + Stored_Text_Max
     + 1;
   type Stored_Text_T is array (1 .. Stored_Text_Max) of Byte;
   subtype Stored_Values_Frame_T is
     Byte_Array (1 .. Header_Length + Stored_Values_Length);
   --  The Train Data stored, in the codes of the DMI's entry (L_TRAIN m,
   --  %, V_MAXTRAIN km/h, NC_CDTRAIN, NC_TRAIN, M_AXLELOADCAT,
   --  M_AIRTIGHT, M_LOADINGGAUGE) and the train type they are (0 none,
   --  1 .. the count of MSG_TRAIN_TYPES; not in MSG_TRAIN_TYPES); not
   --  Valid: none stored
   type Stored_Train_T is record
      Valid         : Boolean := False;
      Length_M      : Unsigned_16 := 0;
      Brake_Pct     : Unsigned_16 := 0;
      Max_Speed_Kmh : Unsigned_16 := 0;
      Cant          : Byte := 16#FF#;
      Other         : Unsigned_16 := 0;
      Axle_Load     : Byte := 16#FF#;
      Airtight      : Byte := 16#FF#;
      Gauge         : Byte := 16#FF#;
      Type_Index    : Byte := 0;
   end record;

   --  @req 3.18.6.1
   procedure Stored_Values_Frame (ID_Length  : Natural;
                                  ID         : Stored_Text_T;
                                  TRN_Length : Natural;
                                  TRN        : Stored_Text_T;
                                  Train      : Stored_Train_T;
                                  Net_Length : Natural;
                                  Net        : Stored_Text_T;
                                  Frame      : out Stored_Values_Frame_T)
     with Pre  => ID_Length <= Stored_Text_Max
                  and then TRN_Length <= Stored_Text_Max
                  and then Net_Length <= Stored_Text_Max,
          Post => Frame (1) = MSG_STORED_VALUES;

   --  MSG_ONBOARD train bit 4: the "BTM alarm reaction inhibition"
   --  function is active (5.22.4.1)
   Train_BMM_Inhibition : constant Bits_T := 16;

   --  MSG_ONBOARD train bits 6 and 7: the type of Train Data entry of
   --  the train interface (DMI 11.3.9.6, SUBSET-034 2.6.1.1), not known
   --  before the first input
   Train_Entry_Unknown    : constant Bits_T := 0;
   Train_Entry_Fixed      : constant Bits_T := 64;
   Train_Entry_Flexible   : constant Bits_T := 128;
   Train_Entry_Switchable : constant Bits_T := 192;

   --  MSG_TRAIN_TYPES (common/dmi_protocol.ads): the pre-configured
   --  train types of the fixed Train Data entry (DMI 11.3.9.6 a, Table
   --  39): count u8, then per type its name (length u8, Latin-1 bytes)
   --  and its Train Data, the 12 bytes of MSG_STORED_VALUES
   MSG_TRAIN_TYPES     : constant Byte := 16#12#;
   Train_Types_Max     : constant := 8;
   Train_Type_Name_Max : constant := 16;
   Train_Type_Length   : constant :=
     1 + Train_Type_Name_Max + Stored_Train_Length;
   type Type_Name_T is array (1 .. Train_Type_Name_Max) of Byte;
   type Train_Type_Entry_T is record
      Name_Length : Natural range 1 .. Train_Type_Name_Max := 1;
      Name        : Type_Name_T := (others => 0);
      --  the Train Data of the type; Valid is not sent
      Train       : Stored_Train_T;
   end record;
   type Train_Type_Entries_T is
     array (1 .. Train_Types_Max) of Train_Type_Entry_T;

   procedure Train_Types_Frame (Count : Natural;
                                Types : Train_Type_Entries_T;
                                Frame : out Frame_Buffer_T;
                                Last  : out Natural)
     with Pre  => Count <= Train_Types_Max,
          Post => Last in Header_Length + 1
                          .. Header_Length + 1
                             + Train_Types_Max * Train_Type_Length
                  and then Frame (1) = MSG_TRAIN_TYPES;

end EVC_DMI_Port;
