--  ETCS on-board (EVC)
--  For the authority by radio half (EVC_Radio_Authority): the radio messages
--  of the cycle whose information goes to the stores (EVC_Stored_Information),
--  as the balise groups the position took into account go there
--  (EVC_Position.Taken).
--
--  EVC_Radio_Authority.Take_Message (step 1 of the cycle) puts here a
--  message the session half passed (4.8 is its verdict) that carries
--  stored information: the movement authority (messages 3 and 33, packet
--  15 with its optional packets), with the origin of its location
--  reference (the LRBG it names, 3.6.2.2.2 c; shifted by D_REF for
--  message 33, 3.6.4.2.3), the directions that select the packets valid
--  for the train (3.6.3.1.3) and the time its timers start from
--  (3.8.4.2.1 a, 3.8.4.3.1 a: the time stamp of the message). The stored
--  information takes them in its Evaluate (step 3), after the groups;
--  EVC_Radio_Authority.Evaluate (step 5) empties the table.
--
--  A leaf: EVC_Stored_Information reads it without depending on
--  EVC_Radio_Authority, which reads the stored information.

pragma Unevaluated_Use_Of_Old (Allow);

with ETCS_Bits;
with ETCS_Variables;
with ETCS_Message;
with ETCS_Message_Catalogue;
with ETCS_Packet_Index;
with EVC_Balise_Groups;
with EVC_Distances;     use EVC_Distances;
with EVC_Origins;
with EVC_Received;
with Interfaces;        use Interfaces;

--  @req 3.6.6.4.1, 3.8.5.1, 3.8.6.1, 3.10.2.2, 4.4.19.1.4.2 a)
package EVC_Radio_Info
  with SPARK_Mode => On,
       Abstract_State => State,
       Initializes => State
