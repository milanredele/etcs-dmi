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

--  SHA-256 (FIPS 180-4) of a block of memory, in software, for the DMI's
--  program on the ESP32-P4: the frame's digest printed on UART0 and
--  compared by ports/esp32p4/run.sh with the host's golden (equal digests
--  check this unit too). The chip's SHA accelerator is not used.

with System;

package ESP32P4_SHA256 is

   --  The digest of the Length bytes at Addr, as 64 lowercase hexadecimal
   --  digits
   function Digest (Addr : System.Address; Length : Natural) return String
     with Post => Digest'Result'Length = 64;

end ESP32P4_SHA256;
