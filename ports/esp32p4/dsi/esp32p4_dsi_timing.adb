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

package body ESP32P4_DSI_Timing is

   subtype Wide is Long_Long_Integer;

   function Byte_Clocks
     (Pixels : Natural; Lane_Mbps : Positive; Pixel_KHz : Positive)
      return Natural
   is
      Num : constant Wide := Wide (Pixels) * Wide (Lane_Mbps) * 1000;
      Den : constant Wide := 8 * Wide (Pixel_KHz);
   begin
      return Natural ((Num + Den / 2) / Den);
   end Byte_Clocks;

   function Frame_MilliHz (T : Video_Timing_T) return Natural is
      Dots : constant Wide := Wide (H_Total (T)) * Wide (V_Total (T));
   begin
      if Dots = 0 then
         return 0;
      end if;
      return Natural (Wide (T.Pixel_KHz) * 1_000_000 / Dots);
   end Frame_MilliHz;

   --  The bytes a lane carries for a line of 24-bit pixels in burst mode,
   --  with the sync events' and the long packet's overhead (a header of
   --  4 bytes and a checksum of 2 for the pixels, 4 for each of the
   --  line's two short packets): what must fit in the line's time
   function Fits_Burst
     (T : Video_Timing_T; Lanes : Positive; Lane_Mbps : Positive)
      return Boolean
   is
      Per_Lane : constant Natural := (T.H_Active * 3 + 6 + 8) / Lanes + 1;
   begin
      return Per_Lane
        < Byte_Clocks (H_Total (T), Lane_Mbps, T.Pixel_KHz);
   end Fits_Burst;

   --  Table 44.4-4: the lower bound of each range in Mbit/s and its code
   type Range_Row is record
      From : Natural;
      Code : Unsigned_8;
   end record;
   type Range_Table is array (Positive range <>) of Range_Row;

   HS_Ranges : constant Range_Table :=
     ((80, 16#00#), (90, 16#10#), (100, 16#20#), (110, 16#01#),
      (130, 16#11#), (140, 16#21#), (150, 16#02#), (170, 16#12#),
      (180, 16#22#), (200, 16#03#), (220, 16#13#), (240, 16#23#),
      (250, 16#04#), (270, 16#14#), (300, 16#05#), (330, 16#15#),
      (360, 16#25#), (400, 16#06#), (450, 16#16#), (500, 16#07#),
      (550, 16#17#), (600, 16#08#), (650, 16#18#), (700, 16#09#),
      (750, 16#19#), (800, 16#29#), (850, 16#39#), (900, 16#0A#),
      (950, 16#1A#), (1000, 16#2A#), (1050, 16#3A#), (1100, 16#0B#),
      (1150, 16#1B#), (1200, 16#2B#), (1250, 16#3B#), (1300, 16#0C#),
      (1350, 16#1C#), (1400, 16#2C#), (1450, 16#3C#));
   HS_Top : constant := 1500;

   function HS_Freq_Range (Lane_Mbps : Natural) return Unsigned_8 is
      Code : Unsigned_8 := 16#FF#;
   begin
      if Lane_Mbps > HS_Top then
         return 16#FF#;
      end if;
      for R of HS_Ranges loop
         if Lane_Mbps >= R.From then
            Code := R.Code;
         end if;
      end loop;
      return Code;
   end HS_Freq_Range;

   --  Table 44.4-7: the lower bound of each VCO band in MHz, its range,
   --  charge pump and filter
   type VCO_Row is record
      From              : Natural;
      Range_Code, ICP, LPF : Unsigned_8;
   end record;
   type VCO_Table is array (Positive range <>) of VCO_Row;

   VCO_Bands : constant VCO_Table :=
     ((80, 0, 4, 16#10#), (110, 0, 8, 16#08#), (150, 0, 12, 16#08#),
      (200, 1, 12, 16#08#), (250, 1, 2, 16#08#), (300, 2, 5, 16#08#),
      (400, 2, 5, 16#01#), (500, 3, 6, 16#10#), (600, 3, 6, 16#04#),
      (700, 4, 6, 16#04#), (900, 5, 7, 16#10#), (1100, 6, 7, 16#08#),
      (1300, 7, 7, 16#08#));
   VCO_Top : constant := 1500;

   function PLL_For (Ref_KHz : Positive; Lane_Mbps : Positive) return PLL_T
   is
      Target : constant Wide := Wide (Lane_Mbps) * 1000;
      Ref    : constant Wide := Wide (Ref_KHz);
      Best   : PLL_T;
      Best_Error : Wide := Wide'Last;
   begin
      if Lane_Mbps < VCO_Bands (VCO_Bands'First).From
        or else Lane_Mbps > VCO_Top
      then
         return Best;
      end if;
      --  N - 1 has 7 bits (0x17), M - 1 has 9 (0x18)
      for N in 1 .. 128 loop
         if Ref <= 40_000 * Wide (N) and then Ref >= 5_000 * Wide (N) then
            declare
               Half  : constant Wide :=
                 (Target * Wide (N) + Ref) / (2 * Ref);
               M     : constant Wide := 2 * Half;
               VCO   : constant Wide := (if M > 0 then M * Ref / Wide (N)
                                        else 0);
               Error : constant Wide := abs (VCO - Target);
            begin
               if M >= 2 and then M <= 512 and then Error < Best_Error then
                  Best_Error := Error;
                  Best.N := N;
                  Best.M := Natural (M);
                  Best.VCO_KHz := Natural (VCO);
               end if;
            end;
         end if;
      end loop;
      if Best.N = 0 or else Best_Error * 100 > Target then
         return (others => <>);
      end if;
      for B of VCO_Bands loop
         if Best.VCO_KHz >= B.From * 1000 then
            Best.VCO_Range := B.Range_Code;
            Best.ICP_Ctrl := B.ICP;
            Best.LPF_Ctrl := B.LPF;
         end if;
      end loop;
      Best.Valid := True;
      return Best;
   end PLL_For;

   function Code_17 (P : PLL_T) return Unsigned_8 is
     (if P.N >= 1 and then P.N <= 128 then Unsigned_8 (P.N - 1) else 0);

   function Code_18_Low (P : PLL_T) return Unsigned_8 is
     (if P.M >= 1 and then P.M <= 512
      then Unsigned_8 ((P.M - 1) mod 32) else 0);

   function Code_18_High (P : PLL_T) return Unsigned_8 is
     (if P.M >= 1 and then P.M <= 512
      then 16#80# or Unsigned_8 ((P.M - 1) / 32) else 16#80#);

   function Escape_Divider (Lane_Mbps : Positive) return Positive is
      Byte_KHz : constant Natural := Lane_Mbps * 125;
   begin
      return Positive'Max (1, (Byte_KHz + 19_999) / 20_000);
   end Escape_Divider;

   function DCS_Write (Command : Unsigned_8; Params : Bytes_T)
      return Packet_T
   is
      P : Packet_T;
   begin
      if Params'Length = 0 then
         P.DT := 16#05#;
         P.Data_0 := Command;
      elsif Params'Length = 1 then
         P.DT := 16#15#;
         P.Data_0 := Command;
         P.Data_1 := Params (Params'First);
      elsif Params'Length <= Max_Params then
         P.DT := 16#39#;
         P.Long := True;
         P.Count := Params'Length + 1;
         P.Words := (P.Count + 3) / 4;
         for I in 0 .. P.Count - 1 loop
            declare
               B : constant Unsigned_8 :=
                 (if I = 0 then Command else Params (Params'First + I - 1));
               W : constant Positive := I / 4 + 1;
            begin
               P.Payload (W) := P.Payload (W)
                 or Shift_Left (Unsigned_32 (B), 8 * (I mod 4));
            end;
         end loop;
      end if;
      return P;
   end DCS_Write;

   function Header (P : Packet_T; Channel : Unsigned_8 := 0)
      return Unsigned_32
   is
      Low, High : Unsigned_8;
   begin
      if P.Long then
         Low := Unsigned_8 (P.Count mod 256);
         High := Unsigned_8 (P.Count / 256 mod 256);
      else
         Low := P.Data_0;
         High := P.Data_1;
      end if;
      return Unsigned_32 (P.DT and 16#3F#)
        or Shift_Left (Unsigned_32 (Channel and 3), 6)
        or Shift_Left (Unsigned_32 (Low), 8)
        or Shift_Left (Unsigned_32 (High), 16);
   end Header;

end ESP32P4_DSI_Timing;
