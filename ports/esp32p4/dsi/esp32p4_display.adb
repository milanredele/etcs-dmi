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

with Interfaces;              use Interfaces;
with System.Storage_Elements; use System.Storage_Elements;
with ESP32P4_Clock;
with ESP32P4_DSI;             use ESP32P4_DSI;
with ESP32P4_DSI_Timing;      use ESP32P4_DSI_Timing;
with ESP32P4_VDMA;
with ILI9881C_Init;           use ILI9881C_Init;

package body ESP32P4_Display is

   --  PLL_F240M_CLK / 3: the panel's 80 MHz DPI clock
   DPI_Divider : constant := 240_000 / 80_000;
   XTAL_KHz    : constant := 40_000;

   Mapped  : Boolean := False;
   Running : Boolean := False;

   procedure Wait_Ms (Ms : Natural) is
      Until_Ms : constant Unsigned_64 :=
        ESP32P4_Clock.Milliseconds + Unsigned_64 (Ms);
   begin
      while ESP32P4_Clock.Milliseconds < Until_Ms loop
         null;
      end loop;
   end Wait_Ms;

   procedure Start_Panel (Result : out ESP32P4_DSI.Status_T) is
   begin
      Start_Clocks (DPI_Divider);
      Setup_Bridge (Kit_Panel);
      Start_Host (Kit_Panel, Kit_Lanes, Kit_Lane_Mbps, XTAL_KHz, Result);
   end Start_Panel;

   procedure Send_Sequence (Result   : out ESP32P4_DSI.Status_T;
                            Commands : out Natural;
                            Bytes    : out Natural) is
      I : Positive := Sequence'First;
   begin
      Commands := 0;
      Bytes := 0;
      Result := OK;
      while Result = OK and then I + 1 <= Sequence'Last loop
         declare
            Command : constant Unsigned_8 := Sequence (I);
            Count   : constant Natural := Natural (Sequence (I + 1));
            Last    : constant Natural := I + 1 + Count;
            P       : Packet_T;
         begin
            exit when Last + 1 > Sequence'Last;
            P := DCS_Write (Command, Bytes_T (Sequence (I + 2 .. Last)));
            Send (P, Result);
            if Result = OK then
               Commands := Commands + 1;
               Bytes := Bytes + 1 + Count;
               Wait_Ms (Natural (Sequence (Last + 1)));
            end if;
            I := Last + 2;
         end;
      end loop;
   end Send_Sequence;

   --  The DMI frame the panel's frame shows, after the panel's frame in
   --  the PSRAM (307 200 B of its 32 MB), and the panel's frame itself
   Kept_Address : constant := ESP32P4_VDMA.PSRAM_Base + Frame_Bytes;

   Kept : ESP32P4_Panel.Frame_T
     with Import, Address => To_Address (Kept_Address);

   Panel : ESP32P4_Panel.Panel_Frame_T
     with Import, Address => To_Address (ESP32P4_VDMA.PSRAM_Base);

   procedure Draw (Frame : ESP32P4_Panel.Frame_T) is
      use ESP32P4_Panel;
   begin
      if not Mapped then
         ESP32P4_VDMA.Map_PSRAM (Frame_Bytes + Frame_T'Length);
         Mapped := True;
      end if;
      Kept := Frame;
      --  written in place: the PSRAM is memory the VDMA reads after the
      --  refill (the cache over it is the board's, ports/esp32p4/README.md)
      for Y in Panel_Y loop
         declare
            Line : Line_T
              with Import,
                   Address => To_Address (Integer_Address
                     (ESP32P4_VDMA.PSRAM_Base + Y * Line_T'Length));
         begin
            Panel_Line (Default_Placement, Frame, Y, Line);
         end;
      end loop;
   end Draw;

   procedure Update (Frame : ESP32P4_Panel.Frame_T; Changed : out Natural) is
   begin
      ESP32P4_Panel.Refresh
        (ESP32P4_Panel.Default_Placement, Frame, Kept, Panel, Changed);
   end Update;

   procedure Start_Stream (Started : out Boolean) is
   begin
      ESP32P4_VDMA.Start_Frame
        (ESP32P4_VDMA.PSRAM_Base, Frame_Bytes, Started);
      if Started then
         Start_Video;
      end if;
      Running := Started;
   end Start_Stream;

   procedure Serve is
   begin
      if Running and then ESP32P4_VDMA.Block_Done then
         ESP32P4_VDMA.Start_Frame
           (ESP32P4_VDMA.PSRAM_Base, Frame_Bytes, Running);
      end if;
   end Serve;

   function Streaming return Boolean is (Running);

end ESP32P4_Display;
