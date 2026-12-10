--  ETCS on-board on the bench, the board's side
--  The board's side linked as a program for the target, the measure of
--  its size (ports/bench/bench_board.gpr, ports/tms570/build.sh): the
--  on-board behind Bench_Board (Bench_Target), its reader a receive
--  buffer. The serial or Ethernet driver and the executive that
--  schedule the two are not here: this program is linked, not run.

with Bench_Target;
with EVC_Bytes;

procedure Bench_Board_Main is

   Rx : constant EVC_Bytes.Byte_Array (1 .. 64) := (others => 0);

begin
   loop
      Bench_Target.Board.Receive (Rx);
   end loop;
end Bench_Board_Main;
