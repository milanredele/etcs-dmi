--  ETCS on-board (EVC)
--  Text messages from the trackside (SUBSET-026 3.12.3; packets 73 and
--  74 of SUBSET-026 v4.0.0, the plain and the fixed text messages) and
--  their display on the DMI (MSG_TEXT, MSG_TEXT_REMOVE).
--
--  A message received with a balise group (Evaluate, the groups taken
--  into account in the cycle) is kept with its conditions (3.12.3.1.9):
--  the class, the text or the number of a fixed text, the start
--  condition (sub-conditions location, mode, level, 3.12.3.4.2), the end
--  condition (location, time, mode, level, 3.12.3.4.3), combined by
--  Q_TEXTDISPLAY (3.12.3.4.3.1: one of them, or all of them; the start
--  sub-conditions fulfilled at the same time, 3.12.3.4.3.1.1, the end
--  ones each once, 3.12.3.4.3.1.2; none: a start at once, an end never,
--  3.12.3.4.3.1.3 and .4) and the confirmation asked (3.12.3.4.3.2,
--  3.12.3.4.7: the acknowledgement ends the display or is a condition of
--  its end; the service or the emergency brake when the end condition is
--  fulfilled before the acknowledgement).
--
--  The end condition is evaluated as soon as the start condition is
--  fulfilled, and a message whose end is fulfilled at once is not
--  displayed (3.12.3.4.4); a message ended is not started again
--  (3.12.3.4.5). The end location is the start location plus
--  L_TEXTDISPLAY (3.12.3.4.6), the location reference of the group when
--  there is no start location. Locations are frame positions of the
--  odometer frame ("estimated" items, against the estimated front end),
--  taken when the message is received (a choice, as in EVC_Procedures).
--
--  A message displayed is sent to the DMI once (MSG_TEXT, with an id of
--  its own below 16#8000#, dmi_protocol.ads), and removed once
--  (MSG_TEXT_REMOVE). The driver's acknowledgement names the id
--  (EVC_Driver_Requests.Text_Acknowledged). A message is taken when the
--  filters of 4.8 accept text information in the level and the mode of
--  the cycle (EVC_Acceptance, Text_Message: EVC_Core says so). The
--  fixed texts (Q_TEXT, 7.5.1.136) are stored in English (3.12.3.3.1:
--  the languages the driver can select; this on-board has one).
--
--  4.10: the text messages are deleted when Stand By, Shunting, Passive
--  Shunting, Sleeping, Non Leading, National System or No Power is
--  entered; 4.12: their brake ("text message not acknowledged") is
--  revoked there too. The report of the acknowledgement to the RBC
--  (3.12.3.5, Q_TEXTREPORT) is EVC_Sessions.Reports' (Produce_Text_Acks);
--  3.12.3.5.3 applies here.

pragma Unevaluated_Use_Of_Old (Allow);

with EVC_Bytes;             use EVC_Bytes;
with EVC_Distances;         use EVC_Distances;
with EVC_Modes;             use EVC_Modes;
with EVC_Position;
with EVC_Driver_Requests;
with EVC_Origins;
with EVC_Radio_Info;
with Interfaces;            use Interfaces;

--  @req 3.6.1.6, 3.6.3.1.3, 3.6.3.1.4, 3.12.3.1.10, 3.12.3.3.1, 3.12.3.4.3.1
--  @req 3.12.3.4.3.1.1, 3.12.3.4.3.1.2, 3.12.3.4.3.1.3, 3.12.3.4.3.1.4
--  @req 3.12.3.4.3.2, 3.12.3.4.3.2 a), 3.12.3.4.3.2 b), 3.12.3.4.4, 3.12.3.4.5
--  @req 3.12.3.4.6, 3.12.3.4.7, 3.12.3.4.7.1, 3.12.3.4.7.2, 3.12.3.5.3
--  @req 3.14.1.7.5
package EVC_Text_Messages
  with SPARK_Mode => On,
       Abstract_State => State,
       Initializes => State
