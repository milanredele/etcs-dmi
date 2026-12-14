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

package body ESP32P4_Emu_Net is

   --  The first byte of the UDP header of a frame of N bytes that is UDP
   --  over IPv4 with its header inside the frame, else 0
   function UDP_Start (F : Net_Ethernet.Frame_T; N : Natural)
     return Natural
   is
      IHL : Natural;
   begin
      if N < 42 or else N > F'Last
        or else F (13) /= 16#08# or else F (14) /= 16#00#
        or else F (24) /= 17
      then
         return 0;
      end if;
      IHL := Natural (F (15) and 16#0F#) * 4;
      if IHL < 20 or else 15 + IHL + 7 > N then
         return 0;
      end if;
      return 15 + IHL;
   end UDP_Start;

   procedure Fill_UDP_Checksum (F      : in out Net_Ethernet.Frame_T;
                                N      : Natural;
                                Filled : in out Unsigned_32)
   is
      U   : constant Natural := UDP_Start (F, N);
      Len : Natural;
      Sum : Unsigned_32 := 0;
   begin
      if U = 0 then
         return;
      end if;
      Len := Natural (F (U + 4)) * 256 + Natural (F (U + 5));
      if Len < 8 or else U + Len - 1 > N
        or else F (U + 6) /= 0 or else F (U + 7) /= 0
      then
         return;
      end if;
      --  the pseudo-header: the addresses, the protocol, the length
      for I in 0 .. 3 loop
         Sum := Sum + Unsigned_32 (F (27 + 2 * I)) * 256
                    + Unsigned_32 (F (28 + 2 * I));
      end loop;
      Sum := Sum + 17 + Unsigned_32 (Len);
      for I in 0 .. Len - 1 loop
         Sum := Sum + (if I mod 2 = 0 then Unsigned_32 (F (U + I)) * 256
                       else Unsigned_32 (F (U + I)));
      end loop;
      while Sum > 16#FFFF# loop
         Sum := (Sum and 16#FFFF#) + Shift_Right (Sum, 16);
      end loop;
      Sum := (not Sum) and 16#FFFF#;
      if Sum = 0 then
         Sum := 16#FFFF#;
      end if;
      F (U + 6) := Unsigned_8 (Shift_Right (Sum, 8));
      F (U + 7) := Unsigned_8 (Sum and 16#FF#);
      Filled := Filled + 1;
   end Fill_UDP_Checksum;

   procedure Source_Port (F     : Net_Ethernet.Frame_T;
                          N     : Natural;
                          From  : IPv4_Bytes;
                          Port  : out Unsigned_16;
                          Found : out Boolean)
   is
      U : constant Natural := UDP_Start (F, N);
   begin
      Port := 0;
      Found := U /= 0
        and then F (27) = From (1) and then F (28) = From (2)
        and then F (29) = From (3) and then F (30) = From (4);
      if Found then
         Port := Unsigned_16 (F (U)) * 256 + Unsigned_16 (F (U + 1));
      end if;
   end Source_Port;

end ESP32P4_Emu_Net;
