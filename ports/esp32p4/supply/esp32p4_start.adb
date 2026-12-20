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

with ESP32P4_Board;
with ESP32P4_Brownout_Chip;
with ESP32P4_CPU_Clock;
with ESP32P4_Watchdog;

package body ESP32P4_Start is

   use ESP32P4_Supply_Chip;
   use type ESP32P4_Brownout_Chip.Outcome_T;

   Outcome : Outcome_T := Stopped;
   Tried   : Boolean := False;  --  whether Start ran the switch
   Brownout : ESP32P4_Brownout_Chip.Outcome_T := ESP32P4_Brownout_Chip.Not_Run;

   procedure Stop_And_Arm (Arm_Ms : Natural) is
   begin
      ESP32P4_Board.Stop_Boot_Watchdogs;
      if Arm_Ms > 0 then
         ESP32P4_Watchdog.Arm (Arm_Ms);
      end if;
   end Stop_And_Arm;

   procedure Start
     (Rate_MHz : Natural := ESP32P4_Clock_Plan.Target_CPU_MHz;
      Mem_MHz  : Natural := ESP32P4_Clock_Plan.Box_Max_Mem_MHz;
      Arm_Ms   : Natural := 0;
      Clock    : Boolean := True) is
   begin
      Stop_And_Arm (Arm_Ms);
      Switch (Outcome);
      Tried := True;
      ESP32P4_Brownout_Chip.Arm (Brownout);
      if Clock then
         ESP32P4_CPU_Clock.Start
           (ESP32P4_Clock_Plan.Start_CPU_MHz (Switched, Rate_MHz),
            ESP32P4_Clock_Plan.Start_Mem_MHz (Switched, Mem_MHz));
      end if;
   end Start;

   procedure Start_Unswitched
     (Rate_MHz : Natural;
      Mem_MHz  : Natural;
      Arm_Ms   : Natural := 0) is
   begin
      Stop_And_Arm (Arm_Ms);
      ESP32P4_CPU_Clock.Start (Rate_MHz, Mem_MHz);
   end Start_Unswitched;

   function Supply return Outcome_T is (Outcome);

   function Switched return Boolean is
     (Outcome in ESP32P4_Supply_Chip.Switched | Already_Switched);

   --  literal pieces, no string built on the stack (the board's stack
   --  bound takes no dynamic frame)
   procedure Put_Report is
   begin
      if not Tried then
         ESP32P4_Board.Put ("start: supply not switched (a test's control)");
      else
         case Outcome is
            when ESP32P4_Supply_Chip.Switched =>
               ESP32P4_Board.Put ("start: supply SWITCHED");
            when Already_Switched =>
               ESP32P4_Board.Put ("start: supply ALREADY_SWITCHED");
            when Refused =>
               ESP32P4_Board.Put
                 ("start: supply REFUSED, the ROM's kept (at most its rates)");
            when Stopped =>
               ESP32P4_Board.Put
                 ("start: supply STOPPED, the ROM's kept (at most its rates)");
         end case;
      end if;
      case Brownout is
         when ESP32P4_Brownout_Chip.Armed =>
            ESP32P4_Board.Put ("; brown-out ARMED");
         when ESP32P4_Brownout_Chip.Already_Armed =>
            ESP32P4_Board.Put ("; brown-out ALREADY_ARMED");
         when ESP32P4_Brownout_Chip.Refused =>
            ESP32P4_Board.Put ("; brown-out REFUSED, nothing written");
         when ESP32P4_Brownout_Chip.Stopped =>
            ESP32P4_Board.Put ("; brown-out STOPPED");
         when ESP32P4_Brownout_Chip.Not_Run =>
            ESP32P4_Board.Put ("; brown-out not armed");
      end case;
      if Brownout /= ESP32P4_Brownout_Chip.Not_Run then
         ESP32P4_Board.Put (" (read fib ");
         ESP32P4_Board.Put (ESP32P4_Board.Hex (ESP32P4_Brownout_Chip.FIB_Read));
         ESP32P4_Board.Put (" mode1 ");
         ESP32P4_Board.Put
           (ESP32P4_Board.Hex (ESP32P4_Brownout_Chip.Mode_1_Read));
         ESP32P4_Board.Put (")");
      end if;
      ESP32P4_Board.Put ("; ");
      ESP32P4_Board.Put_Line (ESP32P4_CPU_Clock.Report);
   end Put_Report;

end ESP32P4_Start;
