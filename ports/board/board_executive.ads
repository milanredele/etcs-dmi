--  ETCS on-board, the board's executive
--  The cycle of the on-board on its board: the one owner of EVC_Core's
--  entry points, generic over what the hardware gives (the timer, the
--  clock, the watchdog, the storage of the configuration image and of
--  the data kept over No Power, the ports' transport), so that one code
--  runs free on the board's timer and in lock-step on the bench (the
--  tunnel's tick record is the timer's flag, its time the clock).
--
--  Entry points: Start once at the power-up (writes the state, the
--  configuration, EVC_Core's power-up), then Step as often as the main
--  loop polls (a cycle when the timer's flag is set: EVC_Core's inputs,
--  Tick, outputs; the counts), Take_Inputs for a host that drains the
--  transport between cycles.
--
--  What it does, each held by obj/evc_executive_test:
--  X1 Start: the image from the host's storage. None, longer than any
--     format, or refused by EVC_Config: the state No_Image or
--     Image_Refused, EVC_Core never started and nothing sent, ever
--     (the user's rule of 2026-12-10: failed with the brake applied;
--     the brake is the platform's, applied from the power-up until the
--     first TIU command record, ports/tms570/README.md). Accepted:
--     EVC_Core.Configure then Power_Up when the kept data were restored
--     (Restore_Kept), else Initialise; the state Running.
--  X2 The cycle, when the flag is set: the flag cleared; the inputs of
--     the transport to EVC_Core.Handle_Input, in their order; Tick with
--     the time elapsed on the clock since the previous Tick (since Start
--     for the first), not the nominal period, so that the on-board's
--     time stays the wall's when cycles were missed; Take_Outputs, one
--     take of EVC_Outbox.Take_Room bytes (everything queued), to Send.
--  X3 The end of every cycle that completed: the cycle's duration kept
--     (the longest readable); the flag set again before the wait is an
--     overrun, counted; more than Max_Overruns in a row is the state
--     Overrun; the watchdog served, once a cycle, never by a cycle that
--     did not complete (a hang is the watchdog's reset).
--  X4 The failure states (No_Image, Image_Refused, Overrun): the loop
--     goes on at the period, the inputs taken and dropped, EVC_Core
--     neither ticked nor its outputs taken, nothing sent: the on-board
--     stops silently (a fault of the board, the user's rule) and the
--     platform's TIU watchdog brakes on the silence. The chip's watchdog
--     is still served: its expiry is a reset, the reset a power-up, and
--     a power-up would start the on-board anew in No Power with the
--     failure forgotten; served, the failure holds until the power is
--     cut. A hang of the loop itself still expires it.
--  X5 EVC_Core failed by itself (EVC_Core.Failed, the state Running):
--     the cycle goes on as X2, the on-board deciding what it sends: its
--     failure's own records (the emergency brake with the reason
--     "failure") at the next take, then nothing (Tick returns at once).
--
--  The period and the bound on overruns are parameters without a
--  default: the user's, after a measurement on the board.
--
--  SPARK: the unit is SPARK (no access, no exception, integers only);
--  a generic is analysed by gnatprove in its instances, and the
--  instances of today are not SPARK (the bench's Bench_Board, the host
--  test), so no proof covers it yet.

with EVC_Bytes;
with EVC_Ports;
with Interfaces;

generic
   --  The cycle's period, ms, given to Start_Timer
   Period_Ms : Positive;
   --  The overruns allowed in a row before the state Overrun
   Max_Overruns : Natural;

   --  The timer: its compare flag set every Period ms from Start_Timer
   with procedure Start_Timer (Period : Positive);
   with function Flag_Set return Boolean;
   with procedure Clear_Flag;
   --  A free-running clock, ms, wrapping at 2**32
   with function Clock_Ms return Interfaces.Unsigned_32;
   --  The chip's watchdog served
   with procedure Serve_Watchdog;
   --  The configuration image of the host's storage: Length its length
   --  (0: none), its first Image'Length bytes copied into Image
   with procedure Read_Image (Image  : out EVC_Bytes.Byte_Array;
                              Length : out Natural);
   --  The data kept over No Power loaded into EVC_Retained from their
   --  image: Restored when that image was valid
   with procedure Restore_Kept (Restored : out Boolean);
   --  The next input of the transport, Payload (Payload'First .. Last);
   --  Got False when none is left in this cycle
   with procedure Next_Input (Port    : out EVC_Ports.Port_T;
                              Payload : out EVC_Bytes.Byte_Array;
                              Last    : out Natural;
                              Got     : out Boolean);
   --  The output records of a take (EVC_Core.Take_Outputs' format)
   with procedure Send (Data : EVC_Bytes.Byte_Array);

package Board_Executive
  with SPARK_Mode => On
is

   type State_T is
     (Not_Started,     -- before Start: Step does nothing
      Running,         -- EVC_Core runs (failed or not, EVC_Core.Failed)
      No_Image,        -- X1: no image in the storage
      Image_Refused,   -- X1: an image EVC_Config refused
      Overrun);        -- X3: more than Max_Overruns in a row

   --  X1: the power-up
   procedure Start;

   --  X2 to X5: one cycle when the timer's flag is set, else nothing
   procedure Step;

   --  The transport's inputs now: to EVC_Core.Handle_Input while
   --  Running, else dropped
   procedure Take_Inputs;

   function State return State_T;

   --  The executive in a failure state or EVC_Core failed
   function Failed return Boolean;

   --  The cycles completed since Start
   function Cycles return Natural;

   --  The overruns since Start, and in a row now
   function Overruns return Natural;
   function Overruns_In_Row return Natural;

   --  The longest cycle since Start, ms of the clock
   function Longest_Cycle_Ms return Interfaces.Unsigned_32;

   --  EVC_Config.CRC_32 of the image the on-board runs on without its
   --  last four bytes (its own CRC, after which the CRC-32 of any image
   --  is the same), 0 when none
   function Image_Check return Interfaces.Unsigned_32;

end Board_Executive;