is

   --  An engineering constant: the messages with stored information
   --  taken in one cycle (each about 1.6 KB of static storage): two
   --  received, and the three sets of the transition buffer released in
   --  the same cycle at the level 2 transition (4.8.5.1, 4.8.5.5:
   --  EVC_Radio_Authority.Buffer_Size); one more in the same cycle is
   --  refused and counted (Refused)
   Max_Messages : constant := 5;

   subtype Count_T is Natural range 0 .. Max_Messages;
   subtype Index_T is Count_T range 1 .. Max_Messages;

   --  What the stored information does with a message besides its
   --  packets (3.10.2.2: the conditional emergency stop, message 15; 3.8.6:
   --  the proposed shortened MA, message 9)
   type Action_T is (Packets, Conditional_Stop, Shortening);

   --  How a message is to be taken
   --  @req 3.8.4.2.1, 3.8.4.3.1, 3.10.2.4
   type Slot_T is record
      Action     : Action_T := Packets;
      Origin     : EVC_Origins.Count_T := 0;
      G, T       : Direction_T := Unknown;
      S          : Sense_T := Plus;
      Start_Ms   : Unsigned_64 := 0;
      --  3.10.2.4: an MA is rejected after an accepted emergency stop
      --  not revoked yet
      MA_Allowed : Boolean := True;
      --  Conditional_Stop: the stop location, from the location
      --  reference along S (3.10.2.2)
      Stop_D     : Dist_T := 0;
      --  4.8.2.1 c) exception 2: a message of the
      --  Accepting RBC released from the handover buffer; its LSSMA
      --  display toggle order is rejected
      From_Accepting : Boolean := False;
      --  4.8.5.2.1: a general message released from the transition
      --  buffer as a set of information: only its packets on the rows
      --  R [2] are taken (the others were at its reception)
      Level_2_Part : Boolean := False;
      --  4.8.3 [3], [17] at the reception (or the release) of the
      --  message: the Train Data, a message 133 not acknowledged
      --  (EVC_Radio_Acceptance.Packet_Rejected)
      Train_Data_Unacked : Boolean := False;
      Consist_Unacked    : Boolean := False;
      --  6.5.2.3.9.2: the levels of its text packets in the coding before
      --  4.0.0 (a message of an RBC of 2.0 to 2.3, also when released
      --  from the transition buffer: read again by its session's version)
      Old_Level_Coding   : Boolean := False;
      --  6.6.3.2.3: a message of an RBC of X = 1 (its packets 68 read by
      --  [8], [9], also when released from the transition buffer)
      X1_Sender          : Boolean := False;
      --  4.8.3.1.1: a message of a radio infill unit, its information on
      --  the rows "From RBC: No"
      From_RIU           : Boolean := False;
      --  the time stamp of the message (T_TRAIN), for its
      --  acknowledgement withdrawn when it is refused (3.16.3.5.1)
      Stamp              : ETCS_Variables.T_TRAIN_T := 0;
   end record;

   function Count return Count_T
     with Global => State;
   function Slot (I : Index_T) return Slot_T
     with Global => State,
          Pre => I <= Count;
   function Kind (I : Index_T) return ETCS_Message_Catalogue.Message_Kind_T
     with Global => State,
          Pre => I <= Count;
   --  The packets of message I and their index entries
   function Packet_Count (I : Index_T) return ETCS_Message.Packet_Count_T
     with Global => State,
          Pre => I <= Count;
   function Packet_Entry (I : Index_T; P : Positive)
     return ETCS_Packet_Index.Entry_T
     with Global => State,
          Pre => I <= Count and then P <= Packet_Count (I);
   --  A reader on packet P of message I
   procedure Open_Packet (I : Index_T;
                          P : Positive;
                          R : in out ETCS_Bits.Reader)
     with Global => State,
          Pre => I <= Count and then P <= Packet_Count (I);

   --  3.4.2.3.3.6: message 45, the assignment of a co-ordinate system to
   --  the balise group Id, "nominal" or "reverse" (Q_ORIENTATION)
   type Assignment_T is record
      Valid   : Boolean := False;
      Id      : EVC_Balise_Groups.Identity_T;
      Nominal : Boolean := False;
   end record;

   --  The last message 45 the authority half accepted in the cycle
   --  (decision: of two in one cycle the later one, the RBC's last
   --  word); taken by the position after the groups (step 5c), none
   --  after Empty, Keep_Granted or Clear
   function Assignment return Assignment_T
     with Global => State;

   procedure Put_Assignment (A : Assignment_T)
     with Global => (In_Out => State),
          Post => Assignment = A and then Count = Count'Old;

   --  3.13.11.8, 3.8.2.2.1 a): T_MAR of the MA request parameters
   --  (packet 57) in ms, 0 when none is stored or it asks no request
   --  (the snapshot's Extra.T_MAR, built by the stored information)
   Max_T_MAR_Ms : constant := 255_000;

   --  @req 3.8.2.2.2
   function T_MAR_Ms return Unsigned_64
     with Global => State,
          Post => T_MAR_Ms'Result <= Max_T_MAR_Ms;

   procedure Set_T_MAR (Ms : Unsigned_64)
     with Global => (In_Out => State),
          Pre  => Ms <= Max_T_MAR_Ms,
          Post => T_MAR_Ms = Ms;

   --  3.8.2.1.3: MA request parameters are stored that ask for the
   --  request of 3.8.2.2.1 a) (T_MAR = 0 s is a value, not "none")
   function MAR_Known return Boolean
     with Global => State;

   procedure Set_MAR_Known (Known : Boolean)
     with Global => (In_Out => State),
          Post => MAR_Known = Known;

   --  3.11.5.13, 4.8.3 [8]: the inhibition of revocable TSRs from
   --  balises in level 2 (packet 64) is stored (EVC_Radio_Authority sets
   --  it at the reception and at its deletion; the stored information
   --  rejects the revocable TSRs of the balise groups read while it is)
   function TSR_Inhibited return Boolean
     with Global => State;

   procedure Set_TSR_Inhibited (On : Boolean)
     with Global => (In_Out => State),
          Post => TSR_Inhibited = On and then Count = Count'Old;

   --  Messages refused for want of room since Clear (saturating)
   function Refused return Natural
     with Global => State;

   --  Power-up: nothing
   procedure Clear
     with Global => (Output => State),
          Post => Count = 0 and then Refused = 0 and then T_MAR_Ms = 0
                  and then not MAR_Known and then not Assignment.Valid
                  and then not TSR_Inhibited;

   --  The cycle's messages taken: the table empty
   procedure Empty
     with Global => (In_Out => State),
          Post => Count = 0 and then not Assignment.Valid;

   --  3.8.6.1 b): the cycle's messages taken, the proposed shortened MA
   --  granted: the last message of it (Action Shortening) stays, alone,
   --  to be taken as an MA by the stored information of the next cycle
   --  @req 3.8.6.1 b) 1st bullet
   procedure Keep_Granted
     with Global => (In_Out => State),
          Post => Count <= 1
                  and then (if Count = 1 then Slot (1).Action = Packets);

   --  The last message EVC_Received accepted, copied in place, with how
   --  to take it; refused (counted) when the table is full
   procedure Put_Last (S : Slot_T)
     with Global => (In_Out => State, Input => EVC_Received.Store),
          Post => Count >= Count'Old;

end EVC_Radio_Info;
