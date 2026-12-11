--  ETCS on-board on the bench
--  The records of the tunnel: every port of EVC_Core and every call its
--  host makes, carried over one byte pipe between the environment of the
--  bench (sim/, on the PC, through the proxy of EVC_Core) and the
--  on-board (on its board, Bench_Board), the two in lock-step.
--
--  A record is the format of EVC_Core.Take_Outputs, kind u8, length u16
--  (little endian), payload, so that one format serves both ways:
--
--    kind 0 .. 7  a port (EVC_Ports.Port_T'Pos): from the PC an input
--                 (EVC_Core.Handle_Input), from the board an output as
--                 EVC_Core.Take_Outputs gave it
--    Initialise (the start's kind u8, EVC_Retained.Start_T'Pos: 0 a
--                 power-up after the power was off, 1 a reset the PC
--                 orders with the power on; absent: 0), Configure (the
--                 image), Set_UTC (u32), Enter_Failure: from the PC, the
--                 calls of the host
--    Tick (Dt ms, u32): from the PC, the cycle; it ends the PC's turn
--    Sync:        from the PC, ends its turn without a cycle (the status
--                 asked after a Configure or an Enter_Failure)
--    Kept_Copy (copy u8, image): from the PC before Initialise, a copy
--                 of the data kept over No Power that the PC holds
--    Status:      from the board, after the cycle's outputs; it ends the
--                 board's turn
--    Kept (copy u8, image): from the board after a cycle, before its
--                 status, the image of EVC_Core.Take_Retained and the
--                 copy it overwrites (1 the first, 2 the second)
--    Epoch (u32): from the board, outside a turn, the epoch of its
--                 links to the DMIs, written to the PC's store at the
--                 board's start, before a frame of it is sent
--
--  A turn of the PC is its records in the order of the calls, ended by
--  Tick or Sync; the board answers with the outputs of the cycle (Tick
--  only) and its status. A record whose kind or length is not one of
--  these, or longer than Max_Payload, is dropped and counted (the pipe
--  has no frame of its own: the link's frame goes around it).
--
--  Entry point: Push, a byte at a time, from either side's reader.

with EVC_Bytes; use EVC_Bytes;
with Interfaces; use Interfaces;

package Bench_Tunnel
  with Pure
is

   Header_Length : constant := 3;

   --  The longest payload carried: the configuration image of the
   --  largest format and any output record (EVC_Outbox.Capacity) fit
   --  (checked by Bench_Board against the on-board's constants)
   Max_Payload : constant := 4_096;

   subtype Kind_T is Byte;

   Last_Port     : constant Kind_T := 7;
   Initialise    : constant Kind_T := 16#10#;
   Configure     : constant Kind_T := 16#11#;
   Set_UTC       : constant Kind_T := 16#12#;
   Enter_Failure : constant Kind_T := 16#13#;
   Tick          : constant Kind_T := 16#14#;
   Sync          : constant Kind_T := 16#15#;
   Kept_Copy     : constant Kind_T := 16#16#;
   Status        : constant Kind_T := 16#20#;
   Kept          : constant Kind_T := 16#21#;
   Epoch         : constant Kind_T := 16#22#;

   --  The board's status: what the proxy answers to Failed, Time_Ms and
   --  Configuration without another turn. Payload, 24 bytes: failed u8
   --  (the executive's or the on-board's failure), the last image's
   --  status u8 (EVC_Config.Status_T'Pos), loaded u8, the executive's
   --  state u8 (Board_Executive.State_T'Pos), rejections u16, records
   --  dropped by the board u16, the on-board time u64 (ms), the check of
   --  the image the on-board runs on u32 (Board_Executive.Image_Check,
   --  0: none), the check of the output records sent in this turn u32
   --  (EVC_Config.CRC_32 of their bytes as Take_Outputs gave them),
   --  the active cab u8 (EVC_Position.Cab_T'Pos), the copy of the kept
   --  data used at the last power-up u8 (EVC_Retained.Copy_T'Pos), the
   --  level's status u8 and the level u8 (EVC_Core.Level_Status'Pos,
   --  Level'Pos), the frames of the DMIs handed to the on-board u16 and
   --  those dropped (their cab not active) u16, the mode u8
   --  (EVC_Core.Mode'Pos)
   Status_Length : constant := 33;

   type Status_Record_T is record
      Failed        : Boolean := False;
      Config_Status : Byte := 0;
      Loaded        : Boolean := False;
      Executive     : Byte := 0;
      Rejections    : Unsigned_16 := 0;
      Dropped       : Unsigned_16 := 0;
      Time_Ms       : Unsigned_64 := 0;
      Image_Check   : Unsigned_32 := 0;
      Outputs_Check : Unsigned_32 := 0;
      Cab           : Byte := 0;
      Kept_Used     : Byte := 0;
      Level_Status  : Byte := 0;
      Level         : Byte := 0;
      DMI_Handed    : Unsigned_16 := 0;
      DMI_Dropped   : Unsigned_16 := 0;
      Mode          : Byte := 0;
   end record;

   subtype Status_Bytes_T is Byte_Array (1 .. Status_Length);

   function Encode (S : Status_Record_T) return Status_Bytes_T;
   function Decode (Data : Status_Bytes_T) return Status_Record_T;

   subtype Header_T is Byte_Array (1 .. Header_Length);

   --  The header of a record of Length payload bytes
   function Header (Kind : Kind_T; Length : Natural) return Header_T
     with Pre => Length <= Max_Payload;

   type Direction_T is (From_PC, From_Board);

   --  A record of that kind and length may come in that direction
   function Valid (From : Direction_T; Kind : Kind_T; Length : Natural)
                   return Boolean;

   --  The reader of one direction: the record being assembled, the
   --  records taken and dropped (saturating)
   type Parser_T is record
      Head    : Byte_Array (1 .. Header_Length) := (others => 0);
      Got     : Natural range 0 .. Header_Length := 0;
      Kind    : Kind_T := 0;
      Length  : Natural range 0 .. 65_535 := 0;
      Filled  : Natural range 0 .. 65_535 := 0;
      --  no initial value: written before it is read, it stays out of
      --  the target's image of initialised data (.data)
      Data    : Byte_Array (1 .. Max_Payload);
      Records : Natural := 0;
      Dropped : Natural := 0;
   end record;

   --  One byte of the pipe. Complete when it ends a valid record, which
   --  is then P.Kind and P.Data (1 .. P.Length) until the next Push.
   procedure Push (P        : in out Parser_T;
                   From     : Direction_T;
                   B        : Byte;
                   Complete : out Boolean)
     with Post => (if Complete then P.Length <= Max_Payload);

end Bench_Tunnel;
