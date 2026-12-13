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

--  The ESP32-P4's Ethernet MAC (EMAC, a Synopsys DesignWare MAC at
--  0x5009_8000, the technical reference manual version 1.0, Table 9.3-2
--  "GMAC" and chapter 57) with the kit's PHY (an IP101 on RMII, address 1
--  by the schematic's straps) for the bare board: polled, no interrupt,
--  as a cyclic box uses it. The registers only: what is logic (the
--  descriptors, the lengths, the rings) is ESP32P4_EMAC_Ring's, tested on
--  the host. Entry points, in the box's order: Start_Clocks_And_Pins
--  (12.4, 22, 11: the RMII's clocks from the PHY's 50 MHz on GPIO50, the
--  pins of the kit's schematic), Find_PHY and Link (MDIO, 57.4.4.3; the
--  PHY's own registers by IEEE 802.3 clause 22, from memory), Start
--  (57.5.2 to 57.5.4: the DMA reset, the rings, the station address, the
--  MAC's mode), then any number of Send and Receive; Counters.
--  The rings and buffers lie in this unit's variables (.bss, in L2MEM by
--  the program's memory map) and are given to the DMA by their address as
--  linked: on the chip the core reaches L2MEM through its L1 data cache
--  (TRM 9.3: 0x4FF0_0000 cached, 0x8FF0_0000 not), so the board needs
--  either the cache written back and invalidated around each DMA access
--  or the uncached alias for the CPU's side; the emulator models no
--  cache, and this unit does neither yet (the board's checklist).
--  Nothing of ESP-IDF is used: every address and bit below is the
--  manual's, named with its section.

with Interfaces; use Interfaces;
with ESP32P4_EMAC_Ring;

package ESP32P4_EMAC is

   type MAC_T is array (0 .. 5) of Unsigned_8;

   subtype PHY_Address is Unsigned_32 range 0 .. 31;
   subtype PHY_Register is Unsigned_32 range 0 .. 31;

   --  The RMII's clocks, the EMAC's bus clock and the pins: RMII from the
   --  PHY's reference clock into GPIO50 (57.5.1 "Reference clock sourced
   --  from the external crystal"), RXD0/1 and CRS_DV on GPIO29, 30, 28,
   --  TXD0/1 and TX_EN on GPIO34, 35, 49 by the IO MUX's function 3
   --  (Table 11.14-1), MDC on GPIO31 and MDIO on GPIO52 through the GPIO
   --  matrix (signals 108, 109 out and 107 in)
   procedure Start_Clocks_And_Pins;

   --  One PHY register over MDIO (57.4.4.3); OK False when the MII stayed
   --  busy (no answer is acknowledged: the manual says the MAC gets none)
   procedure MDIO_Read
     (PHY : PHY_Address; Reg : PHY_Register;
      Value : out Unsigned_16; OK : out Boolean);
   procedure MDIO_Write
     (PHY : PHY_Address; Reg : PHY_Register;
      Value : Unsigned_16; OK : out Boolean);

   --  The PHY: the first of the addresses 1 then 0 whose identifier
   --  (registers 2 and 3) reads neither 0 nor 16#FFFF#
   procedure Find_PHY
     (PHY : out PHY_Address; Id_1, Id_2 : out Unsigned_16;
      Found : out Boolean);

   type Link_T is record
      Up        : Boolean := False;
      Full      : Boolean := True;    -- full duplex
      Fast      : Boolean := True;    -- 100 Mbit/s
   end record;

   --  The link's state from the PHY's status (register 1, bit 2, read
   --  twice: latched low) and the partner's abilities (register 5:
   --  100 full bit 8, 100 half bit 7, 10 full bit 6); 100 Mbit/s full
   --  duplex when the partner tells none
   function Link (PHY : PHY_Address) return Link_T;

   --  The DMA reset and set up, the rings given, the station address and
   --  the MAC's mode for Link, the transmission and reception started;
   --  OK False when the DMA's reset did not end
   procedure Start (MAC : MAC_T; Mode : Link_T; OK : out Boolean);

   --  A frame of Length bytes (no FCS: the MAC appends it); Sent False
   --  when refused or the ring full (counted)
   procedure Send
     (Frame : ESP32P4_EMAC_Ring.Buffer_T; Length : Natural;
      Sent  : out Boolean);

   --  The next frame received, without its FCS; Got False when none
   procedure Receive
     (Frame  : out ESP32P4_EMAC_Ring.Buffer_T;
      Length : out Natural;
      Got    : out Boolean);

   function Counters return ESP32P4_EMAC_Ring.Counters_T;

   --  The DMA's status (DMASTATUS_REG, 57.8) and missed frames
   --  (DMAMISSEDFR_REG), for a program's report
   function DMA_Status return Unsigned_32;
   function Missed_Frames return Unsigned_32;

   --  The registers and first descriptors' words a bring-up looks at,
   --  in hexadecimal: DMABUSMODE, DMAOPERATION_MODE, DMASTATUS,
   --  EMACCONFIG, DMATXCURRDESC, DMARXCURRDESC, TDES0 and RDES0 of the
   --  first descriptors
   type Snapshot_T is array (1 .. 8) of Unsigned_32;
   function Snapshot return Snapshot_T;

end ESP32P4_EMAC;
