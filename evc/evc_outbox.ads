--  ETCS on-board (EVC)
--  The bounded queue of the outputs of the on-board.
--
--  An output is a record (port, payload). The queue holds the records
--  serialised as they leave the on-board (EVC_Core.Take_Outputs):
--     port   u8  (EVC_Ports.Port_T'Pos)
--     length u16 (little endian, the payload length)
--     payload
--  Capacity bytes of static storage; a record that does not fit is
--  dropped whole and counted (Dropped), the queue never overflows. The
--  records of a failure's own events have room of their own beside it,
--  the state Room (Failure_Room bytes, Flush_Failure_Message): Take
--  gives them after the queue's records.
--  The record of the commands to the train interface (port TIU,
--  EVC_Ports.TIU_Output_T) is held apart, in the state Command: it is
--  never dropped, a later one replaces one not taken yet (the TIU output
--  is a state, the latest command is the one in force), and Take gives
--  it at the place of the first one among the other records.

pragma Unevaluated_Use_Of_Old (Allow);

with EVC_JRU_Messages;
with EVC_Ports;  use EVC_Ports;
with Interfaces; use Interfaces;

package EVC_Outbox
  with SPARK_Mode => On,
       Abstract_State => (Queue, Command, Room),
       Initializes => (Queue, Command, Room)
is

   use type EVC_Ports.Byte_Array;

   Capacity      : constant := 2048;
   Record_Header : constant := 3;

   --  SUBSET-027 4.3.1.1: the room kept for the records of a failure's
   --  own events (the messages 1, 3, 4 and 43 of EVC_Core.Enter_Failure)
   --  beyond the Capacity of the other records, as the TIU command record
   --  is held apart: each a record of the port JRU holding a juridical
   --  message of the longest header with every complementary variable at
   --  its widest. Queue_Size: the bytes of the queue and the room
   Failure_Record  : constant :=
     Record_Header
     + (EVC_JRU_Messages.Max_Header_Bits
        + EVC_JRU_Messages.Max_Fields * EVC_JRU_Messages.Width_T'Last + 7)
       / 8;
   Failure_Records : constant := 4;
   Failure_Room    : constant := Failure_Records * Failure_Record;
   Queue_Size      : constant := Capacity + Failure_Room;

   --  Bytes queued, the TIU command record held apart and the room of a
   --  failure's records not counted
   function Used return Natural
     with Global => Queue,
          Post => Used'Result <= Capacity;

   --  SUBSET-027 4.3.1.1: the bytes of a failure's own records in the room
   --  kept for them, not taken yet; Room_Empty: none
   function Room_Used return Natural
     with Global => Room,
          Post => Room_Used'Result <= Failure_Room;
   function Room_Empty return Boolean is (Room_Used = 0)
     with Global => Room;

   --  The queue and the room no longer than they were (Was_Used, Was_Room:
   --  Used'Old, Room_Used'Old); one condition with its own contract
   function Shrunk (Was_Used, Was_Room : Natural) return Boolean
     with Ghost, Global => (Queue, Room),
          Post => Shrunk'Result
                  = (Used <= Was_Used and then Room_Used <= Was_Room);

   --  Records dropped because the queue was full, since the last Clear
   function Dropped return Natural
     with Global => Queue;

   --  The TIU command record held, and its payload
   function TIU_Command_Held return Boolean
     with Global => Command;
   function TIU_Command return TIU_Output_T
     with Global => Command;
   function Holds_TIU_Command (Payload : TIU_Output_T) return Boolean is
     (TIU_Command_Held and then TIU_Command = Payload)
     with Global => Command;

   --  The bytes of the TIU command record as Take gives it
   TIU_Command_Room : constant := Record_Header + TIU_Output_Length;
   --  The most bytes a Take gives: a buffer of Take_Room takes everything
   Take_Room : constant := Queue_Size + TIU_Command_Room;

   procedure Clear
     with Global => (In_Out => (Queue, Command, Room)),
          Post => Used = 0 and then Dropped = 0
                  and then not TIU_Command_Held
                  and then Room_Empty;

   --  Queue one record, or count it as dropped when it does not fit
   procedure Put (Port : Port_T; Payload : Byte_Array)
     with Global => (In_Out => Queue),
          Pre => Payload'Length <= Max_Payload (Port),
          Post => Used >= Used'Old;

   --  Hold the TIU command record (3.14.1, 4.4.5.1.2): never dropped; one
   --  not taken yet is replaced in its place
   --  @req 3.14.1.2, 4.4.5.1.2
   procedure Put_TIU_Command (Payload : TIU_Output_T)
     with Global => (Input => Queue, In_Out => Command),
          Post => Holds_TIU_Command (Payload);

   --  The TIU command record of a failure (EVC_Core.Enter_Failure), held
   --  as Put_TIU_Command holds it, after the failure's own records in the
   --  room where none is held: Take gives it after them
   --  @req 4.4.5.1.2
   procedure Put_Failure_Command (Payload : TIU_Output_T)
     with Global => (Input => (Queue, Room), In_Out => Command),
          Post => Holds_TIU_Command (Payload);

   --  The events of the DMI's system status messages (EVC_DMI_Port
   --  MSG_SYSTEM_STATUS: catalogue entry, event) that Put queued since
   --  the last Clear_Status, at most Max_Status, for the juridical record
   --  of the messages displayed (EVC_Core.Records)
   Max_Status : constant := 16;
   type Status_Event_T is record
      Entry_Number : Byte := 0;
      Event        : Byte := 0;
   end record;
   function Status_Count return Natural
     with Global => Queue,
          Post => Status_Count'Result <= Max_Status;
   function Status_Event (I : Positive) return Status_Event_T
     with Global => Queue,
          Pre => I <= Status_Count;
   procedure Clear_Status
     with Global => (In_Out => Queue),
          Post => Status_Count = 0 and then Used = Used'Old;

   --  The records the last Take wrote to its buffer, the index of the
   --  first byte of each in their order: the boundaries a host reading
   --  the records one after the other finds (ghost, for the contracts)
   Max_Taken : constant := Take_Room / Record_Header;
   function Taken_Count return Natural
     with Ghost, Global => Queue,
          Post => Taken_Count'Result <= Max_Taken;
   function Taken_Start (J : Positive) return Positive
     with Ghost, Global => Queue,
          Pre => J <= Taken_Count;

   --  The length of the record that starts at Buffer (P), its header
   --  included (0 when its header is not in Buffer)
   function Record_Length (Buffer : Byte_Array; P : Positive) return Natural
   is (if P >= Buffer'First and then P <= Buffer'Last
          and then Buffer'Last - P >= 2
       then Record_Header + Natural (Buffer (P + 1))
            + 256 * Natural (Buffer (P + 2))
       else 0)
     with Ghost;

   --  Buffer (Buffer'First .. Last) is the records of the last Take,
   --  whole, one after the other from Buffer'First: the header of each
   --  is in Buffer, each starts where the one before it ends, and the
   --  last ends at Last
   function Whole_Records (Buffer : Byte_Array; Last : Natural)
                           return Boolean
   is (if Taken_Count = 0 then Last = Buffer'First - 1
       else Taken_Start (1) = Buffer'First
            and then
            (for all J in 1 .. Taken_Count =>
               Record_Length (Buffer, Taken_Start (J)) >= Record_Header
               and then Record_Length (Buffer, Taken_Start (J))
                        = (if J < Taken_Count
                           then Taken_Start (J + 1) - Taken_Start (J)
                           else Last - Taken_Start (J) + 1)))
     with Ghost, Global => Queue;

   --  One of the records of the last Take in Buffer (Buffer'First ..
   --  Last) is the TIU command record of Payload: its port, its length
   --  and its payload
   function Command_Taken (Buffer  : Byte_Array;
                           Last    : Natural;
                           Payload : TIU_Output_T) return Boolean
   is (Last <= Buffer'Last
       and then
       (for some J in 1 .. Taken_Count =>
          Taken_Start (J) >= Buffer'First
          and then Last - Taken_Start (J) >= TIU_Command_Room - 1
          and then Buffer (Taken_Start (J)) = Port_T'Pos (TIU)
          and then Buffer (Taken_Start (J) + 1) = TIU_Output_Length
          and then Buffer (Taken_Start (J) + 2) = 0
          and then
          (for all K in 1 .. TIU_Output_Length =>
             Buffer (Taken_Start (J) + Record_Header - 1 + K)
             = Payload (K))))
     with Ghost, Global => Queue;

   --  Move the queued records to Buffer, as many whole records as fit,
   --  in their order, then the room's, the TIU command record held in its
   --  place; those that do not fit stay queued. Last is the index of the
   --  last byte written, Buffer'First - 1 when none: Last - (Buffer'First
   --  - 1) bytes are written.
   procedure Take (Buffer : out Byte_Array; Last : out Natural)
     with Global => (In_Out => (Queue, Command, Room)),
          Pre => Buffer'First >= 1,
          Post => Last >= Buffer'First - 1
                  and then Last - (Buffer'First - 1) <= Buffer'Length
                  and then Shrunk (Used'Old, Room_Used'Old)
                  and then (if Used'Old = 0 and then Room_Empty'Old
                              and then not TIU_Command_Held'Old
                            then Last = Buffer'First - 1)
                  --  the command record held stays as it was until taken
                  and then TIU_Command = TIU_Command'Old
                  and then (if TIU_Command_Held then TIU_Command_Held'Old)
                  --  Buffer holds whole records only, at their boundaries
                  and then Whole_Records (Buffer, Last)
                  --  never lost at the take: a command record taken is one
                  --  of the records of Buffer, its port, its length and its
                  --  payload
                  and then
                  (if TIU_Command_Held'Old and then not TIU_Command_Held
                   then Command_Taken (Buffer, Last, TIU_Command));

   --  The queue at a failure: its records of the port JRU kept, the rest
   --  dropped. Keep_JRU_Records walks the queue's records from its first
   --  byte and keeps the bytes it walked (Snapshot_Bytes), where each of
   --  them started (Walk_Start) and where its bytes went (Kept_Start)
   Max_Walk : constant := Queue_Size / Record_Header;

   --  Byte I of the queue, 0 out of it
   function Queue_Byte (I : Positive) return Byte
     with Ghost, Global => Queue;

   --  The bytes queued
   function Queue_Bytes return Byte_Array
     with Ghost, Global => Queue,
          Post => Queue_Bytes'Result'First = 1
                  and then Queue_Bytes'Result'Length = Used;

   --  The bytes the last Keep_JRU_Records walked
   function Snapshot_Bytes return Byte_Array
     with Ghost, Global => Queue,
          Post => Snapshot_Bytes'Result'First = 1
                  and then Snapshot_Bytes'Result'Length <= Queue_Size;

   --  The records it walked, and the first byte of each
   function Walk_Count return Natural
     with Ghost, Global => Queue,
          Post => Walk_Count'Result <= Max_Walk;
   function Walk_Start (J : Positive) return Positive
     with Ghost, Global => Queue,
          Pre => J <= Walk_Count + 1,
          Post => Walk_Start'Result <= Queue_Size + 1;

   --  Where the bytes of the record J walked went in the queue (the first
   --  byte after the records kept before it)
   function Kept_Start (J : Positive) return Positive
     with Ghost, Global => Queue,
          Pre => J <= Walk_Count + 1,
          Post => Kept_Start'Result <= Queue_Size + 1;

   --  The queue as the last Keep_JRU_Records left it, the records kept,
   --  and byte I of it (0 out of it)
   function Image_Bytes return Byte_Array
     with Ghost, Global => Queue,
          Post => Image_Bytes'Result'First = 1
                  and then Image_Bytes'Result'Length <= Queue_Size;
   function Image_Byte (I : Positive) return Byte
     with Ghost, Global => Queue;

   --  The records Flush_JRU wrote since the last Keep_JRU_Records, the
   --  first byte of each in the queue in their order, and the NID_MESSAGE
   --  of the juridical message each was built from
   Max_Log : constant := Queue_Size / Record_Header;
   function Log_Count return Natural
     with Ghost, Global => Queue,
          Post => Log_Count'Result <= Max_Log;
   function Log_Start (J : Positive) return Positive
     with Ghost, Global => Queue,
          Pre => J <= Log_Count + 1;
   function Log_NID (J : Positive) return Byte
     with Ghost, Global => Queue,
          Pre => J in 1 .. Log_Count;
   function Log_Length (J : Positive) return Natural
     with Ghost, Global => Queue,
          Pre => J in 1 .. Log_Count;
   --  The NID_MESSAGE of the last record written and of the one before it
   --  (0 when there is none)
   function Log_Last_NID return Byte is
     (if Log_Count >= 1 then Log_NID (Log_Count) else 0)
     with Ghost, Global => Queue;
   function Log_Prev_NID return Byte is
     (if Log_Count >= 2 then Log_NID (Log_Count - 1) else 0)
     with Ghost, Global => Queue;
   --  The NID_MESSAGE of every record logged, in their order
   function Log_List return Byte_Array
     with Ghost, Global => Queue,
          Post => Log_List'Result'First = 1
                  and then Log_List'Result'Last = Log_Count
                  and then (for all J in 1 .. Log_Count =>
                              Log_List'Result (J) = Log_NID (J));
   --  The log takes a record of the bytes queued at most per record header
   function Log_Within return Boolean is
     (Log_Count * Record_Header <= Used)
     with Ghost, Global => Queue;

   --  The records kept are the first bytes of the queue
   function Image_In_Queue return Boolean is
     (Image_Bytes'Length <= Used
      and then (for all I in 1 .. Image_Bytes'Length =>
                  Queue_Byte (I) = Image_Byte (I)))
     with Ghost, Global => Queue;

   --  The last Flush_JRU stopped at a juridical message whose record the
   --  queue had no room for (the length of that message)
   function Stopped_Length return Natural
     with Ghost, Global => Queue,
          Post => Stopped_Length'Result <= EVC_JRU_Messages.Max_Length;
   function No_Room return Boolean is
     (Used + Record_Header + Stopped_Length > Capacity)
     with Ghost, Global => Queue;

   --  The record at B (P) is one of the port JRU
   function Is_JRU (B : Byte_Array; P : Positive) return Boolean is
     (P >= B'First and then P <= B'Last and then B (P) = Port_T'Pos (JRU))
     with Ghost;

   --  B (from 1) is the records walked, one after the other from its first
   --  byte, each whole in B, the walk stopped where the next record is not
   --  whole in B
   function Walked (B : Byte_Array) return Boolean is
     (B'First = 1
      and then B'Last <= Queue_Size
      and then Walk_Start (1) = 1
      and then
      (for all J in 1 .. Walk_Count =>
         Record_Length (B, Walk_Start (J)) >= Record_Header
         and then Walk_Start (J + 1)
                  = Walk_Start (J) + Record_Length (B, Walk_Start (J))
         and then Walk_Start (J + 1) <= B'Last + 1)
      and then
      (Record_Length (B, Walk_Start (Walk_Count + 1)) = 0
       or else Record_Length (B, Walk_Start (Walk_Count + 1))
               > B'Last + 1 - Walk_Start (Walk_Count + 1)))
     with Ghost, Global => Queue;

   --  The records kept (Image_Bytes) are the records of the port JRU of B,
   --  whole, in their order from its first byte, and nothing else
   function JRU_Records_Of (B : Byte_Array) return Boolean is
     (Walked (B)
      and then Kept_Start (1) = 1
      and then Image_Bytes'Length = Kept_Start (Walk_Count + 1) - 1
      and then
      (for all J in 1 .. Walk_Count =>
         Kept_Start (J + 1)
         = Kept_Start (J) + (if Is_JRU (B, Walk_Start (J))
                             then Record_Length (B, Walk_Start (J)) else 0)
         and then
         (if Is_JRU (B, Walk_Start (J))
          then (for all I in 0 .. Record_Length (B, Walk_Start (J)) - 1 =>
                  Image_Byte (Kept_Start (J) + I)
                  = B (Walk_Start (J) + I)))))
     with Ghost, Global => Queue;

   --  The records kept are the records of the port JRU of the bytes the
   --  last Keep_JRU_Records walked; Kept_From: and B was those bytes
   function JRU_Records_Kept return Boolean is
     (JRU_Records_Of (Snapshot_Bytes))
     with Ghost, Global => Queue;
   function Kept_From (B : Byte_Array) return Boolean is
     (Snapshot_Bytes = B and then JRU_Records_Kept)
     with Ghost, Global => Queue;

   --  The queue after a write from the one whose bytes were B
   --  (Queue_Bytes'Old): B its first bytes. Each of the three conditions
   --  below is one condition with its own contract, not an expression
   --  function, so that a postcondition naming it is one proof goal
   function Grown_From (B : Byte_Array) return Boolean
     with Ghost, Global => Queue, Pre => B'First = 1,
          Post => Grown_From'Result
                  = (Used >= B'Length
                     and then (for all I in 1 .. B'Length =>
                                 Queue_Byte (I) = B (I)));

   --  The records kept as they were before a write: the bytes walked Snap
   --  and kept Image (Snapshot_Bytes'Old, Image_Bytes'Old), JRU_Records_Kept
   --  as Records was, still in the queue and the log still within its
   --  records where they were before (Image_In, Within: Image_In_Queue'Old,
   --  Log_Within'Old)
   function Kept_As (Snap, Image : Byte_Array;
                     Image_In, Records, Within : Boolean) return Boolean
     with Ghost, Global => Queue,
          Post => Kept_As'Result
                  = (Snapshot_Bytes = Snap
                     and then Image_Bytes = Image
                     and then JRU_Records_Kept = Records
                     and then (if Image_In then Image_In_Queue)
                     and then (if Within then Log_Within));

   --  The log after a write from the one whose NIDs were Before
   --  (Log_List'Old): those first, as they were, then the record of NID
   --  where Written, nothing more
   function Log_After (Before  : Byte_Array;
                       Written : Boolean;
                       NID     : Byte) return Boolean
     with Ghost, Global => Queue, Pre => Before'First = 1,
          Post => Log_After'Result
                  = (Log_Count >= Before'Length
                     and then Log_Count - Before'Length = Boolean'Pos (Written)
                     and then (for all J in 1 .. Before'Length =>
                                 Log_NID (J) = Before (J))
                     and then (if Written then Log_NID (Log_Count) = NID));

   --  SUBSET-027 4.3.1.1: the juridical records queued are kept, in their
   --  order, every other record dropped, the TIU command record too; the
   --  juridical messages not written yet stay for the next flush
   procedure Keep_JRU_Records
     with Global => (In_Out => (Queue, Command)),
          Post => Kept_From (Queue_Bytes'Old)
                  and then Image_Bytes'Length = Used
                  and then Image_In_Queue
                  and then Log_Count = 0
                  and then Dropped = 0 and then Status_Count = 0
                  and then not TIU_Command_Held
                  and then Used <= Used'Old;

   --  The juridical messages (SUBSET-027 4.2, EVC_JRU_Messages): Put_JRU
   --  keeps one with the on-board time of its event, its complementary
   --  variables and the message or telegram it embeds (the first
   --  Data_Bits bits of Data, all by default); Flush_JRU writes
   --  the kept ones in their order as records of the port JRU, each with
   --  the header of the end of the cycle it was put in (4.2.2.2) and the
   --  time of its event, as many as the queue above takes; the others
   --  wait for the next cycle (4.1.1.4 allows 5 s between the event and
   --  the message), each holding the header of its cycle in its own
   --  entry. A message that does not fit the JRU_Capacity bytes kept,
   --  with room for its header, is lost and counted.
   JRU_Capacity : constant := 4096;
   Max_Embedded : constant := 1023;

   function JRU_Kept return Natural
     with Global => Queue;
   function JRU_Lost return Natural
     with Global => Queue;

   --  SUBSET-027 4.2.2.2: the header of a message is the one of its
   --  event's cycle. A flush that leaves messages kept holds its header
   --  H in the entry of each it leaves first; Held_Covers: every message
   --  kept holds its header; First_Held: the first message kept holds
   --  it, First_Held_Head; First_Written: the last Flush_JRU wrote a
   --  record, built with the header First_Head
   function Held_Covers return Boolean
     with Ghost, Global => Queue;
   function First_Held return Boolean
     with Ghost, Global => Queue;
   function First_Held_Head return EVC_JRU_Messages.Header_T
     with Ghost, Global => Queue;
   function First_Written return Boolean
     with Ghost, Global => Queue;
   function First_Head return EVC_JRU_Messages.Header_T
     with Ghost, Global => Queue;
   --  After a flush: every message kept holds its header, and where the
   --  first message kept before it was held (Was_Held) with the header
   --  Was_Head, its first record written was built with that header
   function Headers_Held (Was_Held : Boolean;
                          Was_Head : EVC_JRU_Messages.Header_T)
                          return Boolean
     with Ghost, Global => Queue,
          Post => Headers_Held'Result
                  = (Held_Covers
                     and then (if First_Written and then Was_Held
                               then EVC_JRU_Messages."=" (First_Head,
                                                          Was_Head)));

   procedure Put_JRU (NID      : Byte;
                      Clock_Ms : Unsigned_64;
                      Fields   : EVC_JRU_Messages.Fields_T;
                      Data     : Byte_Array;
                      Data_Bits : Natural := Natural'Last)
     with Global => (In_Out => Queue),
          Pre => Data'Length <= Max_Embedded,
          Post => Used = Used'Old;

   --  NID_C * 2**14 + NID_RBC of the RBC of each session (EVC_Radio)
   type RBC_Ids_T is array (RTM_Session_T) of Unsigned_32;

   --  The sessions whose peer is a radio infill unit (EVC_Radio)
   type RIU_Sessions_T is array (RTM_Session_T) of Boolean;

   --  SUBSET-027 4.2.4.10, 4.2.4.5: for every message to an RBC or an
   --  RIU among the records put from the byte Mark of the queue on (port
   --  RTM, RTM_Tag_Message), the message 10, or 5 for a session in RIUs,
   --  with NID_C and NID_RBC (NID_RIU) of its session in RBCs and the
   --  message as sent
   procedure Put_JRU_Sent (Mark     : Natural;
                           Clock_Ms : Unsigned_64;
                           RBCs     : RBC_Ids_T;
                           RIUs     : RIU_Sessions_T := (others => False))
     with Global => (In_Out => Queue),
          Post => Used = Used'Old;

   --  The header H of the cycle, or the one held with a message that
   --  waited (4.2.2.2: the first record written of a message kept before
   --  is built with the header it holds), with the UTC time of each
   --  message's event when UTC_Known (UTC_Seconds since 2000-01-01 at
   --  the on-board time 0); the messages left are held with H.
   --  SUBSET-027 4.3.1.1: the queue's bytes before it are kept, only
   --  records of the port JRU are appended, and every message kept is
   --  written unless the queue has no room for the next one (an entry
   --  not whole, which Put_JRU never leaves, is counted lost)
   procedure Flush_JRU (H           : EVC_JRU_Messages.Header_T;
                        UTC_Known   : Boolean;
                        UTC_Seconds : Unsigned_32)
     with Global => (In_Out => Queue),
          Post => Used >= Used'Old
                  and then (for all I in 1 .. Used'Old =>
                              Queue_Byte (I) = Queue_Bytes'Old (I))
                  and then (if Image_In_Queue'Old then Image_In_Queue)
                  and then Log_Count >= Log_Count'Old
                  and then Snapshot_Bytes = Snapshot_Bytes'Old
                  and then Image_Bytes = Image_Bytes'Old
                  and then JRU_Records_Kept = JRU_Records_Kept'Old
                  and then (if Log_Within'Old then Log_Within)
                  and then (JRU_Kept = 0 or else No_Room)
                  and then Headers_Held (First_Held'Old,
                                         First_Held_Head'Old);

   --  SUBSET-027 4.3.1.1: the juridical message NID of an event, with the
   --  on-board time of the event and its complementary variables Fields,
   --  written at once with the header H after the queue's bytes: kept
   --  alone and flushed where no other message waits, its record then the
   --  last one written (unless the queue has no room for it, when it
   --  waits); where others wait for room, it waits after them
   procedure Flush_Message (NID         : Byte;
                            Clock_Ms    : Unsigned_64;
                            Fields      : EVC_JRU_Messages.Fields_T;
                            H           : EVC_JRU_Messages.Header_T;
                            UTC_Known   : Boolean;
                            UTC_Seconds : Unsigned_32)
     with Global => (In_Out => Queue),
          Post => Grown_From (Queue_Bytes'Old)
                  and then Kept_As (Snapshot_Bytes'Old, Image_Bytes'Old,
                                    Image_In_Queue'Old, JRU_Records_Kept'Old,
                                    Log_Within'Old)
                  and then
                  (if JRU_Kept'Old = 0
                   then (JRU_Kept = 0 or else No_Room)
                        and then
                        (if JRU_Kept = 0 and then Log_Within'Old
                         then Log_After (Log_List'Old, True, NID))
                   else JRU_Kept /= 0
                        and then Used = Used'Old
                        and then Stopped_Length = Stopped_Length'Old);

   --  SUBSET-027 4.3.1.1 at a failure, after its last Flush_JRU: the
   --  juridical messages still kept, those the queue had no room for, are
   --  not the failure's own; they are lost, each counted (JRU_Lost), and
   --  nothing else changes
   procedure Drop_Kept
     with Global => (In_Out => Queue),
          Post => JRU_Kept = 0
                  and then JRU_Lost >= JRU_Lost'Old
                  and then (if JRU_Kept'Old > 0
                              and then JRU_Lost'Old < Natural'Last
                            then JRU_Lost > JRU_Lost'Old)
                  and then Used = Used'Old
                  and then Kept_As (Snapshot_Bytes'Old, Image_Bytes'Old,
                                    Image_In_Queue'Old, JRU_Records_Kept'Old,
                                    Log_Within'Old);

   --  SUBSET-027 4.3.1.1 at a failure: the juridical message NID of one of
   --  its own events (EVC_Core.Enter_Failure), with the on-board time of
   --  the event and its complementary variables Fields, written at once
   --  with the header H in the room kept for them (Room), after the
   --  records there, and logged: its record then the last one written.
   --  Where Failure_Records records of an earlier failure not taken yet
   --  fill the room, it is lost, counted. The queue's bytes and the
   --  records kept do not change
   procedure Flush_Failure_Message (NID         : Byte;
                                    Clock_Ms    : Unsigned_64;
                                    Fields      : EVC_JRU_Messages.Fields_T;
                                    H           : EVC_JRU_Messages.Header_T;
                                    UTC_Known   : Boolean;
                                    UTC_Seconds : Unsigned_32)
     with Global => (In_Out => (Queue, Room)),
          Pre  => JRU_Kept = 0,
          Post => Grown_From (Queue_Bytes'Old)
                  and then Kept_As (Snapshot_Bytes'Old, Image_Bytes'Old,
                                    Image_In_Queue'Old, JRU_Records_Kept'Old,
                                    False)
                  and then JRU_Kept = 0
                  and then Room_Used <= Room_Used'Old + Failure_Record
                  and then Log_Count <= Log_Count'Old + 1
                  and then
                  (if Room_Used'Old <= Failure_Room - Failure_Record
                     and then Log_Count'Old < Max_Log
                   then Log_After (Log_List'Old, True, NID));

end EVC_Outbox;