is

   --  Messages kept at the same time (the DMI keeps 12)
   Max_Messages : constant := 8;

   Max_Text : constant := 255;
   subtype Text_T is Byte_Array (1 .. Max_Text);

   --  What the DMI is to be told in the cycle: a message to show (its
   --  id, flags of MSG_TEXT, its text), or the id of one to remove; a
   --  text shown again after a text to be acknowledged (Again) keeps the
   --  on-board time of its first sending (At_Ms) for its hour and minute
   type Output_Kind_T is (Show, Remove);
   type Output_T is record
      Kind   : Output_Kind_T := Show;
      Id     : Unsigned_16 := 0;
      Flags  : Byte := 0;
      Length : Natural range 0 .. Max_Text := 0;
      Text   : Text_T := (others => 0);
      Again  : Boolean := False;
      At_Ms  : Unsigned_64 := 0;
   end record;

   Max_Outputs : constant := 2 * Max_Messages;

   function Output_Count return Natural
     with Global => State,
          Post => Output_Count'Result <= Max_Outputs;
   function Output (I : Positive) return Output_T
     with Global => State,
          Pre => I <= Output_Count;

   --  The brake of a message not acknowledged before its end
   --  (3.12.3.4.7, released by the acknowledgement, 3.14.1.7.5)
   function Service_Brake return Boolean
     with Global => State;

   --  The service brake of each message slot (3.12.3.4.7: a command of
   --  its own per message, released by that message's acknowledgement,
   --  3.14.1.7.5). A message keeps its slot from its reception to its
   --  removal, and a slot freed is taken by a new message whose brake
   --  comes in a later cycle than its reception, so each command keeps
   --  its slot from the cycle it is specified to the cycle it is released
   subtype Slot_T is Positive range 1 .. Max_Messages;
   type Slot_Brakes_T is array (Slot_T) of Boolean;
   function Service_Brakes return Slot_Brakes_T
     with Global => State,
          Post => (for some I in Slot_T => Service_Brakes'Result (I))
                    = Service_Brake;
   function Emergency_Brake return Boolean
     with Global => State;

   --  Messages displayed
   function Displayed return Natural
     with Global => State;

   --  Whether a text to be acknowledged awaits the driver: held by the
   --  on-board (it waits, Show_Or_Hold) or shown and not yet
   --  acknowledged, and, while the protections' brake asks its release,
   --  started no later than the cycle it began to ask (Evaluate's
   --  Request). Decision: the request is sent once the driver has
   --  acknowledged the texts started before it, not those started after
   --  (DMI 5.4.1.9, a FIFO by the triggers: the DMI queues by arrival, so
   --  a request sent while such a text is held would overtake it; a
   --  later text waits behind the sent request, 5.4.1.9.1 6)); a brake
   --  that stops asking and asks again begins a new request. A text
   --  never acknowledged keeps the request back: the brake stays applied
   --  until the driver has acted on the text that came first
   function Ack_Awaited return Boolean
     with Global => State;

   --  The message of a slot as displayed, to show again on a DMI that
   --  restarted (MSG_DMI_HELLO): Shown when it was shown and not removed
   --  since; its Show output with the request for acknowledgement only
   --  while the acknowledgement is awaited, and the on-board time in ms
   --  when it was shown (its hour and minute, 3.12.3.1.10)
   function Shown (Slot : Positive) return Boolean
     with Global => State,
          Pre => Slot <= Max_Messages;
   function Shown_Output (Slot : Positive) return Output_T
     with Global => State,
          Pre => Slot <= Max_Messages;
   function Shown_Ms (Slot : Positive) return Unsigned_64
     with Global => State,
          Pre => Slot <= Max_Messages;

   --  The records of the cycle for the juridical recording (EVC_Ports,
   --  event 24): byte 2 the kind, byte 3 the id mod 256, byte 4 the class
   Max_Events : constant := 8;
   type Event_T is record
      Kind, B3, B4 : Unsigned_8 := 0;
   end record;
   function Event_Count return Natural
     with Global => State,
          Post => Event_Count'Result <= Max_Events;
   function Event (I : Positive) return Event_T
     with Global => State,
          Pre => I <= Event_Count;

   Event_Displayed    : constant := 1;
   Event_Removed      : constant := 2;
   Event_Acknowledged : constant := 3;
   Event_Rejected     : constant := 4;
   Event_Brake        : constant := 5;

   --  The text of the I-th record of the cycle as it was when recorded,
   --  for the start and the stop of its display (SUBSET-027 4.2.4.16 to
   --  4.2.4.19): Q_TEXT of a fixed text (byte 4 of the record 0), the
   --  length L_TEXT and the bytes X_TEXT of a plain one (byte 4 1)
   function Event_Q_Text (I : Positive) return Natural
     with Global => State,
          Pre  => I <= Event_Count,
          Post => Event_Q_Text'Result <= 255;
   function Event_Length (I : Positive) return Natural
     with Global => State,
          Pre  => I <= Event_Count,
          Post => Event_Length'Result <= Max_Text;
   procedure Event_Text (I : Positive; Text : out Text_T)
     with Global => State,
          Pre => I <= Event_Count;

   --  The driver acknowledgement reports due in the cycle: the text
   --  message identifier and the RBC of the request, the reports made
   --  by the Evaluate of the cycle
   --  @req 3.12.3.5.2
   type Ack_Report_T is record
      Id      : Natural range 0 .. 255 := 0;
      NID_C   : Natural range 0 .. 1023 := 0;
      NID_RBC : Natural range 0 .. 16383 := 0;
   end record;
   function Ack_Report_Count return Natural
     with Global => State,
          Post => Ack_Report_Count'Result <= Max_Events;
   function Ack_Report (I : Positive) return Ack_Report_T
     with Global => State,
          Pre => I <= Ack_Report_Count;

   --  Operations

   procedure Clear
     with Global => (Output => State),
          Post => Output_Count = 0 and then not Service_Brake
                  and then not Emergency_Brake;

   --  3.12.3: the text messages (packets 73, 74) of the radio
   --  messages of the cycle (EVC_Radio_Info, called before the authority
   --  half empties it), referred to the LRBG of their message; stored by
   --  the next Evaluate; from the message First of the table on.
   --  Accepted: 4.8.3, Plain and Fixed Text Information From RBC, A in
   --  level 2, R [2] in the other levels (a general message so stored
   --  is a set of the transition buffer, its texts taken at the release:
   --  EVC_Radio_Authority.Keep_Level_2_Part); not Accepted, none taken
   --  @req 4.8.3.1.1 Table
   procedure Take_Radio (First : Positive := 1; Accepted : Boolean := True)
     with Global => (In_Out => State,
                     Input  => (EVC_Radio_Info.State, EVC_Origins.State,
                                EVC_Position.State));

   --  One cycle: the messages of the balise groups taken into account
   --  (when Taken: 4.8), the driver's acknowledgements, the start and
   --  end conditions in the mode and level of the cycle with the
   --  estimated front end (a frame position) and the on-board time; Asked:
   --  an acknowledgement other than of a text is asked of the driver in
   --  the cycle (a mode, a level transition, a system status message, a
   --  brake's release), which holds the texts to be acknowledged;
   --  Request: the protections' brake asks the acknowledgement of its
   --  release in the cycle (Ack_Awaited counts the texts started before);
   --  Ack_Always: operating with X = 1, the driver's acknowledgement
   --  ends the display of any text whatever its end condition (6.6.2.1.1;
   --  decision: by the X of the cycle the acknowledgement is taken in, a
   --  text stored before the version changed included)
   --  @req 6.6.2.1.1
   procedure Evaluate (Mode        : Mode_T;
                       Level_Valid : Boolean;
                       Level       : Level_T;
                       Est_Front   : Dist_T;
                       Now_Ms      : Unsigned_64;
                       Taken       : Boolean := True;
                       Asked       : Boolean := False;
                       Request     : Boolean := False;
                       Ack_Always  : Boolean := False)
     with Global => (In_Out => State,
                     Input  => (EVC_Position.State,
                                EVC_Driver_Requests.State));

   --  The mode machine took the transition From -> To (the end
   --  sub-condition "mode", 4.10, 4.12)
   procedure Mode_Changed (From, To : Mode_T)
     with Global => (In_Out => State);

   --  A shortening of the stored information (A.3.4.1.2): the stored
   --  location based texts whose start location lies beyond the frame
   --  position X (the new SvL, [8], or the max safe front end, [13]) in
   --  their own direction, deleted (removed from the DMI when shown);
   --  every other text unchanged, its end location included. The texts
   --  taken in the cycle and not yet stored by Evaluate are the new
   --  information and are kept
   --  @req A.3.4.1.3 Table-footnote [8], A.3.4.1.3 Table-footnote [13]
   procedure Delete_Beyond (X : Dist_T)
     with Global => (In_Out => State);

   --  4.8.5.6 a), b): the next item released from the transition buffer
   --  is evaluated: the texts taken before it are stored prior to it
   procedure Next_Message
     with Global => (In_Out => State);

   --  A.3.4.1.3 [8], [13] with 3.8.5.1.5 and 4.8.5.6 b): the location
   --  based texts taken in the cycle and not yet stored (Take_Radio)
   --  whose start location lies beyond X, deleted when their radio
   --  message came before the message of rank From that asks the deletion
   --  (EVC_Position.Rank_T); as the linking's (EVC_Position.Delete_
   --  Linking_Beyond, the user's B8494): a deletion of No_Rank (the
   --  timers of the MA, an item released from a transition buffer, each
   --  after Next_Message) keeps the texts taken since, and so does a text
   --  of No_Rank
   --  @req A.3.4.1.3 Table-footnote [8]
   procedure Delete_Pending_Beyond (X : Dist_T; From : EVC_Position.Rank_T)
     with Global => (In_Out => State);

end EVC_Text_Messages;
