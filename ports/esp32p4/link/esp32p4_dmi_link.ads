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

--  The DMI's box on the ESP32-P4 with its link to the on-board over its
--  own Ethernet: DMI_Core (code from flash, as ports/esp32p4/dmi), the
--  follower's end of DMI_Link (DMI_Link_End, the cab A's DMI), one
--  Net_Box of ports/net on the EMAC's driver (ports/esp32p4/eth). The
--  host's rules are those of the joined bench's DMI box
--  (test/src/evc_join_dmi.adb): every protocol frame the link end hands
--  on goes to DMI_Core.Handle_Message, Missed and Restarted ask for the
--  whole picture, nothing is reset at the on-board's silence (DMI_Core
--  measures it). Its state is at library level (the buffers in .bss in
--  L2MEM beside the frame, not on the 32 KB stack that Render needs).

package ESP32P4_DMI_Link is

   --  The box, forever: the EMAC and the PHY brought up, then a cycle of
   --  50 ms of ESP32P4_Clock: every frame the EMAC has is read in turn
   --  (Net_Box, the link end, DMI_Core.Handle_Message); at the cycle's
   --  end DMI_Core.Tick with the time since the last, DMI_Core's outbox
   --  framed by the link end into datagrams to the on-board, Render. A
   --  cycle that saw the link to the on-board lost or back, or took
   --  messages a second after the last such line, prints the frame's
   --  SHA-256 and the counters on UART0.
   procedure Run with No_Return;

end ESP32P4_DMI_Link;
