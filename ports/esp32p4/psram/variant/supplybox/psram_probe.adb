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

with ESP32P4_Board;       use ESP32P4_Board;
with ESP32P4_CPU_Clock;
with ESP32P4_Supply_Chip; use ESP32P4_Supply_Chip;
with Interfaces;          use Interfaces;

package body PSRAM_Probe is

   procedure Before_Start is
      Outcome : Outcome_T;
   begin
      Switch (Outcome);
      Put_Line ("psram: supply " & (case Outcome is
                                       when Switched         => "switched",
                                       when Already_Switched => "already switched",
                                       when Refused          => "refused",
                                       when Stopped          => "stopped"));
      ESP32P4_CPU_Clock.Start;
      Put_Line ("psram: core at " & Image (Unsigned_64 (ESP32P4_CPU_Clock.CPU_MHz)) & " MHz");
   end Before_Start;

end PSRAM_Probe;
