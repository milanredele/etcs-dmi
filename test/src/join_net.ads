--  ETCS on-board on the bench, host test
--  The three boxes of the joined bench (the board, the PC, the DMIs of
--  the cabs A and B) on one Ethernet segment in memory: their
--  addresses (static MACs, as on the train), the harness's messages on
--  the pipe between the test (obj/evc_tunnel_test, which holds the
--  segment) and a box run as a program of its own, and the pipe's
--  child side (standard input and output). Host only.
--
--  A message: kind u8, length u16 (little endian), its bytes.

with EVC_Bytes;
with Net_Box;

package Join_Net is

   type Box_T is (Board, PC, DMI_A, DMI_B);

   --  The box's own addresses and its partners: the board's are the PC
   --  (1), the DMI of the cab A (2) and of the cab B (3); the PC's and
   --  each DMI's the board (1)
   function Config (Box : Box_T) return Net_Box.Config_T;

   --  Kinds of the harness's messages
   Frame   : constant EVC_Bytes.Byte := 1;  -- an Ethernet frame, both ways
   Sync    : constant EVC_Bytes.Byte := 2;  -- to a box; its answer when
                                            -- done with what came before
   Report  : constant EVC_Bytes.Byte := 3;  -- from a box: a line of text
   Tick    : constant EVC_Bytes.Byte := 4;  -- to a DMI: Dt u32 of its time
   Driver  : constant EVC_Bytes.Byte := 5;  -- to a DMI: a protocol frame
                                            -- of the driver's action
   Desk    : constant EVC_Bytes.Byte := 6;  -- to a DMI: a protocol frame
                                            -- of its desk's keys
                                            -- (MSG_DESK_INPUT)
   Shown   : constant EVC_Bytes.Byte := 7;  -- from a DMI: a protocol frame
                                            -- its link end handed on
   DMI_In  : constant EVC_Bytes.Byte := 8;  -- from the board: cycles u32,
                                            -- the DMI u8 and a frame of
                                            -- it handed to the on-board
   Sent    : constant EVC_Bytes.Byte := 9;  -- from a DMI: a protocol frame
                                            -- it sent to the board

   Max_Message : constant := 65_535;

   --  The child's side: a message of the parent (standard input), Ok
   --  false at its end
   procedure Read (Kind : out EVC_Bytes.Byte;
                   Data : out EVC_Bytes.Byte_Array;
                   Last : out Natural;
                   Ok   : out Boolean);

   --  A message to the parent (standard output)
   procedure Write (Kind : EVC_Bytes.Byte; Data : EVC_Bytes.Byte_Array);

   function U32 (N : Natural) return EVC_Bytes.Byte_Array;

end Join_Net;
