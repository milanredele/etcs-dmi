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

with Net_Wire; use Net_Wire;
with Net_Box; use Net_Box;

package body Net_Loop is

   A, B : Box_T;
   Out_Frame : Frame_T := (others => 0);
   Data : Octets (1 .. Max_Payload) := (others => 0);
   Taken : Octets (1 .. Max_Payload) := (others => 0);
   Now : Time_T := 0;
   R : Result_T;

   function Pattern (Length, Code, I : Natural) return Octet is
     (Octet ((I * 31 + Length * 7 + Code) mod 256));

   --  A frame onto the wire: into the digest, then to box To (1 A, 2 B)
   procedure Deliver (Frame : Octets; To : Positive) is
      Got : Boolean;
      From : Partner_Index;
      N : Payload_Length_T;
      Code : constant Natural := (if To = 2 then 12 else 21);
      Right : Boolean := True;
   begin
      for X of Frame loop
         R.Digest := (R.Digest xor Unsigned_32 (X)) * 16#0100_0193#;
      end loop;
      R.Frames := R.Frames + 1;
      if To = 1 then
         Receive (A, Frame, Now, Got, From, Taken, N);
      else
         Receive (B, Frame, Now, Got, From, Taken, N);
      end if;
      if Got then
         for I in 1 .. N loop
            Right := Right and then Taken (I) = Pattern (N, Code, I);
         end loop;
         if Right and then From = 1 then
            R.Crossed := R.Crossed + 1;
         else
            R.Wrong := R.Wrong + 1;
         end if;
      end if;
   end Deliver;

   --  The frames the boxes owe, each to the other, until none
   procedure Settle is
      N : Natural;
      Progress : Boolean := True;
   begin
      while Progress loop
         Progress := False;
         Take_Frame (A, Out_Frame, N);
         if N > 0 then
            Deliver (Out_Frame (1 .. N), 2);
            Progress := True;
         end if;
         Take_Frame (B, Out_Frame, N);
         if N > 0 then
            Deliver (Out_Frame (1 .. N), 1);
            Progress := True;
         end if;
      end loop;
   end Settle;

   procedure Send_From (Sender : Positive; Size : Natural) is
      N : Natural;
      Code : constant Natural := (if Sender = 1 then 12 else 21);
   begin
      for I in 1 .. Size loop
         Data (I) := Pattern (Size, Code, I);
      end loop;
      if Sender = 1 then
         Send (A, 1, Data (1 .. Size), Now, Out_Frame, N);
      else
         Send (B, 1, Data (1 .. Size), Now, Out_Frame, N);
      end if;
      if N > 0 then
         Deliver (Out_Frame (1 .. N), 3 - Sender);
      end if;
      Settle;
   end Send_From;

   procedure Run (Result : out Result_T) is
      MAC_A : constant MAC_T := (16#02#, 0, 16#5E#, 16#10#, 0, 1);
      MAC_B : constant MAC_T := (16#02#, 0, 16#5E#, 16#10#, 0, 2);
      IP_A : constant IPv4_T := 16#C0A8_0A01#;
      IP_B : constant IPv4_T := 16#C0A8_0A02#;
   begin
      R := (others => <>);
      R.Digest := 16#811C_9DC5#;
      Start (A, (MAC => MAC_A, IP => IP_A, Port => 5100,
                 Partners => (1 => (IP_B, 5101, False, Zero_MAC),
                              others => <>),
                 Count => 1, others => <>));
      Start (B, (MAC => MAC_B, IP => IP_B, Port => 5101,
                 Partners => (1 => (IP_A, 5100, False, Zero_MAC),
                              others => <>),
                 Count => 1, others => <>));
      Now := Time_T'Last - 1_000;
      for Size in 0 .. Max_Payload loop
         Now := Now + 20;
         Send_From (1, Size);
         Send_From (2, Size);
      end loop;
      Result := R;
   end Run;

   Hex_Digits : constant String := "0123456789abcdef";

   function Decimal (Value : Natural) return String is
     (if Value < 10 then (1 => Hex_Digits (Value + 1))
      else Decimal (Value / 10) & Hex_Digits (Value mod 10 + 1));

   function Image (Result : Result_T) return String is
      Text : String (1 .. 8);
      V : Unsigned_32 := Result.Digest;
   begin
      for I in reverse Text'Range loop
         Text (I) := Hex_Digits (Natural (V and 15) + 1);
         V := Shift_Right (V, 4);
      end loop;
      return "digest " & Text & " frames " & Decimal (Result.Frames)
        & " crossed " & Decimal (Result.Crossed) & " wrong "
        & Decimal (Result.Wrong);
   end Image;

end Net_Loop;
