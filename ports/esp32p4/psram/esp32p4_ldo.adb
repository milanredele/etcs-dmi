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

package body ESP32P4_LDO is

   PMU_Ext_Ldo : constant := 16#5011_5000# + 16#1B8#;

   --  ldo_ll.h: the channel's place among PMU.ext_ldo
   Index : constant array (Channel_T) of Unsigned_32 := (0, 3, 1, 4);

   function Ldo_Address (Channel : Channel_T) return Unsigned_32 is
     (PMU_Ext_Ldo + 8 * Index (Channel));

   function Ana_Address (Channel : Channel_T) return Unsigned_32 is
     (PMU_Ext_Ldo + 8 * Index (Channel) + 4);

   function Field (Word : Unsigned_32; Low, Bits : Natural)
     return Unsigned_32 is
     (Shift_Right (Word, Low) and (Shift_Left (1, Bits) - 1));

   --  efuse_hal_blk_version: major (12:11) x 100 + minor (10:8) of
   --  EFUSE_RD_MAC_SYS_2_REG
   function Trimmed (Fuses : Fuses_T) return Boolean is
     (Field (Fuses.Sys_2, 11, 2) * 100 + Field (Fuses.Sys_2, 8, 3) >= 1);

   --  The eFuse's K, Vos, C as ldo_ll.h's fixed point x 1000: VO3's in
   --  EFUSE_RD_MAC_SYS_3_REG (K 13:6, Vos 19:14, C 25:20); VO4's K in
   --  SYS_3 31:26 with SYS_4 1:0 above it, Vos SYS_4 7:2, C SYS_4 13:8
   procedure Trims (Channel : Channel_T;
                    Fuses   : Fuses_T;
                    K, Vos, C : out Long_Long_Integer)
   is
      Raw_K, Raw_Vos, Raw_C : Unsigned_32 := 0;
   begin
      K := 1000;
      Vos := 0;
      C := 1000;
      if not Trimmed (Fuses) then
         return;
      end if;
      if Channel = 3 then
         Raw_K := Field (Fuses.Sys_3, 6, 8);
         Raw_Vos := Field (Fuses.Sys_3, 14, 6);
         Raw_C := Field (Fuses.Sys_3, 20, 6);
      elsif Channel = 4 then
         Raw_K := Shift_Left (Field (Fuses.Sys_4, 0, 2), 6)
                  + Field (Fuses.Sys_3, 26, 6);
         Raw_Vos := Field (Fuses.Sys_4, 2, 6);
         Raw_C := Field (Fuses.Sys_4, 8, 6);
      end if;
      if Raw_K /= 0 then
         K := (if (Raw_K and 16#80#) /= 0
               then -Long_Long_Integer (Raw_K and 16#7F#) + 975
               else Long_Long_Integer (Raw_K) + 975);
      end if;
      if Raw_Vos /= 0 then
         Vos := (if (Raw_Vos and 16#20#) /= 0
                 then -Long_Long_Integer (Raw_Vos and 16#1F#) - 3
                 else Long_Long_Integer (Raw_Vos) - 3);
      end if;
      if Raw_C /= 0 then
         C := (if (Raw_C and 16#20#) /= 0
               then -Long_Long_Integer (Raw_C and 16#1F#) + 990
               else Long_Long_Integer (Raw_C) + 990);
      end if;
   end Trims;

   function Output (Channel : Channel_T;
                    Dref    : Dref_T;
                    Mul     : Mul_T;
                    Fuses   : Fuses_T) return Long_Long_Integer
   is
      K, Vos, C : Long_Long_Integer;
      --  the reference in twentieths of a volt: 0.5 V + 50 mV a step to
      --  dref 8, then 1.0 V + 100 mV a step
      Vref_20 : constant Long_Long_Integer :=
        (if Dref < 9 then 10 + Long_Long_Integer (Dref)
         else 20 + (Long_Long_Integer (Dref) - 9) * 2);
   begin
      Trims (Channel, Fuses, K, Vos, C);
      return (Vref_20 * K + 20 * Vos) * (4000 + Long_Long_Integer (Mul) * C);
   end Output;

   procedure Code (Channel    : Channel_T;
                   Millivolts : Integer;
                   Fuses      : Fuses_T;
                   Dref       : out Dref_T;
                   Mul        : out Mul_T)
   is
      Best : Long_Long_Integer := Long_Long_Integer'Last;
      Diff : Long_Long_Integer;
      Fuse_Dref, Fuse_Mul : Unsigned_32 := 0;
   begin
      Dref := 0;
      Mul := 0;
      for D in Dref_T loop
         for M in Mul_T loop
            Diff := abs (Long_Long_Integer (Millivolts) * 80_000
                         - Output (Channel, D, M, Fuses));
            if Diff < Best then
               Best := Diff;
               Dref := D;
               Mul := M;
            end if;
         end loop;
      end loop;
      --  the eFuse's own code: VO1 LDO_VO1_DREF SYS_2 27:24 and MUL
      --  SYS_3 2:0, VO2 LDO_VO2_DREF SYS_2 31:28 and MUL SYS_3 5:3
      if Trimmed (Fuses) and then Millivolts = 1800 and then Channel <= 2
      then
         if Channel = 1 then
            Fuse_Dref := Field (Fuses.Sys_2, 24, 4);
            Fuse_Mul := Field (Fuses.Sys_3, 0, 3);
         else
            Fuse_Dref := Field (Fuses.Sys_2, 28, 4);
            Fuse_Mul := Field (Fuses.Sys_3, 3, 3);
         end if;
         if Fuse_Dref /= 0 and then Fuse_Mul /= 0 then
            Dref := Dref_T (Fuse_Dref);
            Mul := Mul_T (Fuse_Mul);
         end if;
      end if;
   end Code;

   function In_Window (Channel : Channel_T; Millivolts : Integer)
     return Boolean is
     (case Channel is
         when 2 => Millivolts in PSRAM_Millivolts,
         when 3 => Millivolts in DPHY_Millivolts,
         when 1 | 4 => False);

   procedure Plan (Channel    : Channel_T;
                   Millivolts : Integer;
                   Fuses      : Fuses_T;
                   Before     : Words_T;
                   Words      : out Words_T;
                   Expected   : out Integer;
                   Accepted   : out Boolean)
   is
      Dref : Dref_T;
      Mul  : Mul_T;
   begin
      Words := Before;
      Expected := 0;
      Accepted := False;
      if not In_Window (Channel, Millivolts) then
         return;
      end if;
      Code (Channel, Millivolts, Fuses, Dref, Mul);
      Expected := Integer (Output (Channel, Dref, Mul, Fuses) / 80_000);
      if not In_Window (Channel, Expected) then
         return;
      end if;
      Words.Ana := (Before.Ana and 16#007F_FFFF#)
                   or Shift_Left (Unsigned_32 (Dref), 28)
                   or Shift_Left (Unsigned_32 (Mul), 23)
                   or 16#0400_0000#
                   or (Before.Ana and 16#0800_0000#);
      Words.Ldo := ((Before.Ldo and not 16#4E00#) or 16#180#);
      Accepted := True;
   end Plan;

end ESP32P4_LDO;
