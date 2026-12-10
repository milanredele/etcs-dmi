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

--  Two boxes of Net_Box back to back, the same on the host (obj/net_test)
--  and on the target under QEMU (ports/net/qemu): ARP resolving, then a
--  payload of every length 0 .. 1472 each way, and a digest of every
--  frame's bytes in their order. The two digests equal say that the
--  layers write the same bytes on the little-endian host and on the
--  big-endian target. No I/O, no allocation: it builds for the board's
--  runtime.
with Interfaces; use Interfaces;

package Net_Loop is

   type Result_T is record
      Digest  : Unsigned_32 := 0;  -- FNV-1a over the frames' bytes
      Frames  : Natural := 0;
      Crossed : Natural := 0;      -- payloads taken as they were sent
      Wrong   : Natural := 0;      -- payloads taken otherwise
   end record;

   --  The payloads that cross when all is well
   Expected : constant := 2 * 1473;

   procedure Run (Result : out Result_T);

   --  "digest 1234abcd frames N crossed N wrong N"
   function Image (Result : Result_T) return String;

end Net_Loop;
