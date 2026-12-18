--  ETCS DMI
--  Copyright (C) 2026  Milan Redele
--
--  This program is free software: you can redistribute it and/or modify
--  it under the terms of the GNU General Public License as published by
--  the Free Software Foundation, either version 3 of the License, or
--  (at your option) any later version.
--
--  This program is distributed in the hope that it will be useful,
--  but WITHOUT ANY WARRANTY; without even the implied warranty of
--  MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
--  GNU General Public License for more details.
--
--  You should have received a copy of the GNU General Public License
--  along with this program.  If not, see <https://www.gnu.org/licenses/>.

--  The cross-check of the DMI box's two counters, without a register:
--  the system timer's ticks (16 per microsecond, TRM 17.4: the crystal's
--  40 MHz over 2.5), which are the box's time, against the core's cycle
--  counter at the rate measured against the timer at the box's start. A
--  timer that stands, or runs slow or fast against the cycles beyond the
--  tolerance over a window, is a fault of the box's clock (the user's
--  decision of 2026-12-18 on B11055: the DMI's failure picture follows).
--  ESP32P4_Clock reads the counters and keeps a window; obj/esp32p4_
--  clock_test checks this unit on the host.

with Interfaces; use Interfaces;

package ESP32P4_Clock_Check is

   --  The system timer's ticks in a millisecond
   Ticks_Per_Ms : constant := 16_000;

   --  The width of the timer's counter (its high register's 20 bits)
   Counter_Mask : constant Unsigned_64 := 2**52 - 1;

   --  The ticks from the read Last to the read Now of the 52-bit counter:
   --  their difference modulo its width, so that a wrap (Now below Last)
   --  is time that passed, not a clock that stands
   function Ticks_Between (Last, Now : Unsigned_64) return Unsigned_64 is
     ((Now - Last) and Counter_Mask);

   --  The cycles per millisecond that Cycles over Ticks give; 0 for no
   --  tick
   function Rate (Ticks, Cycles : Unsigned_64) return Unsigned_64 is
     (if Ticks = 0 then 0 else Cycles * Ticks_Per_Ms / Ticks);

   --  The window over which the counters are compared
   Window_Ms : constant := 1_000;

   --  decision: the tolerance, the timer's ticks over a window within
   --  5 % of the ticks the cycles give at the measured rate (the user's
   --  number to confirm; the example of the recommendation was a factor
   --  of 2): on the board both counters come from the one crystal (the
   --  timer by its divider, the cycles through the CPLL), so the crystal's
   --  own tolerance cancels; their ratio was 2.5 and 20 cycles a tick to
   --  within 4 ppm over every second measured (2026-12-18); 5 % leaves the
   --  reads' skew (tens of cycles) four orders of room and bounds the
   --  error of the DMI's 1000 ms silence to 50 ms, one of the box's cycles
   Board_Tolerance_Percent : constant := 5;

   --  A tolerance of 0: only a standing timer is judged (the emulator's
   --  variant, where the cycle counter counts instructions, not time)
   Standing_Only : constant := 0;

   type Verdict_T is (Agree, Standing, Slow, Fast);

   --  Ticks and Cycles counted over the same stretch, judged against
   --  Cycles_Per_Ms: Standing when no tick came while cycles did, Slow or
   --  Fast when the ticks are off the cycles' by more than
   --  Tolerance_Percent (0: only Standing)
   function Judge
     (Ticks, Cycles, Cycles_Per_Ms : Unsigned_64;
      Tolerance_Percent            : Natural) return Verdict_T
     with Pre => Cycles_Per_Ms > 0 and then Cycles_Per_Ms < 2**32
                 and then Cycles < 2**40 and then Tolerance_Percent < 100;

   --  The core's cycles in a millisecond of the timer measured at the
   --  start (Measured) against the rate the core's clock was set to (Set,
   --  320 000 on the PLL, 40 000 on the crystal): Slow when a millisecond
   --  of the timer takes more cycles than the set rate's beyond the
   --  tolerance (the timer runs slow), Fast when fewer, Agree within it
   --  or with a tolerance of 0. So a timer wrong by a factor from the
   --  power-up is found, which the windows, judged at the measured rate,
   --  cannot find
   function Judge_Rate
     (Measured, Set       : Unsigned_64;
      Tolerance_Percent   : Natural) return Verdict_T
     with Pre => Measured < 2**40 and then Set < 2**40
                 and then Tolerance_Percent < 100;

   --  The counters at the window's start
   type Window_T is record
      Ticks   : Unsigned_64 := 0;
      Cycles  : Unsigned_64 := 0;
      Started : Boolean := False;
   end record;

   --  The counters now (Ticks the timer's count since the box's start,
   --  Cycles the core's counter, both never decreasing modulo 2**64): the
   --  window opened at the first call; Agree while it lasts; once a
   --  window's cycles at the rate or a window's ticks have passed, the
   --  judgement of the stretch and a new window from now
   procedure Step
     (W                 : in out Window_T;
      Ticks, Cycles     : Unsigned_64;
      Cycles_Per_Ms     : Unsigned_64;
      Tolerance_Percent : Natural;
      Verdict           : out Verdict_T)
     with Pre => Cycles_Per_Ms > 0 and then Cycles_Per_Ms < 2**32
                 and then Tolerance_Percent < 100;

end ESP32P4_Clock_Check;
