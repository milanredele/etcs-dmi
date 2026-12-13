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

--  The bookkeeping of the ESP32-P4 EMAC's two descriptor rings, apart from
--  the registers: the descriptors' words as the technical reference
--  manual (version 1.0) gives them in 57.4.3.1 (Tables 57.4-1, 57.4-2:
--  TDES0, TDES1) and 57.4.3.2 (Tables 57.4-7, 57.4-8: RDES0, RDES1), in
--  the chained form the manual requires (TDES0[20] "must be set to 1",
--  RDES1[14]) and of 32 bytes (DMABUSMODE_REG ALT_DESC_SIZE), one buffer a
--  descriptor. Entry points, in a host's order: Init_Rx and Init_Tx (the
--  rings given to the DMA), then any number of Take_Rx (the next frame
--  the DMA wrote, copied out, its descriptor given back) and Put_Tx (a
--  frame into the next free descriptor, given to the DMA). Every word read
--  is checked before an index is formed from it: a frame longer than
--  Max_Frame or than a buffer, one spread over several descriptors, one
--  with the error summary set, a ring with no free descriptor: dropped
--  and counted (Counters_T), never an index out of range.
--  Pure: the tables are the caller's (volatile memory at fixed addresses
--  on the chip, plain arrays in the host's test); no register, no time.

with Interfaces; use Interfaces;

