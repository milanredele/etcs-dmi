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

package body ESP32P4_Clock_Plan is

   --  The CPLL's charge pump and current settings of clk_ll_cpll_set_config
   DCHGP      : constant := 5;
   DCUR       : constant := 3;
   DHREF_SEL  : constant := 3;
   DLREF_SEL  : constant := 1;

   function PLL_MHz (P : PLL_T; Xtal_MHz : Natural) return Natural is
     (Xtal_MHz * Natural (P.Div_7_0) / (Natural (P.Ref_Div mod 16) + 1));

   procedure PLL_For
     (Rate_MHz, Xtal_MHz : Natural; P : out PLL_T; OK : out Boolean) is
   begin
      P := (Ref_Div => 0, Div_7_0 => 0);
      OK := Xtal_MHz > 0 and then Rate_MHz <= Max_CPU_MHz
        and then Rate_MHz mod Xtal_MHz = 0
        and then Rate_MHz / Xtal_MHz in 2 .. 255;
      if OK then
         P.Div_7_0 := Unsigned_8 (Rate_MHz / Xtal_MHz);
      end if;
   end PLL_For;

   function Ref_Div_Byte (P : PLL_T) return Unsigned_8 is
     (DCHGP * 16 + (P.Ref_Div and 16#0F#));

   function Div_Byte (P : PLL_T) return Unsigned_8 is (P.Div_7_0);

   function Dcur_Byte return Unsigned_8 is
     (DLREF_SEL * 64 + DHREF_SEL * 16 + DCUR);

   function Rates (Root_MHz : Natural; T : Tree_T) return Rates_T is
      R : Rates_T;
   begin
      R.CPU := Root_MHz / T.CPU;
      R.Mem := R.CPU / T.Mem;
      R.Sys := R.Mem / T.Sys;
      R.APB := R.Sys / T.APB;
      return R;
   end Rates;

   --  A clock of Root / D within Max MHz, without truncation's help
   function Fits (Root, D, Max : Natural) return Boolean is
     (Root <= Max * D);

   function Within_Bounds (Root_MHz : Natural; T : Tree_T) return Boolean is
     (Fits (Root_MHz, T.CPU, Max_CPU_MHz)
      and then Fits (Root_MHz, T.CPU * T.Mem, Max_Mem_MHz)
      and then Fits (Root_MHz, T.CPU * T.Mem * T.Sys, Max_Sys_MHz)
      and then Fits (Root_MHz, T.CPU * T.Mem * T.Sys * T.APB, Max_APB_MHz));

   procedure Tree_For
     (Root_MHz, CPU_MHz : Natural; T : out Tree_T; OK : out Boolean;
      Mem_MHz : Natural := Max_Mem_MHz) is
   begin
      T := (CPU => 1, Mem => 1, Sys => 1, APB => 1);
      OK := CPU_MHz > 0 and then Root_MHz mod CPU_MHz = 0
        and then Root_MHz / CPU_MHz in Divisor_T;
      if not OK then
         return;
      end if;
      T.CPU := Root_MHz / CPU_MHz;
      while not Fits (Root_MHz, T.CPU * T.Mem,
                      Natural'Min (Mem_MHz, Max_Mem_MHz))
        and then T.Mem < 16
      loop
         T.Mem := T.Mem + 1;
      end loop;
      while not Fits (Root_MHz, T.CPU * T.Mem * T.APB, Max_APB_MHz)
        and then T.APB < 16
      loop
         T.APB := T.APB + 1;
      end loop;
      OK := Within_Bounds (Root_MHz, T);
   end Tree_For;

   function Field (D : Divisor_T) return Unsigned_32 is
     (Unsigned_32 (D - 1));

   function Ctrl0 (Old : Unsigned_32; T : Tree_T) return Unsigned_32 is
     ((Old and not 16#1FFF_FFF0#) or Shift_Left (Field (T.CPU), 5));

   function Ctrl1 (T : Tree_T) return Unsigned_32 is
     (Shift_Left (Field (T.Sys), 24) or Field (T.Mem));

   function Ctrl2 (T : Tree_T) return Unsigned_32 is
     (Shift_Left (Field (T.APB), 16));

   function Tree_Of (C0, C1, C2 : Unsigned_32) return Tree_T is
     ((CPU => Natural (Shift_Right (C0, 5) and 16#FF#) + 1,
       Mem => Natural (C1 and 16#FF#) + 1,
       Sys => Natural (Shift_Right (C1, 24) and 16#FF#) + 1,
       APB => Natural (Shift_Right (C2, 16) and 16#FF#) + 1));

end ESP32P4_Clock_Plan;
