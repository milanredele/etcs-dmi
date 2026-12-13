--  ETCS on-board, the board's executive
--  The cycle of the on-board on its board: the one owner of EVC_Core's
--  entry points, generic over what the hardware gives (the timer, the
--  clock, the watchdog, the storage of the configuration image and of
--  the data kept over No Power, the ports' transport), so that one code
--  runs free on the board's timer and in lock-step on the bench (the
--  tunnel's tick record is the timer's flag, its time the clock).
--
--  Entry points: Start at every power-up, a reset by the watchdog
--  included (writes every variable of the unit, the watchdog started,
--  the configuration, EVC_Core's power-up), then Step as often as the
--  main loop polls (a cycle when the timer's flag is set: EVC_Core's
--  inputs, Tick, outputs; the counts), Take_Inputs for a host that
--  drains the transport between cycles.
--
--  A fault of the board restarts the board, System Failure found by the
--  on-board is held (the user's decision of 2026-12-11): in the failure
--  states of X1 and X3 the chip's watchdog is not served, its expiry is
--  the reset and the reset a power-up, with no count and no limit of
--  restarts (a cause that stays loops: from outside the same as staying
--  failed, silent, the platform's brake applied from the power-up until
--  the first command); EVC_Core.Failed (X5) is served on, because
--  SUBSET-026 4.6.2 (the table, PDF page 48) leaves System Failure only
--  to No Power by [29] "the ERTMS/ETCS on-board equipment is NOT
--  powered" and to Isolation by [1], a reset being an exit the table
--  does not have, and 4.4.5.1.2 (page 13) commands the emergency brake
--  permanently there.
--
--  What it does, each held by obj/evc_executive_test:
--  X1 Start: every variable of the unit written (nothing of a run
--     before a reset survives here), the watchdog started first (so
--     that a failure state below expires it), EVC_Core put in its
--     power-up state (Initialise), then the image from the host's
--     storage. None, longer than any format, or refused by EVC_Config:
--     the state No_Image or Image_Refused, EVC_Core never started and
--     nothing sent (the brake is the platform's, applied from the
--     power-up until the first TIU command record,
--     ports/tms570/README.md). Accepted: EVC_Core.Configure then
--     Power_Up with the start's kind (Start_Kind) when the kept data
--     were restored (Restore_Kept, read again at every start: a reset
--     is a power-up for the on-board, the data of 4.10's column NP
--     restored "invalid", 4.11.1.1, but a reset with the power on of an
--     on-board whose image holds the mark of System Failure comes up in
--     SF, the mark of Isolation in IS; after the power was off an image
--     with either mark, or with the mark of a fault memorised in
--     Passive Shunting (4.4.20.1.10, the fault not kept), is read as
--     after a cold movement, nothing of it revalidated, 4.11.1.3; so is
--     any image at a reset); no valid kept image, at a reset
--     with the power on (whatever the mode was, IS included) as after
--     the power was off: the store is damaged (a board's installation
--     writes the empty image, EVC_Retained.Installation_Image, into
--     both copies, so that an installed board never meets the case
--     undamaged), the on-board comes up in SF once
--     (EVC_Core.Power_Up_Damaged: the emergency brake commanded, the
--     failure told, held until the power is cut; the user's decisions
--     of 2026-12-11 and 2026-12-12), leaving in the store a valid image
--     with nothing kept and the mark, which the next power-up after the
--     power was off restores as a new on-board (the national values at
--     their defaults, no Virtual Balise Cover, no language); the state
--     Running. The failure states come
--     first: a reset whose configuration image is missing or refused is
--     No_Image or Image_Refused whatever the kept copies hold. Then the
--     host writes the image of the power-up (EVC_Core.Take_Retained,
--     over EVC_Retained.Next_Copy: the copy not used, the other left
--     whole if the write is cut) before the first cycle, so that a reset
--     in the first cycle finds the mark of an earlier System Failure
--     dropped after the power was off (the bench's Bench_Board sends it
--     as it sends a cycle's; the board's store when it has one, B10017).
--     A board not installed (its copies never written) comes up in SF
--     at its first power-up and writes the image of it: a new on-board
--     at the second.
--  X2 The cycle, when the flag is set: the flag cleared; the inputs of
--     the transport to EVC_Core.Handle_Input, in their order; Tick with
--     the time elapsed on the clock since the previous Tick (since Start
--     for the first), not the nominal period, so that the on-board's
--     time stays the wall's when cycles were missed; Take_Outputs, one
--     take of EVC_Outbox.Take_Room bytes (everything queued), to Send.
--  X3 The end of every cycle that completed: the cycle's duration kept
--     (the longest readable); the flag set again before the wait is an
--     overrun, counted; more than Max_Overruns in a row is the state
--     Overrun; while Running, the watchdog served, once a cycle, after
--     the cycle's Send, never by a cycle that did not complete (a hang
--     is the watchdog's reset) nor by the cycle that found the overrun
--     beyond the bound.
--  X4 The failure states (No_Image, Image_Refused, Overrun), until the
--     watchdog's reset: EVC_Core neither given an input nor ticked nor
--     its outputs taken, nothing sent, the watchdog not served. When the
--     flag is set the flag is cleared and the transport's inputs are
--     taken and dropped, nothing else (no cycle counted): needed by the
--     bench, where no watchdog runs and a failure state lasts until the
--     PC's next power-up, its inputs held for the turn being released
--     every turn; on the board harmless (the reset follows within the
--     watchdog's time and starts the transport anew).
--  X5 EVC_Core failed by itself (EVC_Core.Failed, the state Running):
--     the cycle goes on as X2 and X3, the watchdog served, the on-board
--     deciding what it takes and sends: its failure's own records (the
--     emergency brake with the reason "failure") at the next take, then
--     nothing; of the inputs given it takes the driver's isolation only,
--     in SF (4.6.2: SF left to IS by [1]), and the next Tick enters IS,
--     sent once (the TIU command record without a command, 4.4.3.1.1,
--     the mode to the DMI, the record), failed in IS after it; in IS
--     every further isolation taken has the next Tick send the mode to
--     the DMI again, that one record (4.4.3.1.2, the user's decision of
--     2026-12-13); held until the power is cut.
--
--  Lost with a restart (named, not built; no diagnostics yet): the
--  reason of the failure (it would be written to the store before the
--  watchdog runs out). A hang while the on-board is in System Failure
--  resets it too; the restart comes up in SF again from the mark of
--  the kept image when Start_Kind says the power stayed on (4.6.2: SF
--  is left by [29] or [1] only), or from no valid image (the store
--  damaged). A reset in the very cycle that enters System Failure,
--  before the host wrote that cycle's image, comes up from the image
--  before it, without the mark: SF forgotten (accepted by the user on
--  2026-12-11, a named limit); the same of the cycle that enters
--  Isolation: IS forgotten. An on-board failed in IS, or isolated out of
--  SF, comes up from the mark of Isolation as an IS not failed: nothing
--  leaves IS but the power, and in IS the on-board commands no brake
--  (4.4.3.1.1).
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
with EVC_Retained;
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
   --  The chip's watchdog started (from then on its expiry is the
   --  reset unless served), then served
   with procedure Start_Watchdog;
   with procedure Serve_Watchdog;
   --  The configuration image of the host's storage: Length its length
   --  (0: none), its first Image'Length bytes copied into Image
   with procedure Read_Image (Image  : out EVC_Bytes.Byte_Array;
                              Length : out Natural);
   --  The data kept over No Power loaded into EVC_Retained from their
   --  image: Restored when that image was valid
   with procedure Restore_Kept (Restored : out Boolean);
   --  Which start this is (EVC_Retained.Start_T): the chip's reset cause
   --  on the board, a power-on reset or any other; the default, a
   --  power-up after the power was off, is the bench's until its PC
   --  carries the kind
   with function Start_Kind return EVC_Retained.Start_T
     is EVC_Retained.Power_Was_Off;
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
