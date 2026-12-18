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

with ESP32P4_Board;           use ESP32P4_Board;
with ESP32P4_Clock;
with ESP32P4_CPU_Clock;
with ESP32P4_PSRAM_Target;
with Interfaces;              use Interfaces;
with System;                  use System;
with System.Machine_Code;     use System.Machine_Code;
with System.Storage_Elements; use System.Storage_Elements;

package body PSRAM_Probe is

   Pattern : constant Unsigned_32 := 16#5A5A_C3C3#;
   --  4 KB painted below the wrapper's stack pointer
   Words   : constant Unsigned_32 := 1024;

   --  The ROM's jump table (esp32p4.rom.ld) and its size ([TRM] 7.3.2:
   --  the HP ROM, 128 KB at 0x4FC0_0000)
   Table_Op_Mode : constant Unsigned_32 := 16#4FC0_0110#;
   Table_Config  : constant Unsigned_32 := 16#4FC0_0108#;
   ROM_Base      : constant Unsigned_32 := 16#4FC0_0000#;
   ROM_Bytes     : constant Unsigned_32 := 16#2_0000#;
   Window        : constant Unsigned_32 := 1024;
   Hook_Data     : constant Unsigned_32 := 16#4FFB_FF00#;

   Op_Mode_Calls, Config_Calls     : Natural := 0;
   Op_Mode_Deepest, Config_Deepest : Unsigned_32 := 0;

   function SP return Unsigned_32 with Inline_Always;
   function SP return Unsigned_32 is
      R : Unsigned_32;
   begin
      Asm ("mv %0, sp", Outputs => Unsigned_32'Asm_Output ("=r", R),
           Volatile => True);
      return R;
   end SP;

   function Word (A : Unsigned_32) return Unsigned_32 with Inline_Always;
   function Word (A : Unsigned_32) return Unsigned_32 is
      W : Unsigned_32
        with Import, Volatile, Address => To_Address (Integer_Address (A));
   begin
      return W;
   end Word;

   --  The stretch below Top painted, without a call or a frame of its own
   procedure Paint (Top : Unsigned_32) with Inline_Always;
   procedure Paint (Top : Unsigned_32) is
   begin
      for I in 1 .. Words loop
         declare
            W : Unsigned_32 with Import, Volatile,
              Address => To_Address (Integer_Address (Top - 4 * I));
         begin
            W := Pattern;
         end;
      end loop;
   end Paint;

   --  The bytes below Top down to the deepest word not the pattern
   function Used (Top : Unsigned_32) return Unsigned_32 with Inline_Always;
   function Used (Top : Unsigned_32) return Unsigned_32 is
   begin
      for I in reverse 1 .. Words loop
         if Word (Top - 4 * I) /= Pattern then
            return 4 * I;
         end if;
      end loop;
      return 0;
   end Used;

   --  The ROM's functions under the names the linker gives them here
   procedure ROM_Set_Op_Mode (Spi_Num : Integer; Mode : Integer)
     with Import, Convention => C, External_Name => "probe_rom_set_op_mode";
   procedure ROM_Cmd_Config (Spi_Num : Integer; Cmd : System.Address)
     with Import, Convention => C, External_Name => "probe_rom_cmd_config";

   --  The wrappers, under the names ESP32P4_PSRAM calls (its Spi_Cmd_T,
   --  a record of convention C, is passed by its address)
   procedure Set_Op_Mode (Spi_Num : Integer; Mode : Integer)
     with Export, Convention => C, External_Name => "esp_rom_spi_set_op_mode";
   procedure Cmd_Config (Spi_Num : Integer; Cmd : System.Address)
     with Export, Convention => C, External_Name => "esp_rom_spi_cmd_config";

   procedure Set_Op_Mode (Spi_Num : Integer; Mode : Integer) is
      Top : constant Unsigned_32 := SP;
   begin
      Paint (Top);
      ROM_Set_Op_Mode (Spi_Num, Mode);
      Op_Mode_Deepest := Unsigned_32'Max (Op_Mode_Deepest, Used (Top));
      Op_Mode_Calls := Op_Mode_Calls + 1;
   end Set_Op_Mode;

   procedure Cmd_Config (Spi_Num : Integer; Cmd : System.Address) is
      Top : constant Unsigned_32 := SP;
   begin
      Paint (Top);
      ROM_Cmd_Config (Spi_Num, Cmd);
      Config_Deepest := Unsigned_32'Max (Config_Deepest, Used (Top));
      Config_Calls := Config_Calls + 1;
   end Cmd_Config;

   --  The four shapes of ESP32P4_PSRAM.Start's commands (opi_flash.h's
   --  esp_rom_spi_cmd_t), for the emulator, where Start sends none
   type Spi_Cmd_T is record
      Cmd           : Unsigned_16;
      Cmd_Bit_Len   : Unsigned_16;
      Addr          : System.Address;
      Addr_Bit_Len  : Unsigned_32;
      Tx_Data       : System.Address;
      Tx_Bit_Len    : Unsigned_32;
      Rx_Data       : System.Address;
      Rx_Bit_Len    : Unsigned_32;
      Dummy_Bit_Len : Unsigned_32;
   end record with Convention => C;

   procedure Shapes is
      A : aliased Unsigned_32 := 0;
      T : aliased Unsigned_32 := 16#5A6B_7C8D#;
      R : aliased Unsigned_32 := 0;
      type Shape_T is record
         Cmd, Tx, Rx, Dummy : Unsigned_32;
      end record;
      List : constant array (1 .. 4) of Shape_T :=
        ((16#8080#, 32, 0, 8), (16#4040#, 0, 16, 8),
         (16#C0C0#, 16, 0, 0), (16#0000#, 0, 32, 18));
   begin
      for S of List loop
         declare
            C : aliased constant Spi_Cmd_T :=
              (Cmd => Unsigned_16 (S.Cmd), Cmd_Bit_Len => 16,
               Addr => A'Address, Addr_Bit_Len => 32,
               Tx_Data => (if S.Tx = 0 then Null_Address else T'Address),
               Tx_Bit_Len => S.Tx,
               Rx_Data => (if S.Rx = 0 then Null_Address else R'Address),
               Rx_Bit_Len => S.Rx, Dummy_Bit_Len => S.Dummy);
         begin
            Set_Op_Mode (3, 7);
            Cmd_Config (3, C'Address);
         end;
      end loop;
      A := R + T;
   end Shapes;

   --  The target of the jal at A (the jump table's entry), 0 if it is not
   --  one
   function Jal_Target (A : Unsigned_32) return Unsigned_32 is
      --  an instruction at a half-word: two aligned loads
      W   : constant Unsigned_32 :=
        (if A mod 4 = 0 then Word (A)
         else Shift_Right (Word (A - 2), 16) or Shift_Left (Word (A + 2), 16));
      Imm : Unsigned_32;
   begin
      if (W and 16#7F#) /= 16#6F# then
         return 0;
      end if;
      Imm := (Shift_Right (W, 21) and 16#3FF#) * 2
        + (Shift_Right (W, 20) and 1) * 2**11
        + (Shift_Right (W, 12) and 16#FF#) * 2**12;
      if (W and 2**31) /= 0 then
         Imm := Imm or 16#FFF0_0000#;
      end if;
      return A + Imm;
   end Jal_Target;

   --  Bytes from From on, by aligned words (the chip faults on a load
   --  that is not)
   procedure Dump (From, Bytes : Unsigned_32) is
      A : Unsigned_32 := From and not 31;
   begin
      while A < From + Bytes loop
         Put ("rom: " & Hex (A));
         for I in 0 .. 7 loop
            Put (" " & Hex (Word (A + 4 * Unsigned_32 (I))));
         end loop;
         Put_Line ("");
         A := A + 32;
      end loop;
   end Dump;

   --  The core on the CPLL as in the link and picture programs (after a
   --  restart: found on it), the box's clock measured again
   procedure Before_Start is
   begin
      ESP32P4_CPU_Clock.Start;
      ESP32P4_Clock.Start;
      Put_Line ("rom: probe on, " & Hex (Words * 4) & " B painted below "
                & "each call");
   end Before_Start;

   procedure After_Start is
      Op_Mode_At : constant Unsigned_32 := Jal_Target (Table_Op_Mode);
      Config_At  : constant Unsigned_32 := Jal_Target (Table_Config);
   begin
      Put_Line ("rom: " & ESP32P4_CPU_Clock.Report);
      Put_Line ("rom: rate " & Image (ESP32P4_Clock.Cycles_Per_Ms)
                & " cycles a ms of the system timer");
      Put_Line ("rom: table " & Hex (Word (Table_Config)) & " "
                & Hex (Word (Table_Config + 4)) & " "
                & Hex (Word (Table_Op_Mode)) & ", set_op_mode at "
                & Hex (Op_Mode_At) & ", cmd_config at " & Hex (Config_At));
      --  the ROM's data where set_op_mode of eco5 finds a hook
      Dump (Hook_Data, 256);
      if not ESP32P4_PSRAM_Target.On_Chip then
         Dump (ROM_Base, ROM_Bytes);
         Shapes;
      end if;
      Put_Line ("rom: measured below the caller: set_op_mode "
                & Image (Unsigned_64 (Op_Mode_Deepest)) & " B over "
                & Image (Unsigned_64 (Op_Mode_Calls)) & " calls, cmd_config "
                & Image (Unsigned_64 (Config_Deepest)) & " B over "
                & Image (Unsigned_64 (Config_Calls)) & " calls");
      if ESP32P4_PSRAM_Target.On_Chip then
         if Op_Mode_At /= 0 then
            Dump (Op_Mode_At, Window);
         end if;
         if Config_At /= 0 then
            Dump (Config_At, Window);
         end if;
         --  what set_op_mode reaches: the routine its first jal saves
         --  the registers by, the table its hook pointer names (with the
         --  switch's table before it) and the hook
         if Op_Mode_At /= 0 then
            Dump (Jal_Target (Op_Mode_At), 64);
         end if;
         Dump (Word (Hook_Data + 16#38#) - 64, 128);
         if Word (Word (Hook_Data + 16#38#) + 4) /= 0 then
            Dump (Word (Word (Hook_Data + 16#38#) + 4), 128);
         end if;
         Put_Line ("rom: done, restart");
         Restart;
      end if;
      Put_Line ("rom: done");
      Idle;
   end After_Start;

end PSRAM_Probe;
