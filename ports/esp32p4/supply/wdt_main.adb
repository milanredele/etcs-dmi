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

--  The watchdog's probe (ports/esp32p4/build.sh watchdog, run on the board
--  by ports/esp32p4/board.sh; the rates of the supply probe's variant,
--  ESP32P4_Supply_Test): the RTC watchdog armed and armed again as the box
--  arms it, its stage 1 an interrupt instead of the reset, so that the end
--  of the stage is seen by its raw bit and timed by the system timer
--  without a reset. Each trial: the watchdog stopped and its bit cleared,
--  armed for First_Ms, after Wait_Ms armed again for Second_Ms, the feed
--  written while it is stopped (the order of ESP32P4_Watchdog.Arm on
--  master before 2026-12-20) or after its enable; then the time of the
--  stage's end from each arm, or none within four seconds.

with Interfaces;          use Interfaces;
with ESP32P4_Board;       use ESP32P4_Board;
with ESP32P4_Clock_Plan;
with ESP32P4_CPU_Clock;
with ESP32P4_Supply_Chip; use type ESP32P4_Supply_Chip.Outcome_T;
with ESP32P4_Supply_Test;
with ESP32P4_Watchdog;    use ESP32P4_Watchdog;
with ESP32P4_Watchdog_Plan;
with Mem_C;
pragma Unreferenced (Mem_C);  --  memcpy and memset, ahead of the runtime's

