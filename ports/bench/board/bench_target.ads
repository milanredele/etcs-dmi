--  ETCS on-board on the bench, the board's side
--  The board's box of the joined bench (Bench_Join_Board) on the target,
--  at library level so that its state (the record being read, the
--  cycle's outputs, the box, the link ends) is static, not on the main
--  stack: its frames go to a transmit buffer, written as a device
--  register would be, until the Ethernet driver takes its place.

with Bench_Join_Board;
with Net_Wire;

package Bench_Target is

   --  An Ethernet frame for the controller
   procedure Send_Frame (Frame : Net_Wire.Octets);

   --  The period of the hosts (100 ms) for the bench; the board's own is
   --  the user's, after a measurement on the board
   package Board is new Bench_Join_Board
     (Send_Frame, Period_Ms => 100, Max_Overruns => 0);

end Bench_Target;
