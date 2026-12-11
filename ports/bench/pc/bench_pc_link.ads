--  ETCS on-board on the bench, the PC's side
--  The pipe of the tunnel on the PC: the board's side started as a
--  program of its own (obj/evc_tunnel_board on the host today), its
--  standard input and output the two directions of a plain byte pipe.
--  With Pieces, every write is cut into pieces of 1 to 19 bytes and every
--  read asks for at most as many, so that records are split across
--  reads on both sides. While the joined bench runs (Bench_Join_PC
--  started) the tunnel's bytes go through it instead.

with EVC_Bytes;

package Bench_PC_Link is

   --  Start Program (a path) with at most one argument ("" none)
   procedure Start (Program : String; Argument : String; Pieces : Boolean);

   --  The bytes, all of them, in order
   procedure Send (Data : EVC_Bytes.Byte_Array);

   --  At least one byte, waiting for it; Last = Data'First - 1 when the
   --  pipe is closed or broken
   procedure Receive (Data : out EVC_Bytes.Byte_Array; Last : out Natural);

   --  Close the board's input and wait for its end
   procedure Stop;

   function Running return Boolean;

end Bench_PC_Link;
