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

with ESP32P4_Board; use ESP32P4_Board;
with ESP32P4_PSRAM;
with Interfaces;    use Interfaces;

package body PSRAM_Trace is

   procedure Registers is
      procedure Show (Name : String; Address : Unsigned_32) is
      begin
         Put_Line ("psram:   " & Name & " " & Hex (Address) & " = "
                   & Hex (ESP32P4_PSRAM.Peek (Address)));
      end Show;
   begin
      Show ("SOC_CLK_CTRL0", 16#500E_6014#);
      Show ("PERI_CLK_CTRL00", 16#500E_6030#);
      Show ("HP_RST_EN0", 16#500E_60C0#);
      Show ("MSPI0 SRAM_CLK", 16#5008_E050#);
      Show ("MSPI0 DATE", 16#5008_E3FC#);
      Show ("MSPI1 CMD", 16#5008_F000#);
      Show ("MSPI1 CTRL", 16#5008_F008#);
      Show ("MSPI1 CLOCK", 16#5008_F014#);
      Show ("MSPI1 USER", 16#5008_F018#);
      Show ("MSPI1 DATE", 16#5008_F3FC#);
   end Registers;

   procedure Say (Text : String) is
   begin
      Put_Line ("psram: " & Text);
      if Text = "controller written" then
         Registers;
      end if;
   end Say;

end PSRAM_Trace;
