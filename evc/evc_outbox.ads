--  ETCS on-board (EVC)
--  The bounded queue of the outputs of the on-board.
--
--  An output is a record (port, payload). The queue holds the records
--  serialised as they leave the on-board (EVC_Core.Take_Outputs):
--     port   u8  (EVC_Ports.Port_T'Pos)
--     length u16 (little endian, the payload length)
--     payload
--  Capacity bytes of static storage; a record that does not fit is
--  dropped whole and counted (Dropped), the queue never overflows.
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
       Abstract_State => (Queue, Command),
       Initializes => (Queue, Command)
is

   use type EVC_Ports.Byte_Array;

   Capacity      : constant := 2048;
   Record_Header : constant := 3;

   --  Bytes queued, the TIU command record held apart not counted
   function Used return Natural
     with Global => Queue,
          Post => Used'Result <= Capacity;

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

   procedure Clear
     with Global => (In_Out => (Queue, Command)),
          Post => Used = 0 and then Dropped = 0
                  and then not TIU_Command_Held;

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
          Post => Status_Count = 0;

   --  The records the last Take wrote to its buffer, the index of the
   --  first byte of each in their order: the boundaries a host reading
   --  the records one after the other finds (ghost, for the contracts)
   Max_Taken : constant := (Capacity + TIU_Command_Room) / Record_Header;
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
   --  in their order, the TIU command record held in its place; those
   --  that do not fit stay queued. Last is the index of the last byte
   --  written, Buffer'First - 1 when none: Last - (Buffer'First - 1)
   --  bytes are written.
   procedure Take (Buffer : out Byte_Array; Last : out Natural)
     with Global => (In_Out => (Queue, Command)),
          Pre => Buffer'First >= 1,
          Post => Last >= Buffer'First - 1
                  and then Last - (Buffer'First - 1) <= Buffer'Length
                  and then Used <= Used'Old
                  and then (if Used'Old = 0 and then not TIU_Command_Held'Old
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

   --  The juridical messages (SUBSET-027 4.2, EVC_JRU_Messages): Put_JRU
   --  keeps one with the on-board time of its event, its complementary
   --  variables and the message or telegram it embeds (the first
   --  Data_Bits bits of Data, all by default); Flush_JRU writes
   --  the kept ones in their order as records of the port JRU, each with
   --  the header of the end of the cycle and the time of its event, as
   --  many as the queue above takes; the others wait for the next cycle
   --  (4.1.1.4 allows 5 s between the event and the message). A message
   --  that does not fit the JRU_Capacity bytes kept is lost and counted.
   JRU_Capacity : constant := 4096;
   Max_Embedded : constant := 1023;

   function JRU_Kept return Natural
     with Global => Queue;
   function JRU_Lost return Natural
     with Global => Queue;

   procedure Put_JRU (NID      : Byte;
                      Clock_Ms : Unsigned_64;
                      Fields   : EVC_JRU_Messages.Fields_T;
                      Data     : Byte_Array;
                      Data_Bits : Natural := Natural'Last)
     with Global => (In_Out => Queue),
          Pre => Data'Length <= Max_Embedded;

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
     with Global => (In_Out => Queue);

   --  The header H with the UTC time of each message's event when
   --  UTC_Known (UTC_Seconds since 2000-01-01 at the on-board time 0)
   procedure Flush_JRU (H           : EVC_JRU_Messages.Header_T;
                        UTC_Known   : Boolean;
                        UTC_Seconds : Unsigned_32)
     with Global => (In_Out => Queue);

end EVC_Outbox;