package ESP32P4_EMAC_Ring is

   --  A buffer: a multiple of 4 (RDES1[12:0] "must be a multiple of 4"),
   --  above the largest frame with its FCS (1518)
   Buffer_Size : constant := 1536;
   --  The largest frame taken or given: Ethernet II without the FCS, as
   --  ports/net's Net_Ethernet takes it
   Max_Frame   : constant := 1514;
   --  The smallest: a destination, a source and a type
   Min_Frame   : constant := 14;
   --  The shortest frame on the wire without its FCS (IEEE 802.3's 64
   --  bytes less the FCS): a shorter one taken is padded with zeros to it
   Min_Wire    : constant := 60;
   --  The FCS, which FL counts (the MAC is not asked to strip it)
   FCS_Length  : constant := 4;

   Rx_Count : constant := 8;
   Tx_Count : constant := 4;

   subtype Rx_Index is Natural range 0 .. Rx_Count - 1;
   subtype Tx_Index is Natural range 0 .. Tx_Count - 1;

   --  One descriptor: DES0 .. DES7
   type Descriptor_T is array (0 .. 7) of Unsigned_32;

   type Rx_Table_T is array (Rx_Index) of Descriptor_T
     with Volatile_Components;
   type Tx_Table_T is array (Tx_Index) of Descriptor_T
     with Volatile_Components;

   type Buffer_T is array (0 .. Buffer_Size - 1) of Unsigned_8;
   type Rx_Buffers_T is array (Rx_Index) of Buffer_T
     with Volatile_Components;
   type Tx_Buffers_T is array (Tx_Index) of Buffer_T
     with Volatile_Components;

   --  The bus addresses the DMA is given: of each buffer, of each
   --  descriptor (the chain's next pointers)
   type Rx_Addresses_T is array (Rx_Index) of Unsigned_32;
   type Tx_Addresses_T is array (Tx_Index) of Unsigned_32;

   --  DES0's bits named by the manual
   Own        : constant Unsigned_32 := 2**31;  -- TDES0, RDES0 [31]
   Tx_LS      : constant Unsigned_32 := 2**29;  -- TDES0 [29]
   Tx_FS      : constant Unsigned_32 := 2**28;  -- TDES0 [28]
   Tx_TCH     : constant Unsigned_32 := 2**20;  -- TDES0 [20]
   Tx_ES      : constant Unsigned_32 := 2**15;  -- TDES0 [15]
   Rx_ES      : constant Unsigned_32 := 2**15;  -- RDES0 [15]
   Rx_FS      : constant Unsigned_32 := 2**9;   -- RDES0 [9]
   Rx_LS      : constant Unsigned_32 := 2**8;   -- RDES0 [8]
   Rx_RCH     : constant Unsigned_32 := 2**14;  -- RDES1 [14]

   type Count_T is mod 2**32;

   type Counters_T is record
      Rx_Frames    : Count_T := 0;  -- frames handed to the caller
      Rx_Errors    : Count_T := 0;  -- RDES0 error summary
      Rx_Too_Long  : Count_T := 0;  -- over Max_Frame or a buffer
      Rx_Too_Short : Count_T := 0;  -- under Min_Frame
      Rx_Split     : Count_T := 0;  -- not first and last in one
      Rx_Padded    : Count_T := 0;  -- shorter than Min_Wire: padded
      Tx_Frames    : Count_T := 0;  -- frames given to the DMA
      Tx_Full      : Count_T := 0;  -- no free descriptor: dropped
      Tx_Refused   : Count_T := 0;  -- a length outside 14 .. 1514
      Tx_Errors    : Count_T := 0;  -- TDES0 error summary, as found
   end record;

   type Ring_State_T is record
      Rx_Next  : Rx_Index := 0;
      Tx_Next  : Tx_Index := 0;
      Counters : Counters_T;
   end record;

   --  What a receive descriptor's DES0 holds
   type Rx_Kind_T is
     (Pending,     -- still the DMA's
      Whole,       -- a whole frame of Length bytes, its FCS not counted
      Error,       -- the error summary set
      Too_Long,    -- longer than Max_Frame
      Too_Short,   -- shorter than Min_Frame
      Split);      -- not the first and the last buffer of its frame

   type Rx_Verdict_T is record
      Kind   : Rx_Kind_T := Pending;
      Length : Natural := 0;  -- with Whole only, 14 .. Max_Frame
   end record;

   --  The verdict on RDES0 (57.4.3.2, Table 57.4-7: FL in [29:16] valid
   --  with LS); the length without the FCS, which FL includes when the
   --  MAC does not strip it (EMACCONFIG_REG's CRC_STRIP and PADCRCSTRIP
   --  left clear: decision, so that the chip and the emulator agree, the
   --  emulator giving the FCS whatever those bits say)
   function Rx_Verdict (DES0 : Unsigned_32) return Rx_Verdict_T;

   --  The words of a receive descriptor given to the DMA: owned, chained,
   --  one buffer of Buffer_Size
   function Rx_Descriptor (Buffer, Next : Unsigned_32) return Descriptor_T;

   --  The words of a transmit descriptor for a whole frame of Length
   --  bytes in one buffer: owned, first and last, chained; the MAC pads a
   --  frame under 64 bytes and appends the FCS (TDES0[27:26] clear)
   function Tx_Descriptor
     (Buffer, Next : Unsigned_32; Length : Positive) return Descriptor_T
     with Pre => Length <= Buffer_Size;

   --  A transmit descriptor that is the host's, not yet used: chained
   function Tx_Idle (Buffer, Next : Unsigned_32) return Descriptor_T;

   --  The rings in their first state: every receive descriptor the
   --  DMA's, every transmit descriptor the host's; the chains closed
   procedure Init_Rx
     (Table   : in out Rx_Table_T;
      State   : in out Ring_State_T;
      Buffers : Rx_Addresses_T;
      Descs   : Rx_Addresses_T);
   procedure Init_Tx
     (Table   : in out Tx_Table_T;
      State   : in out Ring_State_T;
      Buffers : Tx_Addresses_T;
      Descs   : Tx_Addresses_T);

   --  The next frame the DMA wrote, copied into Frame (Length bytes from
   --  Frame'First, without its FCS; one shorter than Min_Wire padded with
   --  zeros to it and counted: the emulator's network gives frames
   --  unpadded, a chip's MAC drops a runt), its descriptor given back to
   --  the DMA; Got False when
   --  the next descriptor is still the DMA's. Descriptors holding
   --  something else are given back and counted, at most a ring's worth
   --  in one call. Given_Back counts the descriptors given back (the
   --  caller then writes the receive poll demand).
   procedure Take_Rx
     (Table      : in out Rx_Table_T;
      Buffers    : Rx_Buffers_T;
      Addresses  : Rx_Addresses_T;
      Descs      : Rx_Addresses_T;
      State      : in out Ring_State_T;
      Frame      : out Buffer_T;
      Length     : out Natural;
      Got        : out Boolean;
      Given_Back : out Natural);

   --  A frame (Frame (Frame'First .. Frame'First + Length - 1)) into the
   --  next transmit descriptor and to the DMA; Sent False when the length
   --  is outside Min_Frame .. Max_Frame or the descriptor is still the
   --  DMA's (the ring full), both counted (the caller then writes the
   --  transmit poll demand when Sent)
   procedure Put_Tx
     (Table     : in out Tx_Table_T;
      Buffers   : in out Tx_Buffers_T;
      Addresses : Tx_Addresses_T;
      Descs     : Tx_Addresses_T;
      State     : in out Ring_State_T;
      Frame     : Buffer_T;
      Length    : Natural;
      Sent      : out Boolean);

end ESP32P4_EMAC_Ring;
