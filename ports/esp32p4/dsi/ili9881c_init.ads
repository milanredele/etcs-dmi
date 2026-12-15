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

--  An initialisation of an ILI9881C 720 x 1280 panel on two lanes (the
--  driver's default; whether it is the kit's panel's is not known, see
--  below), as DCS writes in the order they are sent: one stream of
--  commands, each the command byte, its count of parameters, the
--  parameters and a delay in milliseconds after it.
--
--  Attribution: the sequence is carried over closely, as data, from
--  esp_lcd_ili9881c.c of the maker's repository
--  github.com/waveshareteam/Waveshare-ESP32-components
--  (display/lcd/esp_lcd_ili9881c, master of 2026-12-14), "SPDX-
--  FileCopyrightText: 2024 Espressif Systems (Shanghai) CO LTD,
--  SPDX-License-Identifier: Apache-2.0", licensed under the Apache
--  License, Version 2.0 (http://www.apache.org/licenses/LICENSE-2.0; its
--  text in LICENSES/Apache-2.0.txt at the repository's root):
--  first the commands its panel_ili9881c_init sends itself (page 1,
--  0xB7 = 0x03 for two lanes, page 0, sleep out and 120 ms, MADCTL 0
--  for RGB, COLMOD 0x77 for 24 bits; its read of the three identifier
--  registers is left out: a read the emulator answers with zeros and
--  the panel's own answer is the board's), then its table
--  vendor_specific_init_default (pages 3, 4, 1 and 0 of the controller,
--  sleep out and 150 ms, display on and 20 ms). Changed: the form (a
--  stream of bytes for an Ada constant), nothing of the values. Whether
--  this default table is what the 7-DSI-TOUCH-A needs is not known: the
--  board shows it.

with Interfaces; use Interfaces;

package ILI9881C_Init is

   type Stream_T is array (Positive range <>) of Unsigned_8;

   Sequence : constant Stream_T :=
     (16#FF#, 3, 16#98#, 16#81#, 16#01#, 0,
      16#B7#, 1, 16#03#, 0,
      16#FF#, 3, 16#98#, 16#81#, 16#00#, 0,
      16#11#, 0, 120,
      16#36#, 1, 16#00#, 0,
      16#3A#, 1, 16#77#, 0,
      --  vendor_specific_init_default: page 3
      16#FF#, 3, 16#98#, 16#81#, 16#03#, 0,
      16#01#, 1, 16#00#, 0,  16#02#, 1, 16#00#, 0,  16#03#, 1, 16#73#, 0,
      16#04#, 1, 16#00#, 0,  16#05#, 1, 16#00#, 0,  16#06#, 1, 16#0A#, 0,
      16#07#, 1, 16#00#, 0,  16#08#, 1, 16#00#, 0,  16#09#, 1, 16#61#, 0,
      16#0A#, 1, 16#00#, 0,  16#0B#, 1, 16#00#, 0,  16#0C#, 1, 16#01#, 0,
      16#0D#, 1, 16#00#, 0,  16#0E#, 1, 16#00#, 0,  16#0F#, 1, 16#61#, 0,
      16#10#, 1, 16#61#, 0,  16#11#, 1, 16#00#, 0,  16#12#, 1, 16#00#, 0,
      16#13#, 1, 16#00#, 0,  16#14#, 1, 16#00#, 0,  16#15#, 1, 16#00#, 0,
      16#16#, 1, 16#00#, 0,  16#17#, 1, 16#00#, 0,  16#18#, 1, 16#00#, 0,
      16#19#, 1, 16#00#, 0,  16#1A#, 1, 16#00#, 0,  16#1B#, 1, 16#00#, 0,
      16#1C#, 1, 16#00#, 0,  16#1D#, 1, 16#00#, 0,  16#1E#, 1, 16#40#, 0,
      16#1F#, 1, 16#80#, 0,  16#20#, 1, 16#06#, 0,  16#21#, 1, 16#01#, 0,
      16#22#, 1, 16#00#, 0,  16#23#, 1, 16#00#, 0,  16#24#, 1, 16#00#, 0,
      16#25#, 1, 16#00#, 0,  16#26#, 1, 16#00#, 0,  16#27#, 1, 16#00#, 0,
      16#28#, 1, 16#33#, 0,  16#29#, 1, 16#03#, 0,  16#2A#, 1, 16#00#, 0,
      16#2B#, 1, 16#00#, 0,  16#2C#, 1, 16#00#, 0,  16#2D#, 1, 16#00#, 0,
      16#2E#, 1, 16#00#, 0,  16#2F#, 1, 16#00#, 0,  16#30#, 1, 16#00#, 0,
      16#31#, 1, 16#00#, 0,  16#32#, 1, 16#00#, 0,  16#33#, 1, 16#00#, 0,
      16#34#, 1, 16#04#, 0,  16#35#, 1, 16#00#, 0,  16#36#, 1, 16#00#, 0,
      16#37#, 1, 16#00#, 0,  16#38#, 1, 16#3C#, 0,  16#39#, 1, 16#00#, 0,
      16#3A#, 1, 16#00#, 0,  16#3B#, 1, 16#00#, 0,  16#3C#, 1, 16#00#, 0,
      16#3D#, 1, 16#00#, 0,  16#3E#, 1, 16#00#, 0,  16#3F#, 1, 16#00#, 0,
      16#40#, 1, 16#00#, 0,  16#41#, 1, 16#00#, 0,  16#42#, 1, 16#00#, 0,
      16#43#, 1, 16#00#, 0,  16#44#, 1, 16#00#, 0,
      16#50#, 1, 16#10#, 0,  16#51#, 1, 16#32#, 0,  16#52#, 1, 16#54#, 0,
      16#53#, 1, 16#76#, 0,  16#54#, 1, 16#98#, 0,  16#55#, 1, 16#BA#, 0,
      16#56#, 1, 16#10#, 0,  16#57#, 1, 16#32#, 0,  16#58#, 1, 16#54#, 0,
      16#59#, 1, 16#76#, 0,  16#5A#, 1, 16#98#, 0,  16#5B#, 1, 16#BA#, 0,
      16#5C#, 1, 16#DC#, 0,  16#5D#, 1, 16#FE#, 0,  16#5E#, 1, 16#00#, 0,
      16#5F#, 1, 16#0E#, 0,  16#60#, 1, 16#0F#, 0,  16#61#, 1, 16#0C#, 0,
      16#62#, 1, 16#0D#, 0,  16#63#, 1, 16#06#, 0,  16#64#, 1, 16#07#, 0,
      16#65#, 1, 16#02#, 0,  16#66#, 1, 16#02#, 0,  16#67#, 1, 16#02#, 0,
      16#68#, 1, 16#02#, 0,  16#69#, 1, 16#01#, 0,  16#6A#, 1, 16#00#, 0,
      16#6B#, 1, 16#02#, 0,  16#6C#, 1, 16#15#, 0,  16#6D#, 1, 16#14#, 0,
      16#6E#, 1, 16#02#, 0,  16#6F#, 1, 16#02#, 0,  16#70#, 1, 16#02#, 0,
      16#71#, 1, 16#02#, 0,  16#72#, 1, 16#02#, 0,  16#73#, 1, 16#02#, 0,
      16#74#, 1, 16#02#, 0,  16#75#, 1, 16#0E#, 0,  16#76#, 1, 16#0F#, 0,
      16#77#, 1, 16#0C#, 0,  16#78#, 1, 16#0D#, 0,  16#79#, 1, 16#06#, 0,
      16#7A#, 1, 16#07#, 0,  16#7B#, 1, 16#02#, 0,  16#7C#, 1, 16#02#, 0,
      16#7D#, 1, 16#02#, 0,  16#7E#, 1, 16#02#, 0,  16#7F#, 1, 16#01#, 0,
      16#80#, 1, 16#00#, 0,  16#81#, 1, 16#02#, 0,  16#82#, 1, 16#14#, 0,
      16#83#, 1, 16#15#, 0,  16#84#, 1, 16#02#, 0,  16#85#, 1, 16#02#, 0,
      16#86#, 1, 16#02#, 0,  16#87#, 1, 16#02#, 0,  16#88#, 1, 16#02#, 0,
      16#89#, 1, 16#02#, 0,  16#8A#, 1, 16#02#, 0,
      --  page 4
      16#FF#, 3, 16#98#, 16#81#, 16#04#, 0,
      16#38#, 1, 16#01#, 0,  16#39#, 1, 16#00#, 0,  16#6C#, 1, 16#15#, 0,
      16#6E#, 1, 16#2A#, 0,  16#6F#, 1, 16#33#, 0,  16#3A#, 1, 16#94#, 0,
      16#8D#, 1, 16#14#, 0,  16#87#, 1, 16#BA#, 0,  16#26#, 1, 16#76#, 0,
      16#B2#, 1, 16#D1#, 0,  16#B5#, 1, 16#06#, 0,  16#3B#, 1, 16#98#, 0,
      --  page 1
      16#FF#, 3, 16#98#, 16#81#, 16#01#, 0,
      16#22#, 1, 16#0A#, 0,  16#31#, 1, 16#00#, 0,  16#53#, 1, 16#71#, 0,
      16#55#, 1, 16#8F#, 0,  16#40#, 1, 16#33#, 0,  16#50#, 1, 16#96#, 0,
      16#51#, 1, 16#96#, 0,  16#60#, 1, 16#23#, 0,
      16#A0#, 1, 16#08#, 0,  16#A1#, 1, 16#1D#, 0,  16#A2#, 1, 16#2A#, 0,
      16#A3#, 1, 16#10#, 0,  16#A4#, 1, 16#15#, 0,  16#A5#, 1, 16#28#, 0,
      16#A6#, 1, 16#1C#, 0,  16#A7#, 1, 16#1D#, 0,  16#A8#, 1, 16#7E#, 0,
      16#A9#, 1, 16#1D#, 0,  16#AA#, 1, 16#29#, 0,  16#AB#, 1, 16#6B#, 0,
      16#AC#, 1, 16#1A#, 0,  16#AD#, 1, 16#18#, 0,  16#AE#, 1, 16#4B#, 0,
      16#AF#, 1, 16#20#, 0,  16#B0#, 1, 16#27#, 0,  16#B1#, 1, 16#50#, 0,
      16#B2#, 1, 16#64#, 0,  16#B3#, 1, 16#39#, 0,
      16#C0#, 1, 16#08#, 0,  16#C1#, 1, 16#1D#, 0,  16#C2#, 1, 16#2A#, 0,
      16#C3#, 1, 16#10#, 0,  16#C4#, 1, 16#15#, 0,  16#C5#, 1, 16#28#, 0,
      16#C6#, 1, 16#1C#, 0,  16#C7#, 1, 16#1D#, 0,  16#C8#, 1, 16#7E#, 0,
      16#C9#, 1, 16#1D#, 0,  16#CA#, 1, 16#29#, 0,  16#CB#, 1, 16#6B#, 0,
      16#CC#, 1, 16#1A#, 0,  16#CD#, 1, 16#18#, 0,  16#CE#, 1, 16#4B#, 0,
      16#CF#, 1, 16#20#, 0,  16#D0#, 1, 16#27#, 0,  16#D1#, 1, 16#50#, 0,
      16#D2#, 1, 16#64#, 0,  16#D3#, 1, 16#39#, 0,
      --  page 0, sleep out, display on
      16#FF#, 3, 16#98#, 16#81#, 16#00#, 0,
      16#3A#, 1, 16#77#, 0,  16#36#, 1, 16#00#, 0,  16#35#, 1, 16#00#, 0,
      16#35#, 1, 16#00#, 0,
      16#11#, 0, 150,
      16#29#, 0, 20);

end ILI9881C_Init;
