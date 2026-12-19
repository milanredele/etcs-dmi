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

with ESP32P4_Board;   use ESP32P4_Board;
with ESP32P4_Display;
with Interfaces;      use Interfaces;
with System.Storage_Elements;

package body ESP32P4_AXI_Monitor is

   Mon        : constant := 16#500A_8000#;
   ICM        : constant := 16#500A_4000#;
   Clk_Ctrl   : constant := 16#500E_60F0#;

   Agent_Sel  : constant := 16#004#;
   Select1    : constant := 16#158#;  --  + 4 for unit 1
   Select2    : constant := 16#160#;  --  + 4 for unit 1
   Ins_En     : constant := 16#17C#;
   Avg_En     : constant := 16#198#;
   Avg_Stop   : constant := 16#19C#;
   Trigger    : constant := 16#1A0#;  --  + 4 for unit 1
   Strobe     : constant := 16#1B0#;  --  + 4 for unit 1
   Time_Thr   : constant := 16#1B8#;  --  + 4 for unit 1
   Counter0   : constant := 16#008#;  --  + 8 m, + 4 for unit 1
   Ins_Data0  : constant := 16#0A8#;  --  + 8 m, + 4 for unit 1
   Rd_Info0   : constant := 16#068#;  --  + 8 m, + 4 for unit 1

   --  The read latencies of counters 0 to 3: outstanding (2), address
   --  channel (4), transaction (8), data channel (6)
   Latencies  : constant Unsigned_32 := 16#0608_0402#;
   --  Counters 4 and 5: data and time, average (10, 11) or instant (14, 15)
   Avg_Pair   : constant Unsigned_32 := 16#0000_0B0A#;
   Ins_Pair   : constant Unsigned_32 := 16#0000_0F0E#;
   --  Every 256th cycle and beat counted in the average (24.7.2 step 3)
   Strobes    : constant Unsigned_32 := 16#0000_FFFF#;
   --  The instantaneous window, in cycles of the monitored bus
   Window     : constant Unsigned_32 := 8_000;
   --  The read tests of both units (bits 0 and 2)
   Both_Reads : constant Unsigned_32 := 2#0101#;

   function Reg (Address : Unsigned_32) return Unsigned_32 is
      R : Unsigned_32
        with Import, Volatile,
             Address => System.Storage_Elements.To_Address
                          (System.Storage_Elements.Integer_Address (Address));
   begin
      return R;
   end Reg;

   procedure Set (Address : Unsigned_32; Value : Unsigned_32) is
      R : Unsigned_32
        with Import, Volatile,
             Address => System.Storage_Elements.To_Address
                          (System.Storage_Elements.Integer_Address (Address));
   begin
      R := Value;
   end Set;

   procedure Start is
   begin
      Set (Clk_Ctrl, Reg (Clk_Ctrl) or 1);
      Put_Line ("axi: monitor clock " & Hex (Reg (Clk_Ctrl)) & ", clk en "
                & Hex (Reg (Mon)) & ", trigger sel " & Hex (Reg (Mon + Trigger))
                & " " & Hex (Reg (Mon + Trigger + 4)));
      Put_Line ("axi: icm ver " & Hex (Reg (ICM)) & " clk en "
                & Hex (Reg (ICM + 16#04#)) & " dlock "
                & Hex (Reg (ICM + 16#08#)) & " slv arb priority "
                & Hex (Reg (ICM + 16#24#)) & " mst arqos "
                & Hex (Reg (ICM + 16#28#)) & " mst awqos "
                & Hex (Reg (ICM + 16#2C#)));
   end Start;

   procedure Stop is
   begin
      Set (Mon + Avg_En, 0);
      Set (Mon + Ins_En, 0);
      for U in Unsigned_32 range 0 .. 1 loop
         Set (Mon + Select1 + 4 * U, 0);
         Set (Mon + Select2 + 4 * U, 0);
      end loop;
   end Stop;

   procedure Pass (Kind : Pass_T; Master : Positive; Ms : Natural;
                   Serve : Boolean := True) is
      M : ESP32P4_Display.Measure_T;
   begin
      Stop;
      Set (Mon + Avg_Stop, 0);
      Set (Mon + Agent_Sel, 7 or Shift_Left (Unsigned_32 (1 + Master), 5));
      for U in Unsigned_32 range 0 .. 1 loop
         Set (Mon + Strobe + 4 * U, Strobes);
         Set (Mon + Time_Thr + 4 * U, Window);
         Set (Mon + Select1 + 4 * U, Latencies);
         Set (Mon + Select2 + 4 * U,
              (if Kind = Average then Avg_Pair else Ins_Pair));
      end loop;
      if Kind = Average then
         Set (Mon + Avg_En, Both_Reads);
      else
         Set (Mon + Ins_En, Both_Reads);
      end if;
      ESP32P4_Display.Measure (Ms, M, Serve);
      if Kind = Average then
         Set (Mon + Avg_Stop, Both_Reads);
      end if;
      Put_Line ("axi: " & Pass_T'Image (Kind) & " vdma_mst"
                & Image (Unsigned_64 (Master)) & ", "
                & Image (Unsigned_64 (Ms)) & " ms:"
                & Natural'Image (M.Frames) & " frames,"
                & Natural'Image (M.Vsyncs) & " vsyncs,"
                & Natural'Image (M.Underruns) & " underruns");
      for U in Unsigned_32 range 0 .. 1 loop
         Put ("axi: " & (if U = 0 then "psram" else "vdma ") & " counters");
         for C in Unsigned_32 range 0 .. 5 loop
            Put (" " & Hex (Reg (Mon + Counter0 + 8 * C + 4 * U)));
         end loop;
         if Kind = Instant then
            Put (", windows");
            for W in Unsigned_32 range 0 .. 3 loop
               Put (" " & Hex (Reg (Mon + Ins_Data0 + 8 * W + 4 * U)));
            end loop;
            Put (", reads (id, burst)");
            for W in Unsigned_32 range 0 .. 3 loop
               Put (" " & Hex (Reg (Mon + Rd_Info0 + 8 * W + 4 * U)));
            end loop;
         end if;
         Put_Line ("");
      end loop;
      Stop;
   end Pass;

end ESP32P4_AXI_Monitor;
