--  ETCS on-board on the bench, the board's side
--  Bench_Board on the target, at library level so that its state (the
--  record being read, the cycle's outputs) is static, not on the main
--  stack: its writer a transmit buffer, written as a device register
--  would be, until the serial or Ethernet driver takes its place.

with Bench_Board;
with EVC_Bytes;

package Bench_Target is

   --  The bytes for the PC
   procedure Send (Data : EVC_Bytes.Byte_Array);

   --  The period of the hosts (100 ms) for the bench; the board's own is
   --  the user's, after a measurement on the board
   package Board is new Bench_Board
     (Send, Period_Ms => 100, Max_Overruns => 0);

end Bench_Target;
