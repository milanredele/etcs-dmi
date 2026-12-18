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

--  What the first program needs of the ESP32-P4 after its ROM: the boot's
--  watchdogs stopped and the line out on UART0, which the kit's CH343P
--  bridge carries to the PC (GPIO37 TXD, set up by the ROM). Every address
--  and bit is the technical reference manual's (version 1.0; the page in
--  ports/esp32p4/README.md); what the ROM leaves set (UART0's clock, rate
--  and pins) is assumed, the checklist of the first hour with the board.
--  Entry points, in the program's order: Stop_Boot_Watchdogs, then any
--  number of Put and Put_Line, then Idle, or Restart on a fault. Also the
--  runtime's last chance handler and the core's exceptions (esp32p4_trap,
--  the start's mtvec): a line, then Restart.

with Interfaces;

package ESP32P4_Board is

   --  Clear the flash boot protection of MWDT0 and RWDT and disable both
   --  (TRM 19.2.2.4), and let the super watchdog feed itself (TRM 19.3)
   procedure Stop_Boot_Watchdogs;

   --  The characters of Text into UART0's transmit FIFO, waiting while it
   --  is nearly full
   procedure Put (Text : String);

   --  Text, then CR LF
   procedure Put_Line (Text : String);

   --  Value as 0x and eight hexadecimal digits
   function Hex (Value : Interfaces.Unsigned_32) return String;

   --  The decimal digits of Value
   function Image (Value : Interfaces.Unsigned_64) return String;

   --  The stack pointer the ROM jumped to the entry with (saved by the
   --  start, ports/esp32p4/first/start.S)
   function ROM_Stack_Pointer return Interfaces.Unsigned_32;

   --  Wait for an interrupt, for ever (none is enabled)
   procedure Idle with No_Return;

   --  The chip's HP system reset by software: UART0's last bytes sent,
   --  then LP_SYSTEM_SYS_SW_RST written ([TRM] Register 22.102
   --  LP_SYSTEM_SYS_CTRL_REG, 0x5011_0008 bit 1, p. 1765; Table 12.1-1
   --  p. 1075: the HP core software reset, code 0x03, resets the HP
   --  CPUs, the HP peripherals and the HP GPIO, the DSI's stream among
   --  them; the LP system is kept); the ROM then starts the program from
   --  the flash again. Decision (the user's of 2026-12-18 for the box: a
   --  fault restarts the box, no count and no limit): of the chip's
   --  means, the one that needs the least of a damaged program, a load
   --  and a store with no call and no stack (a watchdog armed short needs
   --  its key and four registers, the ROM's reset function a call on the
   --  stack that has just overflowed).
   procedure Restart with No_Return;

end ESP32P4_Board;
