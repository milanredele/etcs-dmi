--  ETCS on-board (EVC)
--  What the on-board received from the track: the last telegram and the
--  last radio message it accepted, the loop message of the cycle, and the
--  rejections by reason.
--
--  EVC_Core hands over the BTM, RTM and LTM inputs of a cycle at
--  Read_Ports. A telegram is parsed by ETCS_Telegram, a radio message by
--  ETCS_Message, a loop message by ETCS_Loop_Message; each is kept as its
--  bits plus the index of its packets (the memory model of
--  doc/EVC-PLAN.md §2: a packet is decoded on demand, Open_*_Packet
--  then the Decode of its package). The last
--  accepted one of each is kept; the other units read it from here.
--
--  A radio message is read as sent by the peer of its session (an RBC
--  or an RIU, EVC_Radio.Info (S).Peer): a message or packet its peer
--  does not send is rejected (Wrong_Sender, 8.5.3, 7.4.2).
--
--  Every rejection reason is counted, among them a spare value of a
--  variable (Invalid_Value, SUBSET-026 3.16.1.1.1: the information is
--  not kept; the reaction of 3.16.2 / 3.16.3 is not this unit's).

pragma Unevaluated_Use_Of_Old (Allow);

with ETCS_Bits;
with ETCS_Catalogue;
with ETCS_Loop_Message;
with ETCS_Message;
with ETCS_Message_Catalogue;
with ETCS_Packet_Index;
with ETCS_Telegram;
with ETCS_Variables;
with EVC_Bytes;
with EVC_Ports;
with Interfaces;

--  @req A.3.3.2, 4.8.2.2, 4.8.2.3
package EVC_Received
  with SPARK_Mode => On,
       Abstract_State => Store,
       Initializes => Store
is

   use type ETCS_Message.Status_T;
   use type ETCS_Telegram.Status_T;
   use type ETCS_Loop_Message.Status_T;
   use type ETCS_Message.Message_T;

   --  Nothing received, nothing counted
   procedure Clear
     with Global => (Output => Store),
          Post => not Has_Telegram
                  and then not Has_Message
                  and then not Has_Loop_Message
                  and then (for all S in ETCS_Telegram.Status_T =>
                              Telegram_Count (S) = 0)
                  and then (for all S in ETCS_Message.Status_T =>
                              Message_Count (S) = 0);

   --  A BTM input of the documented shape (EVC_Ports: n_bits u16, then
   --  the bits): parse it, count it by status, keep it when accepted
   procedure Receive_Telegram (Payload : EVC_Bytes.Byte_Array;
                               Status  : out ETCS_Telegram.Status_T)
     with Global => (In_Out => Store),
          Pre => EVC_Ports.Valid_BTM (Payload),
          Post => (if Status = ETCS_Telegram.Accepted then Has_Telegram)
                  and then (if Has_Telegram'Old then Has_Telegram)
                  and then Has_Message = Has_Message'Old;

   --  An RTM input of the documented shape (a radio message, track to
   --  train) from a Sender (the peer of its session: an RBC, or an RIU)
   --  of the system version of M_VERSION code Version
   --  (EVC_Core.Inputs.Message_Version; 3.0 by default): parse it, count
   --  it by status, keep it when accepted
   --  @req 8.5.3 Table, 8.4.4.4.1 Table
   procedure Receive_Message (Payload : EVC_Bytes.Byte_Array;
                              Status  : out ETCS_Message.Status_T;
                              Version : Natural := 48;
                              Sender  : ETCS_Catalogue.Sender_T :=
                                ETCS_Catalogue.RBC)
     with Global => (In_Out => Store),
          Pre => EVC_Ports.Valid_RTM (Payload),
          Post => (if Status = ETCS_Message.Accepted then Has_Message)
                  and then (if Has_Message'Old then Has_Message)
                  and then Has_Telegram = Has_Telegram'Old;

   --  Telegrams and messages received with this status since Clear
   --  (saturating)
   function Telegram_Count (S : ETCS_Telegram.Status_T) return Natural
     with Global => Store;
   function Message_Count (S : ETCS_Message.Status_T) return Natural
     with Global => Store;

   function Has_Telegram return Boolean
     with Global => Store;
   function Has_Message return Boolean
     with Global => Store;

   --  The codec read the header of a telegram of this status
   --  (ETCS_Telegram.Parse)
   function Header_Read (S : ETCS_Telegram.Status_T) return Boolean is
     (S not in ETCS_Telegram.Too_Long | ETCS_Telegram.Bad_Length
             | ETCS_Telegram.Truncated);

   --  The header of the last telegram refused whose header was read
   --  (3.16.1.1: EVC_Position.Receive_Refused)
   function Refused_Header return ETCS_Telegram.Header_T
     with Global => Store;

   --  The last telegram and message accepted (empty ones before)
   function Last_Telegram return ETCS_Telegram.Telegram_T
     with Global => Store;
   function Last_Message return ETCS_Message.Message_T
     with Global => Store;

   --  The last message accepted read in place (Last_Message
   --  returns about 1.6 KB by value): its kind, the value of the first
   --  field Var (ETCS_Message.Value), its copy into M
   function Last_Kind return ETCS_Message_Catalogue.Message_Kind_T
     with Global => Store;
   function Last_Value (Var : ETCS_Variables.Variable_T)
     return Interfaces.Unsigned_64
     with Global => Store;
   --  The value of the field I (in the order of the message,
   --  for a variable the message has twice: T_TRAIN of 27, 28)
   function Last_Field (I : ETCS_Message_Catalogue.Field_Index_T)
     return Interfaces.Unsigned_64
     with Global => Store;
   function Last_Packet_Count return Natural
     with Global => Store,
          Post => Last_Packet_Count'Result = Last_Message.Count;
   --  the packets of the last message whose NID_PACKET
   --  chapter 7 does not define (the codec skips them by L_PACKET)
   function Last_Unknown_Packets return Natural
     with Global => Store;

   --  Whether the system version of the M_VERSION code Version only
   --  differs by Y from the highest of the on-board, 3.0 (3.17.3.11)
   function Higher_Y (Version : Natural) return Boolean is
     (Version / 16 = 3 and then Version mod 16 > 0);

   --  The last telegram, or the last message received from an RBC of
   --  the M_VERSION code Version, accepted by the codec but not usable
   --  as a whole: a packet number the list of the sender's version does
   --  not have (7.3.3.4: like a spare value), unless that version only
   --  differs by Y (3.17.3.11 a), c)); or a packet in a layout of an
   --  older version whose translation is not built
   --  (EVC_Air_Gap.Translated; 3.17.3.5 b), 3.16.1.1). Packet 76 of
   --  X = 1 is counted apart and is no reason (6.6.3.1.1.1). The
   --  condition of 3.17.3.11 c) on the message is the codec's:
   --  ETCS_Message.Parse accepts an unknown packet only after the
   --  mandatory ones of a message that takes optional packets (8.4.4.4.1,
   --  the catalogue's optional rules), else Packet_Not_Allowed (M_ERROR 3
   --  for an RBC of any version); a message reaching this with an
   --  unknown packet is one that takes optional packets
   --  @req 7.3.3.4
   function Last_Telegram_Unusable return Boolean
     with Global => Store;
   function Last_Message_Unusable (Version : Natural) return Boolean
     with Global => Store;

   --  Whether the text packets of the last message accepted carry their
   --  levels in the coding before 4.0.0: the sender's version, by which
   --  the message was read, and its kind (an RBC) by
   --  ETCS_Packet_Index.Old_Level_Coding
   function Last_Old_Level_Coding return Boolean
     with Global => Store;

   --  The M_VERSION code by which the last message accepted was read (its
   --  sender's version)
   function Last_Version return Natural
     with Global => Store;

   --  The header of the last telegram accepted
   function Last_Telegram_Header return ETCS_Telegram.Header_T
     with Global => Store;
   function Last_Packet_Kind (I : Positive)
     return ETCS_Catalogue.Packet_Kind_T
     with Global => Store,
          Pre => I <= Last_Packet_Count;

   --  The layout packet I of the last message was received in, by the
   --  version of its sender (ETCS_Packet_Index.Entry_T.Layout)
   function Last_Packet_Layout (I : Positive)
     return ETCS_Catalogue.Layout_T
     with Global => Store,
          Pre => I <= Last_Packet_Count;
   procedure Copy_Message (M : out ETCS_Message.Message_T)
     with Global => Store,
          Post => M = Last_Message;

   --  A reader on packet I of the last telegram or message accepted
   procedure Open_Telegram_Packet (I : Positive;
                                   R : in out ETCS_Bits.Reader)
     with Global => Store,
          Pre => I <= Last_Telegram.Count;
   procedure Open_Message_Packet (I : Positive;
                                  R : in out ETCS_Bits.Reader)
     with Global => Store,
          Pre => I <= Last_Message.Count;

   --  The loop message (ETCS_Loop_Message), a third store beside the
   --  telegram and the radio message: the one accepted in the cycle, held
   --  until the next cycle's loop messages are read (Drop_Loop_Message)

   --  An LTM input of the documented shape (EVC_Ports: n_bits u16, then
   --  the bits): parse it in place, judge whether it is usable as a whole
   --  (Unusable: an unknown packet when its version differs from the
   --  highest of the on-board by more than Y, 3.17.3.11 a), 7.3.3.4; a
   --  packet in an older layout not translated, 3.17.3.6 a), 3.16.1.1),
   --  count it by status, hold it when accepted; a message refused leaves
   --  nothing held
   --  @req 3.17.3.11 a)
   procedure Receive_Loop_Message (Payload : EVC_Bytes.Byte_Array;
                                   Status  : out ETCS_Loop_Message.Status_T)
     with Global => (In_Out => Store),
          Pre => EVC_Ports.Valid_LTM (Payload),
          Post => Has_Loop_Message = (Status = ETCS_Loop_Message.Accepted)
                  and then Has_Telegram = Has_Telegram'Old
                  and then Has_Message = Has_Message'Old;

   --  The cycle that held a loop message is over
   procedure Drop_Loop_Message
     with Global => (In_Out => Store),
          Post => not Has_Loop_Message
                  and then Has_Telegram = Has_Telegram'Old
                  and then Has_Message = Has_Message'Old;

   function Has_Loop_Message return Boolean
     with Global => Store;

   --  Loop messages received with this status since Clear (saturating)
   function Loop_Count (S : ETCS_Loop_Message.Status_T) return Natural
     with Global => Store;

   --  The header of the last loop message whose header was read
   --  (ETCS_Loop_Message.Header_Read), held or not
   function Loop_Header return ETCS_Loop_Message.Header_T
     with Global => Store;

   --  The packets of the loop message held (0 when none is)
   function Loop_Packet_Count return Natural
     with Global => Store,
          Post => Loop_Packet_Count'Result <= ETCS_Loop_Message.Max_Packets
                  and then (if not Has_Loop_Message
                            then Loop_Packet_Count'Result = 0);

   --  Packet I of the loop message held: its number, kind and layout
   function Loop_Packet (I : Positive) return ETCS_Packet_Index.Entry_T
     with Global => Store,
          Pre => I <= Loop_Packet_Count;

   --  A reader on packet I of the loop message held
   procedure Open_Loop_Packet (I : Positive; R : in out ETCS_Bits.Reader)
     with Global => Store,
          Pre => I <= Loop_Packet_Count;

end EVC_Received;