procedure Wdt_Main is

   Per_Ms : constant := 16_000;  --  the system timer's ticks a millisecond

   Limit_Ms : constant := 4_000;

   --  The ticks since From, 0 when the timer did not latch
   function Since (From : Unsigned_64) return Unsigned_64 is
      Now : constant Unsigned_64 := Ticks;
   begin
      return (if Now >= From then Now - From else 0);
   end Since;

   procedure Trial
     (Name        : String;
      First_Ms    : Positive;
      Wait_Ms     : Natural;
      Second_Ms   : Natural;
      Fed_Stopped : Boolean)
   is
      T0, T1 : Unsigned_64;
      Ended  : Boolean := False;
      At_T   : Unsigned_64 := 0;
   begin
      Stop;
      Clear_Interrupt;
      Put_Line ("wdt: " & Name & ": at " & Image (Ticks / Per_Ms)
                & " ms of the timer, raw "
                & (if Interrupted then "set" else "clear")
                & " after the clear");
      Arm_Test (First_Ms, ESP32P4_Watchdog_Plan.Interrupt, Fed_Stopped);
      T0 := Ticks;
      T1 := T0;
      if Second_Ms > 0 then
         while Since (T0) < Unsigned_64 (Wait_Ms) * Per_Ms loop
            if not Ended and then Interrupted then
               Ended := True;
               At_T := Ticks;
            end if;
         end loop;
         Arm_Test (Second_Ms, ESP32P4_Watchdog_Plan.Interrupt, Fed_Stopped);
         T1 := Ticks;
      end if;
      Put_Line ("wdt: " & Name & ": config " & Hex (Config) & " stage 1 "
                & Image (Unsigned_64 (Stage_1)));
      while not Ended and then Since (T1) < Limit_Ms * Per_Ms loop
         if Interrupted then
            Ended := True;
            At_T := Ticks;
         end if;
      end loop;
      if Ended then
         Put_Line ("wdt: " & Name & ": stage 1 ended "
                   & Image ((At_T - T0) / Per_Ms) & " ms after the first arm, "
                   & (if At_T >= T1
                      then Image ((At_T - T1) / Per_Ms)
                        & " ms after the second"
                      else "before the second"));
      else
         Put_Line ("wdt: " & Name & ": stage 1 did not end within "
                   & Image (Limit_Ms) & " ms of the last arm");
      end if;
   end Trial;

   --  The box's own sequence: the boot's watchdogs stopped and the RWDT
   --  armed at once for the start's 3000 ms (ESP32P4_Start), the supply
   --  switched and the clock started, then armed again for 1000 ms after
   --  the box's own start time at this rate (948 ms at 400 MHz, 1004 ms at
   --  320 on the chip, 2026-12-20): the stage's end from each arm
   --  First: the program's start (the boot's watchdogs, the switch, the
   --  clock); else the RWDT stopped and its bit cleared first
   procedure Box_Trial (First : Boolean; Fed_Stopped : Boolean) is
      Re_Arm_Ms : constant Unsigned_64 :=
        (if ESP32P4_Supply_Test.Rate_MHz = 400 then 948 else 1_004);
      T0     : constant Unsigned_64 := Ticks;
      T1     : Unsigned_64;
      Ended  : Boolean := False;
      At_T   : Unsigned_64 := 0;
      Supply : ESP32P4_Supply_Chip.Outcome_T;
      Switched : Boolean;
   begin
      if First then
         Stop_Boot_Watchdogs;
      else
         Stop;
         Clear_Interrupt;
      end if;
      Arm_Test (3_000, ESP32P4_Watchdog_Plan.Interrupt, Fed_Stopped);
      if First then
         ESP32P4_Supply_Chip.Switch (Supply);
         --  the variant's rate only on the switched supply, as
         --  ESP32P4_Start: a refused switch starts the ROM supply's rates
         Switched := Supply in ESP32P4_Supply_Chip.Switched
                             | ESP32P4_Supply_Chip.Already_Switched;
         ESP32P4_CPU_Clock.Start
           (ESP32P4_Clock_Plan.Start_CPU_MHz
              (Switched, ESP32P4_Supply_Test.Rate_MHz),
            ESP32P4_Clock_Plan.Start_Mem_MHz
              (Switched, ESP32P4_Supply_Test.Mem_MHz));
         Put_Line ("wdt: box: armed at " & Image (T0 / Per_Ms)
                   & " ms of the timer, supply "
                   & ESP32P4_Supply_Chip.Outcome_T'Image (Supply) & ", "
                   & ESP32P4_CPU_Clock.Report);
      end if;
      while Since (T0) < Re_Arm_Ms * Per_Ms loop
         if not Ended and then Interrupted then
            Ended := True;
            At_T := Ticks;
         end if;
      end loop;
      Arm_Test (1_000, ESP32P4_Watchdog_Plan.Interrupt, Fed_Stopped);
      T1 := Ticks;
      while not Ended and then Since (T1) < Limit_Ms * Per_Ms loop
         if Interrupted then
            Ended := True;
            At_T := Ticks;
         end if;
      end loop;
      Put_Line ("wdt: box, fed "
                & (if Fed_Stopped then "stopped" else "enabled")
                & ": armed again " & Image ((T1 - T0) / Per_Ms)
                & " ms after, stage 1 "
                & (if not Ended
                   then "did not end within 4000 ms of it"
                   else "ended " & Image ((At_T - T0) / Per_Ms)
                     & " ms after the first arm"));
   end Box_Trial;

   --  Count short re-arms: armed for 300 ms, armed again 150 ms later for
   --  200 ms; the stage's end 200 ms after the first arm is a feed lost
   --  (the count ran on), 200 ms after the second a feed taken; Poll
   --  reads the raw bit while waiting for the re-arm (the LP bus busy),
   --  else the system timer only
   procedure Count_Trials (Fed_Stopped, Poll : Boolean) is
      Lost, Taken, Other : Natural := 0;
      T0, T1, At_T, Now : Unsigned_64;
      Ended : Boolean;
   begin
      for I in 1 .. 20 loop
         Stop;
         Clear_Interrupt;
         Arm_Test (300, ESP32P4_Watchdog_Plan.Interrupt, Fed_Stopped);
         T0 := Ticks;
         Ended := False;
         loop
            Now := Ticks;
            exit when Now = 0 or else Now >= T0 + 150 * Per_Ms;
            if Poll and then Interrupted then
               Ended := True;
            end if;
         end loop;
         Arm_Test (200, ESP32P4_Watchdog_Plan.Interrupt, Fed_Stopped);
         T1 := Ticks;
         At_T := T1;
         while not Ended and then Since (T1) < 1_000 * Per_Ms loop
            if Interrupted then
               Ended := True;
               At_T := Ticks;
            end if;
         end loop;
         if not Ended or else At_T = T1 then
            Other := Other + 1;
         elsif At_T - T1 < 120 * Per_Ms then
            Lost := Lost + 1;
         else
            Taken := Taken + 1;
         end if;
      end loop;
      Put_Line ("wdt: count, fed "
                & (if Fed_Stopped then "stopped" else "enabled")
                & (if Poll then ", polling" else ", timer only")
                & ": lost " & Image (Unsigned_64 (Lost))
                & ", taken " & Image (Unsigned_64 (Taken))
                & ", other " & Image (Unsigned_64 (Other)) & " of 20");
   end Count_Trials;

begin
   Box_Trial (First => True, Fed_Stopped => True);
   Box_Trial (First => False, Fed_Stopped => True);
   Box_Trial (First => False, Fed_Stopped => False);
   Count_Trials (Fed_Stopped => True, Poll => True);
   Count_Trials (Fed_Stopped => True, Poll => False);
   Count_Trials (Fed_Stopped => False, Poll => True);
   Count_Trials (Fed_Stopped => False, Poll => False);
   Trial ("single, fed stopped", 1_000, 0, 0, Fed_Stopped => True);
   Trial ("600 then 1000, fed stopped", 3_000, 600, 1_000, True);
   Trial ("600 then 1000, fed enabled", 3_000, 600, 1_000, False);
   Trial ("1200 then 1000, fed stopped", 3_000, 1_200, 1_000, True);
   Trial ("1200 then 1000, fed enabled", 3_000, 1_200, 1_000, False);
   Trial ("single, fed enabled", 1_000, 0, 0, Fed_Stopped => False);
   Stop;
   Put_Line ("wdt: done");
   Idle;
end Wdt_Main;
