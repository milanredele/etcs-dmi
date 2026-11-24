--  ETCS on-board (EVC)
--  The ports of the on-board and the shape of what travels on them.
--
--  Everything the on-board exchanges with the world is a byte payload on
--  one of these ports (doc/EVC-PLAN.md §2): the hosted, wasm and target
--  glue only moves bytes. Multi-byte fields are little endian, read and
--  written byte by byte (EVC_Bytes).
--
--  Payload shapes. A payload of any other shape is rejected by
--  Valid_Input, and the on-board ignores it.
--
--  BTM (in): one Eurobalise telegram after the decoding of SUBSET-036,
--     with the place where its balise was detected:
--     stamp i32, the location of the balise in the frame of the
--     odometer (the d_est the odometer had when the antenna passed the
--     centre of the balise, cm, same wrapping counter as d_est below);
--     then the telegram:
--     n_bits u16, then the n_bits user bits, the first bit (Q_UPDOWN,
--     SUBSET-026 8.4.2.1) in the most significant bit of the first
--     byte, packed into (n_bits + 7) / 8 bytes. The length must be
--     exactly that. n_bits is BTM_Short_Bits (210, a short telegram) or
--     BTM_Long_Bits (830, a long one): SUBSET-036 4.3.1.2.
--     The core parses the telegram at the next cycle (ETCS_Telegram,
--     EVC_Received) and hands it with its stamp to the position
--     (EVC_Position): the stamp places the balise, hence the balise
--     group, on the odometer frame (SUBSET-026 3.6.4.1.1 a).
--     A balise detected whose telegram the BTM could not decode (a
--     wrong CRC, 3.16.2.5.1 b): the stamp, then n_bits 0 and no bits
--     (BTM_Detection_Length bytes); the position counts it as a balise
--     of the group being passed, or of a group of its own (EVC_Position).
--     The BTM alarm, the "integrity check alarm of balise
--     transmission" a big metal mass may trigger (3.15.7.1, 5.22.1.2):
--     one byte, 1 when the alarm is raised, 0 when it ends; the alarm
--     holds from the first until the second (3.15.7.2: it persists).
--     No telegram input is that short.
--  RTM (in and out): the application side of Euroradio (SUBSET-037 and
--     the safe connection are the other side of the port, as the air gap
--     is the BTM's). In: one radio message of SUBSET-026 chapter 8 as its
--     bytes, most significant bit first: NID_MESSAGE (8 bits), L_MESSAGE
--     (10 bits, 7.5.1.48: the length of the message in bytes), ..., 3 to
--     1023 bytes, the payload length equal to L_MESSAGE. The core parses
--     it at the next cycle as a track to train message (ETCS_Message,
--     EVC_Received). The message of a tagged input (below) may disagree
--     with its L_MESSAGE: the core records it and reports it inconsistent
--     (8.4.4.2.1), the port does not refuse it.
--     The tagged inputs (a first byte from RTM_Tag_First on, which no
--     NID_MESSAGE of chapter 8 has) are the message of a communication
--     session and the events of the safe radio connection; the outputs
--     are the messages the on-board sends and
--     its requests to the radio. See the end of this package.
--  Odometer (in, Odometer_Length bytes): one sample of the odometry.
--     The sensors and their fusion are outside this project
--     (doc/EVC-PLAN.md §1); the sample carries what SUBSET-026 3.6.4,
--     3.6.8 and 3.15.8 need from them, with the accuracy of SUBSET-041
--     5.3.1 as the odometer's own statement:
--     d_est i32: the distance travelled, cm, in the frame of the
--        odometer: it grows when the engine moves towards its cab A end
--        and falls when it moves towards cab B. A counter that wraps:
--        the on-board only uses the difference between two samples,
--        modulo 2**32 (a movement of less than 21 000 km between two
--        samples).
--     over u32, under u32: the over-reading and the under-reading
--        amounts (SUBSET-041 5.3.1.1) accumulated over every movement
--        since the odometer started, cm, wrapping counters that never
--        fall: between two samples the travelled distance was at least
--        |d_est change| - (over change) and at most |d_est change| +
--        (under change). This is the separate accumulation of
--        overestimation and underestimation of SUBSET-026 3.6.8.1; it
--        includes the error in the detection of a balise (3.6.4.1.1 a,
--        SUBSET-041 5.3.1.1 notes).
--     v_est u16, v_min u16, v_max u16: the speed and its confidence
--        interval (SUBSET-041 5.3.1.2), cm/s, v_min <= v_est <= v_max.
--     movement u8: 0 standstill (then the three speeds are 0), 1 moving
--        towards cab A, 2 moving towards cab B, 3 moving, direction not
--        known.
--     cold u8, cold_distance u16: the cold movement detection of
--        3.15.8, read at power-up. cold 0: the information is not
--        available (3.15.8.3: no detection fitted, or it could not
--        work during the No Power period; cold_distance is then 0);
--        1: available, and cold_distance is the largest distance, cm,
--        the engine was moved away from its position when No Power was
--        entered (saturating at 65 535). The on-board applies the 2 m
--        of 3.15.8.1.1 itself.
--  TIU (in, TIU_Length bytes, TIU_SCL_Length for signal 15): one
--     signal of the train interface, among
--     the inputs the conditions of SUBSET-026 4.6.3 name and the cab
--     status of SUBSET-034 2.5.1: signal u8 (1 cab A active, 2 cab B
--     active: one input per cab, "cab active" is "desk open"; 3 sleeping
--     requested [3] [14], 4 passive shunting permitted [26], 5 non
--     leading permitted [46]; 6 to 12, of the speed and distance
--     monitoring, at the end of this package; 13 the train
--     configuration, there too; 14 the train integrity, 15 the safe
--     consist length, 16 the type of train data entry and 17 the
--     traction status at their declaration), value u8 (0 or 1). The
--     active cab gives the train orientation (SUBSET-026 3.6.1.5,
--     EVC_Position). The TIU outputs are at the end of this package:
--     the commands (TIU_Output_Length bytes), the track conditions
--     (TIU_TC_Tag) and the remote shunting information (TIU_RS_Tag).
--  DMI (in and out): one frame of the DMI protocol v2
--     (common/dmi_protocol.ads): type u8, length u32, payload. See
--     EVC_DMI_Port for the frames the on-board accepts and sends.
--  ATO (in and out): no payload is defined; every input is rejected
--     (the ERTMS/ATO on-board is not connected).
--  JRU (out only, at most JRU_Max_Length bytes): one message of the
--     juridical recording in the format of SUBSET-027 4.2.2 (its common
--     header of 4.2.3, the complementary variables of 4.2.4; the
--     messages and their bit layout: EVC_JRU_Messages). The events of
--     the on-board below that SUBSET-027 gives no message of its own go
--     as the proprietary message 255 (4.2.4.255): the event u8 and its
--     three bytes. The physical link to the recorder is not specified
--     (SUBSET-027 chapters 5 and 6): the port is a byte stream of
--     payloads, one message each.
--     Events (the event u8 and its three bytes): 1 mode change (mode u8
--     EVC_Modes.Mode_T'Pos, level status u8 Level_Status_T'Pos, level
--     u8 Level_T'Pos); 2 telegram accepted
--     (NID_C * 2**14 + NID_BG, u24, the balise group); 3 radio message
--     accepted (NID_MESSAGE u8, L_MESSAGE u16); the events of the
--     position (EVC_Position.Event_Kind_T): 4 linking reaction
--     (Q_LINKREACTION u8, cause u8, index u8 of the balise group in the
--     linking information); 5 unexpected balise group (u24 identity); 6
--     missed balise group (u24 identity); 7 odometer accuracy (u8 0
--     nominal, 1 impaired, 2 safety threshold exceeded); 8 status of the
--     train position (u8 0 unknown, 1 valid, 2 invalid); 9 cold movement
--     (u8 1: detected at power-up); 10 new LRBG
--     (u24 identity); 12 and 13 the inconsistent message of a linked
--     and of an unlinked balise group (u24 identity); the events of the
--     supervision, 20 to 22, of the stored information, 32, and of the
--     installation configuration, 33, at the end of this package (11 is
--     the driver's actions; 14 to 19 and 25 to 31 are free).
--     Every input is rejected.
--  LTM (in and out): the loop reader, a device of its own beside the
--     BTM (the user's decision B6083). In: one loop message as the loop
--     reader decoded it: n_bits u16, then the n_bits user bits, the first
--     bit (Q_UPDOWN, SUBSET-026 8.4.3.1) in the most significant bit of
--     the first byte, packed into (n_bits + 7) / 8 bytes, the length
--     exactly that. Decision: chapters 7 and 8 give the header (33 bits)
--     and not the number of user bits of a loop message (SUBSET-044 is
--     not in this project), so the port carries the length with the bits,
--     1 to LTM_Max_Bits, the user bits of a long balise telegram (830,
--     SUBSET-036 4.3.1.2); a message too short for its header or without
--     its packet 255 is the parser's to refuse (ETCS_Loop_Message). No
--     detection stamp: a loop message has no location of its own, its
--     time is the time of reception, the cycle's (3.8.4.6.5 b). The core
--     parses it at the next cycle (ETCS_Loop_Message, EVC_Received).
--     Out (LTM_Key_Length bytes): the spread spectrum key the loop reader
--     shall receive on (3.4.5.1.3), Q_SSCODE 0 .. 15 (7.5.1.124) of the
--     stored EOLM, or LTM_No_Key (255) for none: no loop message is then
--     received.

with EVC_Bytes;
with EVC_DMI_Port;
with Interfaces; use Interfaces;

--  @req 3.12.1.5 b), 5.17.2.2 A1, 5.17.2.2 D0, 5.17.2.2 D1, 5.17.2.2 D2
--  @req 5.17.2.2 D3, 5.17.2.2 D7, 5.17.2.2 D9, 5.17.2.2 S0, 5.20.1.2, 5.20.2.2
--  @req 5.20.2.3, 5.20.2.3 1st bullet, 5.20.2.3 2nd bullet, 5.20.2.4, 5.20.2.5
--  @req 5.20.2.8, 5.20.3.2, 5.20.3.3, 5.20.3.3 1st bullet, 5.20.3.3 2nd bullet
--  @req 5.20.3.4, 5.20.3.5, 5.20.3.8, 5.20.4.2, 5.20.4.3, 5.20.4.3 1st bullet
--  @req 5.20.4.3 2nd bullet, 5.20.4.4, 5.20.4.5, 5.20.4.7, 5.20.5.3, 5.20.5.4
--  @req 5.20.5.4 1st bullet, 5.20.5.4 2nd bullet, 5.20.5.5, 5.20.5.6, 5.20.5.8
--  @req 5.20.6.2, 5.20.6.3, 5.20.6.3 1st bullet, 5.20.6.3 2nd bullet, 5.20.6.4
--  @req 5.20.6.6, 5.20.7.2, 5.20.7.3, 5.20.7.4, 5.20.7.4 1st bullet
--  @req 5.20.7.4 2nd bullet, 5.20.7.5, 5.20.7.7, 5.20.8.2, 5.20.8.3, 5.20.8.4
--  @req 5.20.8.4 1st bullet, 5.20.8.4 2nd bullet, 5.20.8.4 3rd bullet
--  @req 5.20.8.4 4th bullet, 5.20.8.5, 5.20.8.6, 5.20.8.9
package EVC_Ports
  with SPARK_Mode => On, Pure
is

   --  @req 3.9.1.3
   type Port_T is (BTM, RTM, Odometer, TIU, DMI, ATO, JRU, LTM);

   subtype Byte is EVC_Bytes.Byte;
   subtype Byte_Array is EVC_Bytes.Byte_Array;

   BTM_Short_Bits  : constant := 210;
   BTM_Long_Bits   : constant := 830;
   --  the telegram part: n_bits and the bits
   BTM_Telegram_Max_Length : constant := 2 + (BTM_Long_Bits + 7) / 8;
   --  the detection stamp in front of the telegram
   BTM_Stamp_Length : constant := 4;
   BTM_Max_Length  : constant := BTM_Stamp_Length + BTM_Telegram_Max_Length;
   RTM_Min_Length  : constant := 3;     -- NID_MESSAGE and L_MESSAGE
   RTM_Max_Length  : constant := 1023;  -- L_MESSAGE is 10 bits
   Odometer_Length : constant := 22;
   TIU_Length      : constant := 2;
   --  the TIU input of the safe consist length (TIU signal 15, below)
   TIU_SCL_Length  : constant := 14;
   --  the longest TIU output: the track conditions (below)
   TIU_Out_Max_Length : constant := 3 + 8 * 12;
   DMI_Max_Length  : constant := EVC_DMI_Port.Max_Frame_Length;
   --  EVC_JRU_Messages.Max_Length: the header, NID_C and NID_RBC, a
   --  radio message of RTM_Max_Length bytes
   JRU_Max_Length : constant := 1100;
   --  The loop message (above): n_bits and the bits; the key out
   LTM_Max_Bits   : constant := BTM_Long_Bits;
   LTM_Max_Length : constant := 2 + (LTM_Max_Bits + 7) / 8;
   LTM_Key_Length : constant := 1;
   LTM_No_Key     : constant := 255;

   --  A message of a session behind its tag and session
   --  (RTM_Tagged_Header bytes, the end of this package)
   RTM_Tagged_Header    : constant := 2;
   RTM_Input_Max_Length : constant := RTM_Tagged_Header + RTM_Max_Length;

   --  The largest payload of one input or output on each port
   Max_Payload : constant array (Port_T) of Natural :=
     (BTM      => BTM_Max_Length,
      RTM      => RTM_Input_Max_Length,
      Odometer => Odometer_Length,
      TIU      => TIU_Out_Max_Length,
      DMI      => DMI_Max_Length,
      ATO      => 0,
      JRU      => JRU_Max_Length,
      LTM      => LTM_Max_Length);

   Largest_Payload : constant := RTM_Input_Max_Length;

   --  Shapes

   --  SUBSET-036: a telegram of n_bits user bits, 210 or 830, in
   --  (n_bits + 7) / 8 bytes behind its count (the telegram part of a
   --  BTM input, which EVC_Received parses)
   function Valid_BTM (Payload : Byte_Array) return Boolean is
     (Payload'Length in 2 + (BTM_Short_Bits + 7) / 8
                          .. BTM_Telegram_Max_Length
      and then EVC_Bytes.Get_U16 (Payload, Payload'First)
                 in BTM_Short_Bits | BTM_Long_Bits
      and then Payload'Length
                 = 2 + (Natural (EVC_Bytes.Get_U16 (Payload, Payload'First))
                        + 7) / 8);

   --  A BTM input: the detection stamp, then a telegram
   function Valid_BTM_Input (Payload : Byte_Array) return Boolean is
     (Payload'Length > BTM_Stamp_Length
      and then Valid_BTM
                 (Payload (Payload'First + BTM_Stamp_Length
                           .. Payload'Last)));

   --  The telegram part of a valid BTM input
   function BTM_Telegram (Payload : Byte_Array) return Byte_Array is
     (Payload (Payload'First + BTM_Stamp_Length .. Payload'Last))
     with Pre => Valid_BTM_Input (Payload),
          Post => Valid_BTM (BTM_Telegram'Result);

   --  The detection stamp of a BTM input: the odometer's d_est when the
   --  balise was passed
   function BTM_Stamp (Payload : Byte_Array) return Unsigned_32 is
     (EVC_Bytes.Get_U32 (Payload, Payload'First))
     with Pre => Payload'Length > BTM_Stamp_Length;

   --  A BTM input of a balise detected without a decoded telegram
   --  (above): the stamp, then n_bits 0
   BTM_Detection_Length : constant := BTM_Stamp_Length + 2;
   function Valid_BTM_Detection (Payload : Byte_Array) return Boolean is
     (Payload'Length = BTM_Detection_Length
      and then EVC_Bytes.Get_U16 (Payload, Payload'First + BTM_Stamp_Length)
               = 0);

   --  The BTM alarm input (above): one byte, 0 or 1
   BTM_Alarm_Length : constant := 1;
   function Valid_BTM_Alarm (Payload : Byte_Array) return Boolean is
     (Payload'Length = BTM_Alarm_Length
      and then Payload (Payload'First) <= 1);

   --  The alarm is raised (else it ended)
   function BTM_Alarm_On (Payload : Byte_Array) return Boolean is
     (Payload (Payload'First) = 1)
     with Pre => Valid_BTM_Alarm (Payload);

   --  An LTM input (above): a loop message of n_bits user bits, 1 ..
   --  LTM_Max_Bits, in (n_bits + 7) / 8 bytes behind its count
   function Valid_LTM (Payload : Byte_Array) return Boolean is
     (Payload'Length in 3 .. LTM_Max_Length
      and then EVC_Bytes.Get_U16 (Payload, Payload'First)
                 in 1 .. LTM_Max_Bits
      and then Payload'Length
                 = 2 + (Natural (EVC_Bytes.Get_U16 (Payload, Payload'First))
                        + 7) / 8);

   --  The LTM output (above): one byte, a key 0 .. 15 or LTM_No_Key
   function Valid_LTM_Key (Payload : Byte_Array) return Boolean is
     (Payload'Length = LTM_Key_Length
      and then (Payload (Payload'First) <= 15
                or else Payload (Payload'First) = LTM_No_Key));

   --  The message frame of a tagged input: NID_MESSAGE, L_MESSAGE and
   --  the rest, 3 .. 1023 bytes. Its L_MESSAGE is not the port's to
   --  check: a session's message whose length disagrees reaches the
   --  on-board, which records and reports it (8.4.4.2.1, 3.16.3.1.1 c).
   --  A message without a tag keeps its contract (Valid_RTM)
   function Valid_RTM_Frame (Payload : Byte_Array) return Boolean is
     (Payload'Length in RTM_Min_Length .. RTM_Max_Length);

   --  SUBSET-026 7.5.1.48: L_MESSAGE, bits 8 .. 17 of the message, is
   --  its length in bytes
   function Valid_RTM (Payload : Byte_Array) return Boolean is
     (Valid_RTM_Frame (Payload)
      and then Natural (Payload (Payload'First + 1)) * 4
                 + Natural (Payload (Payload'First + 2)) / 64
               = Payload'Length);

   --  Speeds, cm/s
   type Speed_Cms_T is range 0 .. 2**16 - 1;

   --  The movement the odometer sees (the byte "movement")
   type Movement_T is
     (Standstill,       -- 0: the three speeds are 0
      Towards_Cab_A,    -- 1: d_est grows
      Towards_Cab_B,    -- 2: d_est falls
      Moving_Unknown);  -- 3: moving, direction not known

   function U32_At (Payload : Byte_Array; Offset : Natural)
     return Unsigned_32
   is (EVC_Bytes.Get_U32 (Payload, Payload'First + Offset))
     with Pre => Payload'Length = Odometer_Length and then Offset <= 8;

   function U16_At (Payload : Byte_Array; Offset : Natural)
     return Unsigned_16
   is (EVC_Bytes.Get_U16 (Payload, Payload'First + Offset))
     with Pre => Payload'Length = Odometer_Length and then Offset <= 20;

   function Speed_At (Payload : Byte_Array; Offset : Natural)
     return Speed_Cms_T
   is (Speed_Cms_T (U16_At (Payload, Offset)))
     with Pre => Payload'Length = Odometer_Length and then Offset <= 16;

   function Valid_Odometer (Payload : Byte_Array) return Boolean is
     (Payload'Length = Odometer_Length
      and then Speed_At (Payload, 14) <= Speed_At (Payload, 12)
      and then Speed_At (Payload, 12) <= Speed_At (Payload, 16)
      and then Payload (Payload'First + 18) <= 3
      --  at standstill the speed is zero
      and then (if Payload (Payload'First + 18) = 0
                then Speed_At (Payload, 16) = 0)
      and then Payload (Payload'First + 19) <= 1
      --  no cold movement information, no distance
      and then (if Payload (Payload'First + 19) = 0
                then U16_At (Payload, 20) = 0));

   --  The length in metres at Offset of a TIU frame of the safe consist
   --  length (the six u16 after the value byte)
   function SCL_At (Payload : Byte_Array; Offset : Natural)
     return Unsigned_16
   is (EVC_Bytes.Get_U16 (Payload, Payload'First + Offset))
     with Pre => Payload'Length = TIU_SCL_Length and then Offset in 2 .. 12;

   --  A TIU frame of the safe consist length: available with its six
   --  lengths in range and ordered, or not available
   function Valid_TIU_SCL (Payload : Byte_Array) return Boolean is
     (Payload'Length = TIU_SCL_Length
      and then Payload (Payload'First) = 15
      and then Payload (Payload'First + 1) <= 1
      and then (Payload (Payload'First + 1) = 0
                or else (for all K in 0 .. 1 =>
                           SCL_At (Payload, 2 + 6 * K + 4) <= 4095
                           and then SCL_At (Payload, 2 + 6 * K + 2)
                                      <= SCL_At (Payload, 2 + 6 * K)
                           and then SCL_At (Payload, 2 + 6 * K)
                                      <= SCL_At (Payload, 2 + 6 * K + 4))));

   function Valid_TIU (Payload : Byte_Array) return Boolean is
     (Valid_TIU_SCL (Payload)
      or else (Payload'Length = TIU_Length
               and then Payload (Payload'First) in 1 .. 14 | 16 .. 17
               --  the direction controller, the train integrity and the
               --  type of train data entry have three values, the brake
               --  pressure and the train configuration are numbers, every
               --  other signal is 0 or 1
               and then (case Payload (Payload'First) is
                            when 6 | 14 | 16 =>
                               Payload (Payload'First + 1) <= 2,
                            when 12 | 13 => True,
                            when others =>
                               Payload (Payload'First + 1) <= 1)));

   --  The shapes of the RTM port (see the end of this package)

   RTM_Max_Sessions : constant := 2;
   type RTM_Session_T is range 1 .. RTM_Max_Sessions;

   RTM_Tag_First   : constant Byte := 16#F0#;
   RTM_Tag_Message : constant Byte := 16#F1#;
   RTM_Tag_Event   : constant Byte := 16#F2#;
   RTM_Tag_Request : constant Byte := 16#F3#;

   RTM_Event_Length : constant := 3;
   --  a connection set up with the identity of the called RBC
   RTM_Event_RBC_Length : constant := RTM_Event_Length + 4;

   type RTM_Event_T is
     (Connection_Set_Up,      -- 1
      Connection_Lost,        -- 2
      Connection_Released,    -- 3
      Set_Up_Failed,          -- 4
      Registered,             -- 5
      Registration_Failed,    -- 6
      FRMCS_Registered,       -- 7
      FRMCS_Not_Registered,   -- 8
      Message_Failed);        -- 9, with the message (Valid_RTM_Failed)

   type RTM_Request_T is
     (Request_Set_Up,         -- 1
      Request_Release,        -- 2
      Request_Registration);  -- 3

   RTM_Request_Length : constant array (RTM_Request_T) of Positive :=
     (Request_Set_Up       => 16,
      Request_Release      => 3,
      Request_Registration => 6);

   function Valid_RTM_Session (B : Byte) return Boolean is
     (B in 1 .. RTM_Max_Sessions);

   --  A tagged message: tag, session, a message of chapter 8
   function Valid_RTM_Tagged (Payload : Byte_Array) return Boolean is
     (Payload'Length > RTM_Tagged_Header + RTM_Min_Length - 1
      and then Payload (Payload'First) = RTM_Tag_Message
      and then Valid_RTM_Session (Payload (Payload'First + 1))
      and then Valid_RTM_Frame (Payload (Payload'First + RTM_Tagged_Header
                                         .. Payload'Last)));

   --  The big-endian u16 at Payload'First + Offset
   function RTM_U16 (Payload : Byte_Array; Offset : Natural) return Natural
   is (Natural (Payload (Payload'First + Offset)) * 256
       + Natural (Payload (Payload'First + Offset + 1)))
     with Pre  => Payload'Length >= 2
                  and then Offset <= Payload'Length - 2,
          Post => RTM_U16'Result <= 65_535;

   --  An event of the safe radio connection: 3 bytes, or 7 for a
   --  connection set up with the RBC identity EURORADIO reports (NID_C
   --  u16 below 1024, NID_RBC u16 below 16384: 3.18.4.3.4)
   function Valid_RTM_Event (Payload : Byte_Array) return Boolean is
     ((Payload'Length = RTM_Event_Length
       or else (Payload'Length = RTM_Event_RBC_Length
                and then Payload (Payload'First + 2) = 1
                and then RTM_U16 (Payload, 3) < 1024
                and then RTM_U16 (Payload, 5) < 16384))
      and then Payload (Payload'First) = RTM_Tag_Event
      and then Valid_RTM_Session (Payload (Payload'First + 1))
      and then Payload (Payload'First + 2) in 1 .. RTM_Event_T'Pos
                                                (FRMCS_Not_Registered) + 1);

   --  Whether a valid event reports the identity of the called RBC
   function RTM_Event_Has_RBC (Payload : Byte_Array) return Boolean is
     (Payload'Length = RTM_Event_RBC_Length)
     with Pre => Valid_RTM_Event (Payload);

   --  NID_C and NID_RBC of the identity a valid event reports
   function RTM_Event_NID_C (Payload : Byte_Array) return Natural is
     (RTM_U16 (Payload, 3))
     with Pre  => Valid_RTM_Event (Payload)
                  and then RTM_Event_Has_RBC (Payload),
          Post => RTM_Event_NID_C'Result < 1024;
   function RTM_Event_NID_RBC (Payload : Byte_Array) return Natural is
     (RTM_U16 (Payload, 5))
     with Pre  => Valid_RTM_Event (Payload)
                  and then RTM_Event_Has_RBC (Payload),
          Post => RTM_Event_NID_RBC'Result < 16384;

   --  The event 9 of a session: tag, session, 9, then the message that
   --  failed the checks of the Euroradio protocol, as received
   --  @req 3.16.3.1.1.2
   function Valid_RTM_Failed (Payload : Byte_Array) return Boolean is
     (Payload'Length > RTM_Event_Length + RTM_Min_Length - 1
      and then Payload (Payload'First) = RTM_Tag_Event
      and then Valid_RTM_Session (Payload (Payload'First + 1))
      and then Payload (Payload'First + 2)
                 = RTM_Event_T'Pos (Message_Failed) + 1
      and then Valid_RTM_Frame (Payload (Payload'First + RTM_Event_Length
                                         .. Payload'Last)));

   --  An RTM input: a message without a tag, a tagged message, an event
   --  or a message that failed the Euroradio check
   --  @req 3.16.3.1.1.2
   function Valid_RTM_Input (Payload : Byte_Array) return Boolean is
     (Payload'Length >= RTM_Min_Length
      and then (if Payload (Payload'First) < RTM_Tag_First
                then Valid_RTM (Payload)
                else Valid_RTM_Tagged (Payload)
                     or else Valid_RTM_Event (Payload)
                     or else Valid_RTM_Failed (Payload)));

   --  The session of a valid RTM input (1 for a message without a tag)
   function RTM_Session (Payload : Byte_Array) return RTM_Session_T is
     (if Payload (Payload'First) < RTM_Tag_First then 1
      else RTM_Session_T (Payload (Payload'First + 1)))
     with Pre => Valid_RTM_Input (Payload);

   --  The event of a valid RTM event input
   function RTM_Event (Payload : Byte_Array) return RTM_Event_T is
     (RTM_Event_T'Val (Payload (Payload'First + 2) - 1))
     with Pre => Valid_RTM_Event (Payload);

   --  The message of a valid RTM input that is not an event
   function RTM_Message (Payload : Byte_Array) return Byte_Array is
     (if Payload (Payload'First) < RTM_Tag_First then Payload
      else Payload (Payload'First + RTM_Tagged_Header .. Payload'Last))
     with Pre  => Valid_RTM_Input (Payload)
                  and then not Valid_RTM_Event (Payload)
                  and then not Valid_RTM_Failed (Payload),
          Post => Valid_RTM_Frame (RTM_Message'Result);

   --  True when Payload has the documented shape of an input on Port
   function Valid_Input (Port : Port_T; Payload : Byte_Array) return Boolean
   is (case Port is
          when BTM      => Valid_BTM_Input (Payload)
                           or else Valid_BTM_Detection (Payload)
                           or else Valid_BTM_Alarm (Payload),
          when RTM      => Valid_RTM_Input (Payload),
          when Odometer => Valid_Odometer (Payload),
          when TIU      => Valid_TIU (Payload),
          when DMI      => EVC_DMI_Port.Valid_Input_Frame (Payload),
          when LTM      => Valid_LTM (Payload),
          --  no input is defined on these ports (see above)
          when ATO | JRU => False);

   --  Decoded inputs

   --  One odometer sample. The counters are kept as they came, the
   --  on-board takes their differences (EVC_Odometry).
   type Odometer_Sample_T is record
      D_Est, Over, Under  : Unsigned_32;
      V_Est, V_Min, V_Max : Speed_Cms_T;
      Movement            : Movement_T;
      Cold_Available      : Boolean;
      Cold_Distance       : Unsigned_16;
   end record;

   --  Nothing measured
   Standstill_Sample : constant Odometer_Sample_T :=
     (D_Est | Over | Under  => 0,
      V_Est | V_Min | V_Max => 0,
      Movement              => Standstill,
      Cold_Available        => False,
      Cold_Distance         => 0);

   function To_Odometer (Payload : Byte_Array) return Odometer_Sample_T is
     (D_Est          => U32_At (Payload, 0),
      Over           => U32_At (Payload, 4),
      Under          => U32_At (Payload, 8),
      V_Est          => Speed_At (Payload, 12),
      V_Min          => Speed_At (Payload, 14),
      V_Max          => Speed_At (Payload, 16),
      Movement       => Movement_T'Val (Payload (Payload'First + 18)),
      Cold_Available => Payload (Payload'First + 19) = 1,
      Cold_Distance  => U16_At (Payload, 20))
     with Pre => Valid_Odometer (Payload);

   --  SUBSET-034 2.5.1: one cab status input per cab ("cab active" is
   --  "desk open" in SUBSET-026); the others are conditions of 4.6.3
   type TIU_Signal_T is
     (Cab_A_Active,
      Cab_B_Active,
      Sleeping_Requested,
      Passive_Shunting_Permitted,
      Non_Leading_Permitted,
      --  added by supervision (see the end of this package)
      Direction_Controller,
      Regenerative_Brake_Active,
      Eddy_Current_Brake_Active,
      Magnetic_Shoe_Brake_Active,
      EP_Brake_Active,
      Additional_Brake_Active,
      Brake_Pressure,
      --  the train configuration of the procedures (see the end of
      --  this package)
      Train_Configuration,
      --  the train integrity of an external source (SUBSET-026
      --  3.6.5.2.1, Table 2c [3], [4], [6]): value 0 "train integrity
      --  status unknown", 1 "train integrity confirmed", 2 "train
      --  integrity lost"; each input is one reception of that
      --  information
      Train_Integrity,
      --  the safe consist length of an external source
      --  (SUBSET-026 3.18.3.2 b) 1st bullet, 3.18.3.2.4; SUBSET-034 is
      --  not in this repository, so the frame is ours). Its frame is
      --  TIU_SCL_Length bytes: signal 15, value u8 (0 the information
      --  is not available, 1 available), then six u16 (little endian,
      --  as every u16 of the ports) in metres (0 .. 4095, the range of
      --  L_CONSIST* of packet 10, 7.5.1.42): the nominal, minimum and
      --  maximum consist length in front of the engine, then the same
      --  in rear of it, min <= nom <= max on each side. "In front of
      --  the engine" is the side of the active cab (3.18.3.5,
      --  7.5.1.42.3). The lengths of a frame with value 0 are not read.
      Safe_Consist_Length,
      --  the type of train data entry (SUBSET-034 2.6.1.1, a three state
      --  input): signal 16, value 0 fixed, 1 flexible, 2 switchable (the
      --  coding of M_TRAIN_DATA_ENTRY, SUBSET-027 4.2.4.41); a frame with
      --  another value is refused. Unknown until the first input
      Train_Data_Entry_Type,
      --  the traction status (SUBSET-034 2.5.4.1, a two state input):
      --  signal 17, value 1 on, 0 off; unknown until the first input
      Traction_Status);

   type TIU_Input_T is record
      Signal : TIU_Signal_T;
      Value  : Boolean;
   end record;

   function To_TIU (Payload : Byte_Array) return TIU_Input_T is
     (Signal => TIU_Signal_T'Val (Payload (Payload'First) - 1),
      Value  => Payload (Payload'First + 1) = 1)
     with Pre => Valid_TIU (Payload);

   --  JRU event 32, a change of the stored
   --  information (EVC_Stored_Information). Byte 2 the information: 1
   --  national values, 2 SSP, 3 gradients, 4 axle load speed profile,
   --  5 TSR, 6 default gradient for TSR, 7 movement authority, 8
   --  signalling related speed restriction, 9 track conditions, 10
   --  change of traction system, 11 big metal masses, 12 route
   --  suitability, 13 mode profile, 14 level crossing, 15 adhesion, 16
   --  a balise group, 17 speed restriction to ensure a permitted braking
   --  distance, 18 station platforms and 19 allowed current consumption.
   --  Byte 3 the change: 1 stored (byte 4: the number of
   --  the group message mod 256; a TSR its NID_TSR, an LX its NID_LX,
   --  V_MAIN its value), 2 deleted or revoked (byte 4: the NID_TSR), 3
   --  rejected (an MA its SSP and gradients do not cover, 3.7.2.3), 4
   --  section time-out (byte 4: the section), 5 End Section time-out, 6
   --  overlap time-out, 7 LOA speed time-out, 8 MA shortened, 9 national
   --  values applicable, 10 national values back to the defaults, 11
   --  trip order (V_MAIN 0), 12 the information of a group could not be
   --  kept (no origin left), 13 TSRs deleted with the orientation, 14
   --  the speed restrictions to ensure a permitted braking distance
   --  computed again, an input changed (3.11.11.3; byte 4: the number of
   --  sections).

   JRU_Stored_Information : constant := 32;

   --  The supervision (SUBSET-026 3.13 and 3.14)

   --  TIU inputs 6 to 12 (SUBSET-034):
   --     6 the direction controller of the active desk (2.5.2): value 0
   --       neutral, 1 forward, 2 reverse; unknown until the first input
   --       (then the roll away protection does not run, 3.14.2.1);
   --     7 regenerative, 8 eddy current, 9 magnetic shoe, 10 Ep brake
   --       active (the special brake status, 2.3.6), 11 additional brake
   --       active (2.3.7): value 0 or 1, "not active" until an input;
   --     12 the brake pressure (2.3.2, the service brake feedback of
   --       3.13.2.2.7.3 and A.3.10): value in units of 4 kPa (0 .. 1020
   --       kPa); unknown until the first input.

   --  The raw value byte of a TIU input
   function TIU_Value (Payload : Byte_Array) return Byte is
     (Payload (Payload'First + 1))
     with Pre => Valid_TIU (Payload);

   --  TIU output (TIU_Output_Length bytes), the commands to the train
   --  (SUBSET-034 2.3.3 emergency brake command EBC, 2.3.1 service brake
   --  command SBC, 2.4.9 traction cut-off TCO): commands u8 (bit 0 EBC
   --  "emergency brake commanded", bit 1 SBC "service brake commanded",
   --  bit 2 TCO "cut off traction"; a bit at 0 is the other value of the
   --  signal), reasons u16 little endian (why the brakes are commanded,
   --  one bit per reason: bit 0 the speed and distance monitoring,
   --  3.13.10; bit 1 the service brake failed, 3.14.1.2; bit 2 roll away
   --  protection, 3.14.2; bit 3 unauthorised direction movement
   --  protection, 3.14.3; bit 4 standstill supervision, 4.4.7.1.5;
   --  bit 5 the service brake of a level transition not acknowledged,
   --  3.14.1.7.2, 5.10.4.2; bit 6 the emergency brake that System Failure
   --  commands permanently, 4.4.5.1.2, entered by 4.6.3 [84], and of the
   --  last record EVC_Core.Enter_Failure leaves); bit 7 the
   --  train trip, 3.14.1.3, 4.4.13.1.2; bit 8 an acknowledgement of a
   --  mode or of a text message ordered by trackside missing, 3.14.1.7.3,
   --  3.14.1.7.5; bit 9 another brake reason of the procedures: the
   --  service brake of a linking reaction 3.14.1.6, the reverse movement
   --  distances of PT and RV 3.14.1.7.1 and 3.14.1.7.4, the Train Data
   --  changed by another source 5.17.2.2 S2, S4). Sent in every cycle
   --  while the on-board runs, the zero command included; a failure
   --  leaves one last record, the emergency brake with bit 6
   --  (EVC_Core.Enter_Failure), and the port falls silent; in IS no
   --  brake is commanded (4.4.3.1.1), and in SL, NL and PS a failure
   --  leaves no record (4.4.6.1.6, 4.4.15.1.5, 4.4.20.1.10: if possible,
   --  the train must not be stopped by such a fault).
   --  The host's part (assumptions of the platform, not proved here;
   --  ports/tms570/README.md):
   --  - a watchdog apart from the on-board's software supervises these
   --    records, and no record within its period means the emergency
   --    brake commanded (SUBSET-034 2.3.3.3.1) until the on-board
   --    restarts. The period is the platform's, from its cycle time and
   --    its safety case: no clause of SUBSET-026, SUBSET-034 or
   --    SUBSET-041 fixes it;
   --  - the watchdog's brake is gated by the train interface inputs that
   --    put the on-board in SL, NL and PS: it is not applied while
   --    Sleeping_Requested has the value "Sleeping requested" (SUBSET-034
   --    2.2.1), Passive_Shunting_Permitted "Passive shunting permitted"
   --    (2.2.2) or Non_Leading_Permitted "Non-leading permitted" (2.2.3).
   --    The modes' clauses above support it; that the gate is these
   --    inputs is the platform's own design (each input is one of the
   --    conditions of the transition, SUBSET-034 2.2.1.2, 2.2.2.2,
   --    2.2.3.2, and no clause names a watchdog);
   --  - from power-up until the first command record the emergency brake
   --    is applied: the output is de-energised until the on-board
   --    commands it (the platform's own; SUBSET-034 2.3.3.1 defines the
   --    two values only);
   --  - a host that takes the outputs later than the watchdog's period
   --    trips the watchdog: the emergency brake, the safe reaction (the
   --    period being the platform's quantity). A host that takes them
   --    less often than once a cycle but within the period sees the
   --    latest command only (a record not taken is replaced,
   --    EVC_Outbox.Put_TIU_Command);
   --  - the host's buffer: a take moves whole records in their order, and
   --    a record that does not fit stays queued with those behind it. A
   --    buffer smaller than a record queued therefore takes nothing from
   --    that record on, and the command record behind it is never taken:
   --    the watchdog brakes. A buffer of EVC_Outbox.Capacity +
   --    EVC_Outbox.TIU_Command_Room bytes (2054) takes everything queued
   --    in one take (EVC_Core.Take_Outputs); the hosts of this repository
   --    take with that buffer (Sim_Onboard_Env) or a larger one taken
   --    until empty (S076_Bench).
   --  Its first byte is never TIU_TC_Tag (the second TIU output,
   --  at the end of this package, which a host tells apart by it:
   --  Is_TIU_TC_Output).
   TIU_Output_Length : constant := 3;
   TIU_EBC : constant Byte := 1;
   TIU_SBC : constant Byte := 2;
   TIU_TCO : constant Byte := 4;

   subtype TIU_Reasons_T is Unsigned_16;
   TIU_Reason_Speed_Distance : constant TIU_Reasons_T := 1;
   TIU_Reason_SB_Failed      : constant TIU_Reasons_T := 2;
   TIU_Reason_Roll_Away      : constant TIU_Reasons_T := 4;
   TIU_Reason_Direction      : constant TIU_Reasons_T := 8;
   TIU_Reason_Standstill     : constant TIU_Reasons_T := 16;
   TIU_Reason_Level_Ack      : constant TIU_Reasons_T := 32;
   TIU_Reason_Failure        : constant TIU_Reasons_T := 64;
   TIU_Reason_Trip           : constant TIU_Reasons_T := 128;
   TIU_Reason_Ack_Missing    : constant TIU_Reasons_T := 256;
   TIU_Reason_Procedure      : constant TIU_Reasons_T := 512;

   subtype TIU_Output_T is Byte_Array (1 .. TIU_Output_Length);

   function TIU_Output (Commands : Byte; Reasons : TIU_Reasons_T)
     return TIU_Output_T is
     ((1 => Commands,
       2 => Byte (Reasons and 16#FF#),
       3 => Byte (Shift_Right (Reasons, 8))));

   --  JRU events of the supervision (the record of the header):
   --     20 brake commands changed: byte 2 the commands of the TIU
   --        output (bits 0 to 2) with the reasons bits 8 to 12 in its bits
   --        3 to 7, byte 3 the reasons bits 0 to 7, byte 4 the
   --        supervision status (Status_T'Pos);
   --     21 speed and distance monitoring changed: monitoring u8 (0 CSM,
   --        1 TSM, 2 RSM), status u8 (0 NoS .. 4 IntS), MRDT u8 (the
   --        number of the most relevant displayed target);
   --     22 overrun: u8 1 the min safe front end (level 2) or the min
   --        safe antenna position (level 1) passed the EOA or the LOA
   --        (3.13.10.2.6 a, 3.13.10.2.7: the trip), 2 the max safe
   --        front end passed the SvL.
   JRU_Brake_Commands : constant := 20;
   JRU_Supervision    : constant := 21;
   JRU_Overrun        : constant := 22;

   --  Added with the installation configuration

   --  JRU event 33, the installation configuration (EVC_Config), recorded
   --  at the first cycle after EVC_Core.Configure: u8 1 the image was
   --  loaded and is the configuration now, 2 it was refused and the
   --  previous configuration stays; u8 the outcome (EVC_Config.Status_T
   --  'Pos: 0 accepted, 1 truncated, 2 bad magic, 3 bad version, 4 bad
   --  length, 5 bad CRC, 6 a field out of range, 7 Table 3 of
   --  3.13.2.2.6.1 violated, 8 refused because the on-board is not in
   --  No Power); u8 the images refused since the start, saturating at
   --  255.
   JRU_Configuration : constant := 33;

   --  Modes and levels, procedures

   --  JRU event 40, the levels (EVC_Levels: the kinds of byte 2 and the
   --  bytes 3 and 4 are listed there): a level switched, an order stored
   --  or deleted, the acknowledgement of a level transition asked or
   --  given, the service brake of 5.10.4.2.
   --  JRU event 41, the mission (EVC_Mission): the driver ID, the train
   --  running number, the Train Data and the SR data entered or refused,
   --  'Start', a mode proposed and acknowledged, the start of mission
   --  engaged or ended, a mission started or ended (5.4.6, 5.5).
   --  Event 32, change 15: an information of a group rejected by the
   --  filters of 4.8 (EVC_Stored_Information).
   JRU_Levels  : constant := 40;
   JRU_Mission : constant := 41;

   --  JRU event 23, the procedures (EVC_Procedures: byte 2 the kind,
   --  bytes 3 and 4 its details, see Event_Trip .. Event_PT_Distance
   --  there); JRU event 24, the text messages (EVC_Text_Messages: byte 2
   --  1 displayed, 2 removed, 3 acknowledged, 4 rejected (3.12.3.5.3),
   --  5 its brake commanded; byte 3 the id of MSG_TEXT mod 256, byte 4
   --  the class, 0 fixed, 1 plain)
   JRU_Procedures    : constant := 23;
   JRU_Text_Messages : constant := 24;

   --  TIU input 13, the train data from the train interface (SUBSET-034
   --  2.6.3, 2.6.4: "other train data information", the "type of train
   --  configuration" of 2.6.4.2), for the procedure "Changing Train Data
   --  from sources different from the driver" (SUBSET-026 5.17): value
   --  u8, bits 0 to 5 the train configuration, bit 6 the Train Data it
   --  changes need the driver's validation (5.17.2.2 D0), bit 7 they
   --  concern the train category, the axle load category, the traction
   --  systems accepted or the loading gauge (D1); which data a
   --  configuration changes, and whether they need validation, is the
   --  specific train implementation's (D0), which this input states.
   --  A value that differs from the last one received is "new input
   --  information received" (5.17.3.1); the first one after power-up is
   --  not.
   TIU_Config_Validation : constant Byte := 64;
   TIU_Config_Category   : constant Byte := 128;

   --  The second TIU output, the information for an external function
   --  related to the track conditions (SUBSET-026 3.12.1.5 b, 5.20;
   --  SUBSET-034 2.3.4 special brake inhibition area, 2.4.1 change of
   --  traction system, 2.4.2 powerless section with pantograph to be
   --  lowered, 2.4.4 air tightness area, 2.4.7 powerless section with
   --  main power switch to be switched off), TIU_TC_Header_Length +
   --  count * TIU_TC_Entry_Length bytes (its first byte, the tag, tells
   --  it from the commands): tag u8 TIU_TC_Tag, version u8 1, count u8 (0 ..
   --  TIU_TC_Max), then per item: kind u8 (1 pantograph, 2 main power
   --  switch, 3 air tightness, 4 regenerative brake, 5 eddy current
   --  brake for service braking, 6 eddy current brake for emergency
   --  braking, 7 magnetic shoe brake, 8 change of traction system, 9
   --  change of allowed current consumption (2.4.10), 10 station
   --  platform (2.4.6)), id
   --  u8 (the number of the condition, as on the DMI: the same area
   --  keeps it), to_start i32 and to_end i32 (the remaining distances in
   --  cm of SUBSET-034, 5.20.1.2: positive while the train end is in rear
   --  of the location; TIU_TC_None when not generated: 5.20.2.4 ...),
   --  value u16 (a change of traction system: M_VOLTAGE * 1024 +
   --  NID_CTRACTION; of allowed current consumption: M_CURRENT; a station
   --  platform: M_PLATFORM * 4 + Q_PLATFORM, its height and its side;
   --  0 otherwise). Sent in every cycle while an item is
   --  generated, and once with count 0 when the last one ends (5.20.2.5,
   --  5.20.2.8 ...); the nearest items first, at most TIU_TC_Max.
   TIU_TC_Tag           : constant Byte := 16#54#;
   TIU_TC_Header_Length : constant := 3;
   TIU_TC_Entry_Length  : constant := 12;
   TIU_TC_Max           : constant := 8;
   TIU_TC_None          : constant := 16#7FFF_FFFF#;

   --  A TIU output (of the on-board) is the track condition output
   --  rather than the commands
   function Is_TIU_TC_Output (Payload : Byte_Array) return Boolean is
     (Payload'Length >= TIU_TC_Header_Length
      and then Payload (Payload'First) = TIU_TC_Tag);

   --  The third TIU output (TIU_RS_Length bytes), the remote shunting
   --  information (SUBSET-034 2.2.6, a two state output; 4.4.8.1.4,
   --  4.4.21.1.13): the tag TIU_RS_Tag, then a byte: bit 0 (TIU_RS_Ready)
   --  "ERTMS/ETCS on-board is in a mode permitting remote shunting", at 0
   --  "not in a mode permitting remote shunting"; bit 1 (TIU_RS_Opposite),
   --  with bit 0 in Supervised Manoeuvre, the engine orientation opposite
   --  to the direction of the Movement Authority, at 0 the same. Sent
   --  when it changes; before the first, not permitting. Decision: an
   --  output of its own beside the commands, whose length of 3 the hosts
   --  and the test helpers key on (a host that does not know the tag
   --  ignores it: neither TIU_Output_Length nor Is_TIU_TC_Output)
   TIU_RS_Tag      : constant Byte := 16#52#;
   TIU_RS_Length   : constant := 2;
   TIU_RS_Ready    : constant Byte := 1;
   TIU_RS_Opposite : constant Byte := 2;

   subtype TIU_RS_Output_T is Byte_Array (1 .. TIU_RS_Length);

   function TIU_RS_Output (Info : Byte) return TIU_RS_Output_T is
     ((1 => TIU_RS_Tag, 2 => Info));

   --  The RTM port in both directions

   --  Euroradio (SUBSET-037, SUBSET-038) is outside the on-board
   --  (doc/EVC-PLAN.md §13, decision 1): the port carries the
   --  application messages of chapter 8 and the events of the safe radio
   --  connection, per communication session (3.5; two sessions, for the
   --  RBC handover of 3.15.1: session 1 and 2, whatever RBC each is
   --  with; EVC_Radio). A first byte from RTM_Tag_First on is a tag: no
   --  NID_MESSAGE of chapter 8 is that high (track to train 2 .. 45,
   --  train to track 129 .. 159).
   --
   --  RTM inputs:
   --    a message without a tag (the untagged format above): the
   --       message of session 1. Its first byte, NID_MESSAGE, is below
   --       RTM_Tag_First.
   --    RTM_Tag_Message u8, session u8 (1 .. RTM_Max_Sessions), then one
   --       message of chapter 8 as above: the message received on that
   --       session.
   --    RTM_Tag_Event u8, session u8, event u8 (RTM_Event_T'Pos + 1), 3
   --       bytes: what the radio tells of the safe radio connection of
   --       the session (3.5.3.7 a, b, 3.5.4.1, 3.5.4.2, 3.5.5.2 c) or of
   --       the registration of its mobile to the radio network (3.5.6):
   --       1 the safe radio connection is set up, 2 it is lost (not
   --       ordered: 3.5.4.1), 3 it is released (by the trackside, or the
   --       release the on-board requested is done), 4 setting it up
   --       failed (3.5.3.7 a: "immediately ... repeated"), 5 the mobile
   --       of the session is registered to the radio network ordered, 6
   --       the registration failed; 7 the FRMCS on-board is registered
   --       to the FRMCS Radio Network, 8 it is not (3.5.6.1.3: the FRMCS
   --       on-board reports either continuously from its power-up; its
   --       first report since the power-up of the ETCS on-board is its
   --       detection as connected, the start of the time of 5.4.3.2 S4
   --       E71). The FRMCS on-board is one for the train (3.5.6.1.2):
   --       events 7 and 8 name no session, their session byte (1 .. 2)
   --       is not read.
   --    RTM_Tag_Event u8, session u8, 1, NID_C u16, NID_RBC u16, 7 bytes:
   --       the safe radio connection is set up with the RBC of that
   --       identity, as EURORADIO reports it (3.18.4.3.4: stored when the
   --       driver chose the EIRENE short number); the 3 byte form leaves
   --       the identity unknown.
   --    RTM_Tag_Event u8, session u8, 9, then one message of chapter 8
   --       as above: a message received on that session that failed the
   --       checks of the Euroradio protocol (3.16.3.1.1 a), its bytes as
   --       received. Decision: the radio hands the bytes over with the
   --       event, so that the on-board records the message received
   --       (SUBSET-027 4.2.4.9, the record 9) before it reports it
   --       inconsistent (M_ERROR 3, 3.16.3.1.1.2); the message is not
   --       evaluated, its time stamp is not taken (3.16.3.4.1: not a
   --       message received for the supervision of the safe radio
   --       connection). Event 9 has no 3 byte form.
   --    The core takes, in each cycle, the events latched since the last
   --    one before the messages (an event and a message latched between
   --    the same two cycles: the event first).
   --
   --  RTM outputs (records of EVC_Outbox, port RTM):
   --    RTM_Tag_Message u8, session u8, then one train to track message of
   --       chapter 8 (NID_MESSAGE, L_MESSAGE, T_TRAIN, ...): to be sent
   --       on that session.
   --    RTM_Tag_Request u8, session u8, request u8, then by request:
   --       1 set up a safe radio connection (3.5.3.7 a): NID_C u16,
   --         NID_RBC u16, NID_RADIO u64 (as coded in 7.5.1.86, the
   --         special values of 3.5.3.13 and 3.5.3.15 included), radio
   --         system u8 (0 GSM-R, 1 FRMCS: 3.5.3.7.1), 16 bytes in all;
   --       2 release the safe radio connection (3.5.3.7.3, 3.5.3.8,
   --         3.5.5.2 c), 3 bytes;
   --       3 register the mobile of the session to the GSM-R radio
   --         network NID_MN u24 (3.5.6.1, 3.5.6.5), 6 bytes.
   --    Several outputs of a cycle leave in the order they were queued
   --    (EVC_Radio.Send and the requests).

   --  (the declarations of the RTM port are with the shapes, ahead of
   --  Valid_Input)

end EVC_Ports;
